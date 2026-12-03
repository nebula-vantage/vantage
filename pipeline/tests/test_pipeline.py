import contextlib
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from typing import ClassVar
from unittest.mock import patch

import cv2
import numpy as np
from helpers import settings
from vantage.court import compute_homography, save_calibration
from vantage.main import main, run_pipeline
from vantage.records import Detection, FrameRecord
from vantage.visualize import encoded_size, verify_video


class FakeDetector:
    def __init__(self, config, width, height, fps, work_dir):
        self.fps = fps

    def process(self, frame, index, time_s):
        y = 170 - abs(index - 30) * 2
        return FrameRecord(
            index,
            time_s,
            players=[Detection((20, 80, 60, 180), 0.9, 7, 0)],
            ball=Detection((158, y - 2, 162, y + 2), 0.9, 1, 32),
        )


class CrowdDetector(FakeDetector):
    """A player on a small court in mid-frame, plus a spectator off to the side."""

    def process(self, frame, index, time_s):
        return FrameRecord(
            index,
            time_s,
            players=[
                Detection((150, 100, 170, 140), 0.9, 7, 0),
                Detection((10, 110, 30, 150), 0.9, 9, 0),
            ],
        )


class BatchingDetector(FakeDetector):
    """FakeDetector's frames, delivered through process_batch, noting each batch's size."""

    sizes: ClassVar[list[int]] = []

    def process_batch(self, frames, indices, times):
        BatchingDetector.sizes.append(len(frames))
        return [
            self.process(frame, index, time_s)
            for frame, index, time_s in zip(frames, indices, times, strict=True)
        ]


class EmptyDetector(FakeDetector):
    def process(self, frame, index, time_s):
        return FrameRecord(index, time_s)


class PipelineTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.input = self.root / "sample.mp4"
        self.output = self.root / "output"
        self.cfg = settings()
        self.cfg["runtime"]["progress_every_s"] = float("inf")
        writer = cv2.VideoWriter(str(self.input), cv2.VideoWriter.fourcc(*"mp4v"), 30, (320, 240))
        self.assertTrue(writer.isOpened())
        for _ in range(60):
            writer.write(np.full((240, 320, 3), 40, dtype=np.uint8))
        writer.release()
        corners = [[20, 220], [300, 220], [280, 20], [40, 20]]
        h = compute_homography(corners, 320, 240, self.cfg)
        save_calibration(self.output, h, corners, 320, 240)

    def test_synthetic_end_to_end(self):
        result = run_pipeline(
            self.input, self.output, config=self.cfg, detector_factory=FakeDetector
        )
        self.assertEqual(len(result["in_out_calls"]), 1)
        self.assertIsNotNone(result["avg_ball_speed_kmh"])
        self.assertEqual(
            json.loads((self.output / "stats.json").read_text()), json.loads(json.dumps(result))
        )
        self.assertEqual(len((self.output / "tracks.jsonl").read_text().splitlines()), 60)
        verify_video(self.output / "annotated.mp4", 60, (320, 240), 30)
        cap = cv2.VideoCapture(str(self.output / "annotated.mp4"))
        ok, frame = cap.read()
        cap.release()
        self.assertTrue(ok)
        self.assertGreater(np.std(frame), 1)
        events = [
            json.loads(line) for line in (self.output / "events.jsonl").read_text().splitlines()
        ]
        self.assertEqual(len(events), result["shot_count"] + result["bounce_candidate_count"])
        self.assertTrue(any(event["type"] == "bounce_candidate" for event in events))
        self.assertIsNotNone(cv2.imread(str(self.output / "landing_heatmap.png")))
        self.assertEqual(result["landing_heatmap"]["included_candidates"], 1)

    def test_people_off_the_court_are_not_recorded_as_players(self):
        corners = [[120, 160], [200, 160], [190, 100], [130, 100]]
        h = compute_homography(corners, 320, 240, self.cfg)
        save_calibration(self.output, h, corners, 320, 240)
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=CrowdDetector)
        rows = [
            json.loads(line) for line in (self.output / "tracks.jsonl").read_text().splitlines()
        ]
        self.assertEqual(len(rows), 60)
        self.assertEqual({p["track_id"] for row in rows for p in row["players"]}, {7})

    def test_a_gpu_detects_frames_in_batches_with_the_same_records(self):
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=FakeDetector)
        one_at_a_time = (self.output / "tracks.jsonl").read_text()
        self.cfg["detection"].update(device="mps", batch_size=8)
        BatchingDetector.sizes = []
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=BatchingDetector)
        self.assertEqual(BatchingDetector.sizes, [8] * 7 + [4])  # 60 frames
        self.assertEqual((self.output / "tracks.jsonl").read_text(), one_at_a_time)
        # On the CPU, and for detectors without process_batch, frames go one at a time.
        self.cfg["detection"]["device"] = "cpu"
        BatchingDetector.sizes = []
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=BatchingDetector)
        self.assertEqual(BatchingDetector.sizes, [1] * 60)

    def test_a_batch_without_any_box_is_detected_again_frame_by_frame(self):
        # An Apple GPU can return no boxes at all for a large half-precision batch.
        from types import SimpleNamespace

        from vantage.detector import Detector

        class ScriptedDetector(Detector):
            """A Detector whose model gives each frame boxes_for(batch size, position in it)."""

            def __init__(self, boxes_for):  # No model to load: only _detect runs.
                self.boxes_for = boxes_for
                self.calls: list[int] = []

            def _predict(self, frames):
                self.calls.append(len(frames))
                return [
                    SimpleNamespace(boxes=self.boxes_for(len(frames), i))
                    for i in range(len(frames))
                ]

        failing = ScriptedDetector(lambda size, _: [] if size > 1 else ["box"])
        self.assertEqual([r.boxes for r in failing._detect([1, 2, 3])], [["box"]] * 3)
        self.assertEqual(failing.calls, [3, 1, 1, 1])
        # A batch with a box anywhere is kept as it is, and so is a single empty frame.
        partial = ScriptedDetector(lambda size, position: ["box"] if position == 0 else [])
        partial._detect([1, 2, 3])
        self.assertEqual(partial.calls, [3])
        empty = ScriptedDetector(lambda size, position: [])
        empty._detect([1])
        self.assertEqual(empty.calls, [1])

    def test_mov_input_is_converted_once_and_reused(self):
        mov = self.root / "phone.mov"
        mov.write_bytes(self.input.read_bytes())
        result = run_pipeline(mov, self.output, config=self.cfg, detector_factory=FakeDetector)
        prepared = self.output / "prepared.mp4"
        self.assertEqual(result["input"], str(prepared))
        self.assertEqual(result["original_input"], str(mov))
        self.assertEqual(result["video"]["frame_count"], 60)
        converted_at = prepared.stat().st_mtime_ns
        run_pipeline(mov, self.output, config=self.cfg, reanalyze=True)
        self.assertEqual(prepared.stat().st_mtime_ns, converted_at)

    def test_reanalyze_reuses_tracks_but_recomputes_stats(self):
        before = run_pipeline(
            self.input, self.output, config=self.cfg, detector_factory=FakeDetector
        )
        original_tracks = (self.output / "tracks.jsonl").read_bytes()
        self.cfg["bounce"]["min_side_observations"] = 100
        with patch(
            "vantage.detector.Detector", side_effect=AssertionError("Inference must be skipped")
        ) as factory:
            after = run_pipeline(self.input, self.output, config=self.cfg, reanalyze=True)
        factory.assert_not_called()
        self.assertEqual(before["bounce_candidate_count"], 1)
        self.assertEqual(after["bounce_candidate_count"], 0)
        self.assertEqual(after["landing_heatmap"]["included_candidates"], 0)
        self.assertEqual(original_tracks, (self.output / "tracks.jsonl").read_bytes())
        self.assertEqual(before["tracks_sha256"], after["tracks_sha256"])
        verify_video(self.output / "annotated.mp4", 60, (320, 240), 30)

    def test_reanalyze_rejects_changed_tracking_settings(self):
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=FakeDetector)
        previous = (self.output / "stats.json").read_bytes()
        self.cfg["detection"]["ball_confidence"] = 0.5
        with self.assertRaisesRegex(ValueError, "without --reanalyze"):
            run_pipeline(self.input, self.output, config=self.cfg, reanalyze=True)
        self.assertEqual(previous, (self.output / "stats.json").read_bytes())

    def test_reanalyze_rejects_replaced_weights_even_with_same_size_and_timestamp(self):
        weights = self.root / "model.pt"
        weights.write_bytes(b"original weights")
        self.cfg["model"]["path"] = str(weights)
        result = run_pipeline(
            self.input, self.output, config=self.cfg, detector_factory=FakeDetector
        )
        self.assertIsNotNone(result["tracking"]["model_sha256"])
        previous = (self.output / "stats.json").read_bytes()
        info = weights.stat()
        weights.write_bytes(b"modified weights")
        os.utime(weights, ns=(info.st_atime_ns, info.st_mtime_ns))
        with self.assertRaisesRegex(ValueError, "without --reanalyze"):
            run_pipeline(self.input, self.output, config=self.cfg, reanalyze=True)
        self.assertEqual(previous, (self.output / "stats.json").read_bytes())

    def test_weights_changed_during_processing_preserve_completed_outputs(self):
        weights = self.root / "model.pt"
        weights.write_bytes(b"original weights")
        self.cfg["model"]["path"] = str(weights)
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=FakeDetector)
        previous = {
            path.name: path.read_bytes() for path in self.output.iterdir() if path.is_file()
        }

        def change_weights(stage, count, total):
            if stage == "Finalizing":
                weights.write_bytes(b"modified weights")

        with self.assertRaisesRegex(RuntimeError, "Model weights or tracking settings changed"):
            run_pipeline(
                self.input,
                self.output,
                config=self.cfg,
                detector_factory=FakeDetector,
                progress_callback=change_weights,
            )
        self.assertEqual(
            previous,
            {path.name: path.read_bytes() for path in self.output.iterdir() if path.is_file()},
        )

    def test_weights_changed_while_loading_are_rejected(self):
        weights = self.root / "model.pt"
        weights.write_bytes(b"original weights")
        self.cfg["model"]["path"] = str(weights)

        def changed_detector(*args):
            weights.write_bytes(b"modified weights")
            return FakeDetector(*args)

        with self.assertRaisesRegex(RuntimeError, "changed while loading"):
            run_pipeline(
                self.input, self.output, config=self.cfg, detector_factory=changed_detector
            )
        self.assertFalse((self.output / "stats.json").exists())

    def test_newly_downloaded_weights_are_recorded_and_reusable(self):
        weights = self.root / "model.pt"
        self.cfg["model"]["path"] = str(weights)

        def downloading_detector(*args):
            weights.write_bytes(b"downloaded weights")
            return FakeDetector(*args)

        result = run_pipeline(
            self.input, self.output, config=self.cfg, detector_factory=downloading_detector
        )
        self.assertIsNotNone(result["tracking"]["model_sha256"])
        replay = run_pipeline(self.input, self.output, config=self.cfg, reanalyze=True)
        self.assertEqual(result["tracking"], replay["tracking"])

    def test_reanalyze_rejects_modified_video_and_tracks(self):
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=FakeDetector)
        tracks = self.output / "tracks.jsonl"
        original = tracks.read_bytes()
        tracks.write_bytes(original[:-20])
        with self.assertRaisesRegex(ValueError, "cached observations have changed"):
            run_pipeline(self.input, self.output, config=self.cfg, reanalyze=True)
        tracks.write_bytes(original)
        with self.input.open("ab") as stream:
            stream.write(b"changed")
        with self.assertRaisesRegex(ValueError, "Video, tracking settings"):
            run_pipeline(self.input, self.output, config=self.cfg, reanalyze=True)

    def test_reanalyze_failure_preserves_completed_artifacts(self):
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=FakeDetector)
        previous = {
            name: (self.output / name).read_bytes()
            for name in (
                "stats.json",
                "tracks.jsonl",
                "annotated.mp4",
                "events.jsonl",
                "landing_heatmap.png",
            )
        }
        with (
            patch("vantage.visualize.render_video", side_effect=RuntimeError("encoder failure")),
            self.assertRaisesRegex(RuntimeError, "encoder failure"),
        ):
            run_pipeline(self.input, self.output, config=self.cfg, reanalyze=True)
        self.assertEqual(previous, {name: (self.output / name).read_bytes() for name in previous})

    def test_heatmap_failure_preserves_completed_outputs(self):
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=FakeDetector)
        previous = {
            name: (self.output / name).read_bytes()
            for name in (
                "stats.json",
                "tracks.jsonl",
                "annotated.mp4",
                "events.jsonl",
                "landing_heatmap.png",
            )
        }
        with (
            patch(
                "vantage.heatmap.render_landing_heatmap", side_effect=RuntimeError("PNG failure")
            ),
            self.assertRaisesRegex(RuntimeError, "PNG failure"),
        ):
            run_pipeline(self.input, self.output, config=self.cfg, reanalyze=True)
        self.assertEqual(previous, {name: (self.output / name).read_bytes() for name in previous})

    def test_no_ball_end_to_end(self):
        result = run_pipeline(
            self.input, self.output, config=self.cfg, detector_factory=EmptyDetector
        )
        self.assertIsNone(result["avg_ball_speed_kmh"])
        verify_video(self.output / "annotated.mp4", 60, (320, 240), 30)

    def test_failed_run_keeps_previous_outputs(self):
        (self.output / "stats.json").write_text("previous")
        with (
            patch("vantage.visualize.render_video", side_effect=RuntimeError("encoder failure")),
            self.assertRaisesRegex(RuntimeError, "encoder failure"),
        ):
            run_pipeline(self.input, self.output, config=self.cfg, detector_factory=EmptyDetector)
        self.assertEqual((self.output / "stats.json").read_text(), "previous")
        self.assertFalse(list(self.output.glob(".processing-*")))

    def test_missing_input_error_and_stdout_is_empty(self):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = main(["--input", str(self.root / "missing.mp4")])
        self.assertEqual(code, 1)
        self.assertEqual(out.getvalue(), "")
        self.assertIn("Place your video there or pass --input", err.getvalue())

    def test_cli_stdout_is_only_matching_json(self):
        out = io.StringIO()
        with patch("vantage.detector.Detector", EmptyDetector), contextlib.redirect_stdout(out):
            code = main(["--input", str(self.input), "--output-dir", str(self.output)])
        self.assertEqual(code, 0)
        self.assertEqual(
            json.loads(out.getvalue()), json.loads((self.output / "stats.json").read_text())
        )

    def test_coordinates_are_emitted_before_the_next_frame_is_processed(self):
        out = io.StringIO()

        class CheckingDetector(FakeDetector):
            def process(detector, frame, index, time_s):
                messages = [json.loads(line) for line in out.getvalue().splitlines()]
                if index:
                    self.assertEqual(messages[-1]["frame_index"], index - 1)
                else:
                    self.assertEqual(messages[-1]["type"], "stream_start")
                return super().process(frame, index, time_s)

        result = run_pipeline(
            self.input,
            self.output,
            config=self.cfg,
            detector_factory=CheckingDetector,
            stream_output=out,
        )
        messages = [json.loads(line) for line in out.getvalue().splitlines()]
        self.assertEqual(len(messages), 61)
        self.assertEqual(messages[-1]["players"][0]["track_id"], 7)
        self.assertIn("motion", result)

    def test_cli_stream_replays_validated_cache_as_json_lines(self):
        run_pipeline(self.input, self.output, config=self.cfg, detector_factory=FakeDetector)
        out, err = io.StringIO(), io.StringIO()
        with (
            patch("vantage.detector.Detector", side_effect=AssertionError("No inference")),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            code = main(
                [
                    "--input",
                    str(self.input),
                    "--output-dir",
                    str(self.output),
                    "--reanalyze",
                    "--stream",
                ]
            )
        self.assertEqual(code, 0)
        messages = [json.loads(line) for line in out.getvalue().splitlines()]
        self.assertEqual(
            [m["type"] for m in messages], ["stream_start"] + ["frame"] * 60 + ["summary"]
        )
        self.assertEqual(
            messages[-1]["stats"], json.loads((self.output / "stats.json").read_text())
        )
        self.assertIn("Reusing 60 validated", err.getvalue())

    def test_cannot_overwrite_input(self):
        with self.assertRaisesRegex(ValueError, "Input cannot"):
            self._overwrite()

    def _overwrite(self):
        path = self.root / "annotated.mp4"
        path.write_bytes(self.input.read_bytes())
        run_pipeline(path, self.root, config=self.cfg, detector_factory=EmptyDetector)

    def test_odd_dimensions_have_explicit_even_encoding(self):
        self.assertEqual(encoded_size(321, 241), (322, 242))

    def test_progress_callbacks_report_real_frames_without_stdout_throttling(self):
        updates = []
        run_pipeline(
            self.input,
            self.output,
            config=self.cfg,
            detector_factory=FakeDetector,
            progress_callback=lambda stage, done, total: updates.append((stage, done, total)),
        )
        detection = [done for stage, done, _ in updates if stage == "Detecting"]
        rendering = [done for stage, done, _ in updates if stage == "Rendering"]
        self.assertEqual(detection, list(range(1, 61)))
        self.assertEqual(rendering, list(range(1, 61)))
        self.assertIn(("Loading model", 0, 60), updates)
        self.assertIn(("Analyzing", 0, 60), updates)
        self.assertEqual(updates[-1], ("Finalizing", 60, 60))

    def test_cancelled_progress_preserves_completed_outputs(self):
        previous = b"previous completed analysis"
        (self.output / "stats.json").write_bytes(previous)

        def cancel(stage, done, total):
            if stage == "Detecting" and done == 5:
                raise RuntimeError("Analysis cancelled")

        with self.assertRaisesRegex(RuntimeError, "Analysis cancelled"):
            run_pipeline(
                self.input,
                self.output,
                config=self.cfg,
                detector_factory=FakeDetector,
                progress_callback=cancel,
            )
        self.assertEqual((self.output / "stats.json").read_bytes(), previous)
        self.assertFalse((self.output / "annotated.mp4").exists())
        self.assertFalse(list(self.output.glob(".processing-*")))

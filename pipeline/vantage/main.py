"""CLI for a single, offline pickleball video analysis run."""

import argparse
import contextlib
import json
import math
import sys
import tempfile
import time
from copy import deepcopy
from pathlib import Path

from vantage.config import CONFIG
from vantage.tracking_cache import (
    file_digest,
    load_cached_tracks,
    source_signature,
    tracking_settings,
)


def run_pipeline(
    input_path,
    output_dir,
    recalibrate=False,
    *,
    config=None,
    detector_factory=None,
    reanalyze=False,
    stream_output=None,
    prepare=False,
    progress_callback=None,
):
    """Process a video; optional progress callbacks also permit cooperative cancellation."""
    config = CONFIG if config is None else config
    input_path, output_dir = Path(input_path), Path(output_dir)
    if not input_path.is_file():
        raise FileNotFoundError(
            f"Input video not found: {input_path}.\n"
            "Place your video there or pass --input /path/to/video.mp4."
        )
    if input_path.resolve() in {
        (output_dir / name).resolve()
        for name in (
            "annotated.mp4",
            "tracks.jsonl",
            "stats.json",
            "events.jsonl",
            "landing_heatmap.png",
            "prepared.mp4",
        )
    }:
        raise ValueError(
            "Input cannot be a generated output path. Choose a different --output-dir."
        )
    try:
        import cv2

        from vantage.ball_physics import build_trajectory, detect_bounces
        from vantage.court import calibrate, stands_near_court
        from vantage.detector import Detector
        from vantage.heatmap import render_landing_heatmap
        from vantage.live_overlay import (
            OVERLAY_FILE,
            OVERLAY_KEY_FILE,
            overlay_config,
            overlay_data,
            overlay_key,
            pack_overlay,
            save_overlay,
        )
        from vantage.motion_stream import MotionStream
        from vantage.stats import aggregate, event_records
        from vantage.video_input import needs_preparation, prepare_video
        from vantage.visualize import encoded_size, render_video
    except ImportError as exc:
        raise RuntimeError("Missing dependency. Run: uv sync (from the repository root)") from exc
    original_input = input_path
    if prepare or needs_preparation(input_path):
        print(f"Converting {input_path.name} to a constant-frame-rate MP4...", file=sys.stderr)
        input_path = prepare_video(input_path, output_dir)
    detector_factory = Detector if detector_factory is None else detector_factory
    annotated_video = config["visual"].get("annotated_video", True)
    source = source_signature(input_path)
    capture = cv2.VideoCapture(str(input_path))
    last_progress = 0.0

    def progress(stage, count, total):
        nonlocal last_progress
        if progress_callback is not None:
            progress_callback(stage, count, total)
        now = time.monotonic()
        if now - last_progress >= config["runtime"]["progress_every_s"]:
            print(f"{stage}: {count}/{total or '?'} frames", file=sys.stderr)
            last_progress = now

    try:
        if not capture.isOpened():
            raise RuntimeError(f"Cannot decode video: {input_path}. Try exporting an H.264 MP4.")
        fps = capture.get(cv2.CAP_PROP_FPS)
        if not math.isfinite(fps) or fps <= 0:
            raise RuntimeError(
                "Video reports an invalid frame rate. Re-export with a fixed, positive FPS."
            )
        frame_count = capture.get(cv2.CAP_PROP_FRAME_COUNT)
        total = max(0, round(frame_count)) if math.isfinite(frame_count) else 0
        ok, first = capture.read()
        if not ok:
            raise RuntimeError("Video contains no decodable frames.")
        height, width = first.shape[:2]
        tracking = tracking_settings(config)
        cached = (
            load_cached_tracks(output_dir, source, config, fps, width, height, tracking=tracking)
            if reanalyze
            else None
        )
        output_dir.mkdir(parents=True, exist_ok=True)
        # Check writable output before asking the user to calibrate.
        with tempfile.TemporaryDirectory(prefix=".processing-", dir=output_dir) as temp:
            staging = Path(temp)
            homography = calibrate(first, output_dir, config, recalibrate)
            motion = MotionStream(homography, width, height, fps, config)

            def emit(message):
                if stream_output is not None:
                    stream_output.write(json.dumps(message, allow_nan=False) + "\n")
                    stream_output.flush()

            emit(motion.metadata())
            records = cached if cached is not None else []
            detector = None  # Cached tracks need no model.
            if cached is None:
                if progress_callback is not None:
                    progress_callback("Loading model", 0, total)
                with contextlib.redirect_stdout(sys.stderr):
                    detector = detector_factory(config, width, height, fps, staging)
                initialized_tracking = tracking_settings(config)
                if tracking["model_sha256"] is not None and initialized_tracking != tracking:
                    raise RuntimeError(
                        "Model weights or tracking settings changed while loading; run again."
                    )
                # Default weights may have been downloaded during initialization.
                tracking = initialized_tracking
            else:
                print(
                    f"Reusing {len(records)} validated tracking records; skipping inference.",
                    file=sys.stderr,
                )
            with (staging / "tracks.jsonl").open("w") as stream:

                def write_record(record):
                    # Only people on or beside the court are players; spectators, line judges
                    # and the next court's players would otherwise be boxed, counted and
                    # tracked like them.
                    record.players = [
                        player
                        for player in record.players
                        if stands_near_court(player.box, homography, config)
                    ]
                    stream.write(json.dumps(record.to_dict(), allow_nan=False) + "\n")
                    emit(motion.update(record))

                if detector is None:
                    for record in records:
                        write_record(record)
                else:
                    # A GPU detects several frames per model call (detection.batch_size); tracking
                    # still runs frame by frame in order.
                    detection = config["detection"]
                    on_gpu = str(detection["device"]).lower() != "cpu"
                    # Live --stream output stays frame by frame, so its coordinates aren't late.
                    batched = on_gpu and stream_output is None
                    batch_size = max(1, int(detection["batch_size"])) if batched else 1
                    process_batch = getattr(detector, "process_batch", None)
                    pending: list[cv2.typing.MatLike] = []

                    def flush():
                        indices = list(range(len(records), len(records) + len(pending)))
                        times = [index / fps for index in indices]
                        batch = (
                            process_batch(pending, indices, times)
                            if process_batch is not None
                            else [
                                detector.process(frame, index, time_s)
                                for frame, index, time_s in zip(
                                    pending, indices, times, strict=True
                                )
                            ]
                        )
                        pending.clear()
                        for record in batch:
                            records.append(record)
                            write_record(record)
                            progress("Detecting", len(records), total)

                    frame = first
                    while True:
                        if frame.shape[:2] != (height, width):
                            raise RuntimeError(
                                "Input resolution changes between frames; export a fixed-resolution video."
                            )
                        pending.append(frame)
                        if len(pending) >= batch_size:
                            flush()
                        ok, frame = capture.read()
                        if not ok:
                            break
                    if pending:
                        flush()
            capture.release()
            if total and len(records) + config["runtime"]["frame_count_tolerance"] < total:
                raise RuntimeError(
                    f"Video stopped decoding at {len(records)} of {total} advertised frames. "
                    "Phone recordings often report extra frames; retry with --prepare."
                )
            print(f"Analyzing {len(records)} frames...", file=sys.stderr)
            if progress_callback is not None:
                progress_callback("Analyzing", 0, len(records))
            samples = build_trajectory(records, homography, width, height, config)
            bounces = detect_bounces(records, samples, homography, width, height, config)
            stats, rallies, speeds = aggregate(
                records, samples, bounces, fps, width, height, config
            )
            stats["motion"] = motion.summary()
            stats["input"] = str(input_path)
            stats["original_input"] = str(original_input)
            stats["model"] = config["model"]
            stats["source"] = source
            stats["tracking"] = tracking
            stats["tracks_sha256"] = file_digest(staging / "tracks.jsonl")
            stats["analysis_config"] = {
                key: config[key]
                for key in ("court", "trajectory", "bounce", "stats", "motion", "heatmap")
            }
            stats["landing_heatmap"] = render_landing_heatmap(
                staging / "landing_heatmap.png",
                bounces,
                stats["quality"]["ball_detection_coverage"],
                config,
            )
            if annotated_video:
                # These describe annotated.mp4, which leaves out the recording's sound.
                stats["video"]["encoded_width"], stats["video"]["encoded_height"] = encoded_size(
                    width, height
                )
                stats["video"]["audio_preserved"] = False
                if encoded_size(width, height) != (width, height):
                    stats["quality"]["warnings"].append(
                        "One black edge pixel was added to odd dimensions for MPEG-4 encoding."
                    )
                render_video(
                    input_path,
                    staging / "annotated.mp4",
                    records,
                    samples,
                    bounces,
                    rallies,
                    speeds,
                    width,
                    height,
                    fps,
                    config,
                    progress,
                )
            if progress_callback is not None:
                progress_callback("Finalizing", len(records), len(records))
            if source_signature(input_path) != source:
                raise RuntimeError("Input changed during processing; run again.")
            if tracking_settings(config) != tracking:
                raise RuntimeError(
                    "Model weights or tracking settings changed during processing; run again."
                )
            (staging / "stats.json").write_text(json.dumps(stats, indent=2, allow_nan=False) + "\n")
            with (staging / "events.jsonl").open("w") as stream:
                for event in event_records(stats):
                    stream.write(json.dumps(event, allow_nan=False) + "\n")
            # The desktop/web app's live overlay, from what's in memory: the same as building it
            # from tracks.jsonl and stats.json later (live_overlay.build_overlay), without the
            # app reading them back, in its own process, when the game is first opened.
            save_overlay(
                staging,
                pack_overlay(
                    overlay_data(
                        records,
                        samples,
                        stats["in_out_calls"],
                        width,
                        height,
                        fps,
                        overlay_config(stats),
                    )
                ),
                overlay_key(staging, stats),
            )
            # All artifacts are complete and video decode-verified before publication.
            for name in (
                "tracks.jsonl",
                *(["annotated.mp4"] if annotated_video else []),
                "stats.json",
                "events.jsonl",
                "landing_heatmap.png",
                OVERLAY_FILE,
                OVERLAY_KEY_FILE,
            ):
                (staging / name).replace(output_dir / name)
            if not annotated_video:
                # An earlier run's annotated video would no longer match these results.
                (output_dir / "annotated.mp4").unlink(missing_ok=True)
            for warning in stats["quality"]["warnings"]:
                print(f"Note: {warning}", file=sys.stderr)
            saved = [output_dir / "annotated.mp4"] if annotated_video else []
            print(
                f"Saved {' and '.join(str(path) for path in [*saved, output_dir / 'stats.json'])}",
                file=sys.stderr,
            )
            print(f"Saved {output_dir / 'landing_heatmap.png'}", file=sys.stderr)
            return stats
    finally:
        capture.release()


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Offline pickleball analysis with estimated stats."
    )
    parser.add_argument("--input", type=Path, default=Path("input/sample.mp4"))
    parser.add_argument("--output-dir", type=Path, default=Path("output"))
    parser.add_argument("--recalibrate", action="store_true", help="Select court corners again.")
    parser.add_argument(
        "--reanalyze",
        action="store_true",
        help="Reuse validated tracks to update statistics and overlays without inference.",
    )
    parser.add_argument(
        "--prepare",
        action="store_true",
        help="Convert to a constant-frame-rate MP4 first (automatic for non-MP4 input).",
    )
    parser.add_argument(
        "--stream",
        action="store_true",
        help="Flush one JSON line per frame with coordinates and motion estimates to stdout.",
    )
    parser.add_argument(
        "--annotated-video",
        action=argparse.BooleanOptionalAction,
        default=True,
        help="Write annotated.mp4, the video with its overlays and statistics drawn in "
        "(default). --no-annotated-video skips it, saving about a third of the time; the "
        "desktop/web app draws the overlays live over the run's prepared.mp4 (made for non-MP4 "
        "input or with --prepare), with its sound.",
    )
    args = parser.parse_args(argv)
    destination = sys.stdout if args.stream else None
    config = CONFIG
    if not args.annotated_video:
        config = deepcopy(CONFIG)
        config["visual"]["annotated_video"] = False
    try:
        with contextlib.redirect_stdout(sys.stderr):
            stats = run_pipeline(
                args.input,
                args.output_dir,
                args.recalibrate,
                config=config,
                reanalyze=args.reanalyze,
                stream_output=destination,
                prepare=args.prepare,
            )
    except KeyboardInterrupt:
        print(
            "Processing cancelled; completed outputs from earlier runs are preserved.",
            file=sys.stderr,
        )
        return 130
    except Exception as exc:  # noqa: BLE001 - CLI boundary: report it, exit 1
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    if args.stream:
        print(json.dumps({"type": "summary", "stats": stats}, allow_nan=False), flush=True)
    else:
        print(json.dumps(stats, indent=2, allow_nan=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

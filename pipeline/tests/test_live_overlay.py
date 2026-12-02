"""The web app's live video overlay: it draws what annotated.mp4 had burnt in, frame for frame,
and the app plays a game's own recording (with its sound) under it."""

import gzip
import json
import os
import shutil
import subprocess
import tempfile
import threading
import unittest
from http.client import HTTPConnection
from pathlib import Path
from unittest.mock import Mock, patch

import cv2
import numpy as np
from helpers import settings, sign_in
from vantage.ball_physics import build_trajectory
from vantage.coaching_server import CoachingServer
from vantage.court import compute_homography, save_calibration
from vantage.live_overlay import (
    OVERLAY_FILE,
    OVERLAY_KEY_FILE,
    OverlayUnavailable,
    build_overlay,
    overlay_data,
    overlay_key,
    saved_overlay,
)
from vantage.main import main, run_pipeline
from vantage.records import Detection, FrameRecord
from vantage.visualize import Overlay

OVERLAY_JS = Path(__file__).resolve().parents[1] / "vantage" / "web" / "overlay.js"
NODE = shutil.which("node")
FRAMES, FPS, WIDTH, HEIGHT = 90, 30, 320, 240


class ParityDetector:
    """Two players, one half out of the frame, and a ball that bounces twice: with a short gap the
    trajectory interpolates, a long one it coasts into and starts a new segment after, and a
    second ball track."""

    def __init__(self, config, width, height, fps, work_dir):
        pass

    def process(self, frame, index, time_s):
        players = [
            Detection((-12 + index, 90, 30 + index, 200), 0.9, 7, 0),
            Detection((210, 70, 250, 160 + index % 3), 0.8, 9, 0),
        ]
        ball = None
        if index <= 40 and index not in (24, 25, 26):
            x, y = 150 + index, 170 - abs(index - 15) * 3
            ball = Detection((x - 2, y - 2, x + 2, y + 2), 0.9, 1, 32)
        elif index >= 52:
            x, y = 100 + index, 175 - abs(index - 70) * 3
            ball = Detection((x - 2, y - 2, x + 2, y + 2), 0.9, 2, 32)
        return FrameRecord(index, time_s, players=players, ball=ball)


def web_settings(annotated_video=True):
    config = settings()
    config["runtime"]["progress_every_s"] = float("inf")
    # The web app's style: no statistics panel, no tracker IDs (coaching_jobs._pipeline_config).
    config["visual"].update(stats_panel=False, track_labels=False, annotated_video=annotated_video)
    return config


def make_run(root: Path, config, detector=ParityDetector):
    clip = root / "clip.mp4"
    writer = cv2.VideoWriter(str(clip), cv2.VideoWriter.fourcc(*"mp4v"), FPS, (WIDTH, HEIGHT))
    for _ in range(FRAMES):
        writer.write(np.full((HEIGHT, WIDTH, 3), 40, dtype=np.uint8))
    writer.release()
    run = root / "runs" / "game"
    corners = [[20, 220], [300, 220], [280, 20], [40, 20]]
    save_calibration(
        run, compute_homography(corners, WIDTH, HEIGHT, config), corners, WIDTH, HEIGHT
    )
    stats = run_pipeline(clip, run, config=config, detector_factory=detector)
    return clip, run, stats


def browser_commands(data):
    """What overlay.js draws for every frame of `data`, computed by overlay.js itself."""
    assert NODE is not None, "needs Node.js"
    script = """
    const fs = require("fs"), vm = require("vm");
    const context = {};
    vm.runInNewContext(fs.readFileSync(process.argv[1], "utf8"), context);
    const data = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
    const frames = [];
    for (let i = 0; i < data.frame_count; i++) frames.push(context.VantageOverlay.commands(data, i));
    process.stdout.write(JSON.stringify(frames));
    """
    with tempfile.NamedTemporaryFile("w", suffix=".json") as stream:
        json.dump(data, stream)
        stream.flush()
        result = subprocess.run(
            [NODE, "-e", script, str(OVERLAY_JS), stream.name],
            capture_output=True,
            text=True,
            check=True,
        )
    return json.loads(result.stdout)


class LiveOverlayParityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    @unittest.skipUnless(NODE, "needs Node.js, as scripts/test.sh's JavaScript tests do")
    def test_the_browser_draws_what_annotated_mp4_had_burnt_in_frame_for_frame(self):
        frames: list[list[tuple[str, tuple[object, ...]]]] = []
        drawing = threading.local()
        original = Overlay.draw

        def draw(self, frame, record, sample, speed):
            frames.append([])
            drawing.active = True
            try:
                return original(self, frame, record, sample, speed)
            finally:
                drawing.active = False

        def recorded(name):
            real = getattr(cv2, name)

            def call(*args):
                if getattr(drawing, "active", False):
                    frames[-1].append((name, args[1:]))
                return real(*args)

            return call

        with (
            patch.object(Overlay, "draw", draw),
            patch.multiple(
                cv2, **{n: recorded(n) for n in ("rectangle", "circle", "line", "putText")}
            ),
        ):
            _, run, stats = make_run(self.root, web_settings())
        self.assertEqual(len(frames), FRAMES)
        data = build_overlay(run)
        # The fixture reaches every kind of drawing: interpolated and coasted ball positions, more
        # than one trajectory segment, bounce calls, and a box clamped at the frame's edge.
        trail = [point for point in data["trail"] if point]
        self.assertTrue(any(point[2] == 0 for point in trail))
        self.assertGreater(len({point[3] for point in trail}), 1)
        self.assertTrue(stats["in_out_calls"])
        self.assertEqual(data["players"][0][0], 0)

        def rgb(bgr):
            return [bgr[2], bgr[1], bgr[0]]

        def expected(name, args):
            if name == "rectangle":
                p1, p2, color, thickness = args[:4]
                return {"kind": "rect", "box": [*p1, *p2], "color": rgb(color), "width": thickness}
            if name == "circle":
                center, radius, color, thickness = args[:4]
                item = {"kind": "circle", "center": list(center), "radius": radius}
                item.update(color=rgb(color), fill=thickness < 0)
                return {**item, "width": thickness} if thickness >= 0 else item
            if name == "line":
                p1, p2, color, thickness = args[:4]
                item = {"kind": "line", "from": list(p1), "to": list(p2), "color": rgb(color)}
                return {**item, "width": thickness}
            text, origin, font, scale, color, thickness = args[:6]
            width = cv2.getTextSize(text, font, scale, thickness)[0][0]
            item = {"kind": "text", "at": list(origin), "text": text, "color": rgb(color)}
            return {**item, "textWidth": width}

        def drawn(item):
            item = {key: value for key, value in item.items() if key != "role"}
            if item.get("fill"):
                item.pop("width")
            return item

        browser = browser_commands(data)
        self.assertEqual(len(browser), FRAMES)
        for index, (renderer, live) in enumerate(zip(frames, browser, strict=True)):
            with self.subTest(frame=index):
                self.assertEqual(
                    [drawn(item) for item in live], [expected(n, a) for n, a in renderer]
                )

    def test_rebuilt_from_saved_files_as_the_pipeline_had_it_in_memory(self):
        config = web_settings(annotated_video=False)
        records = []

        class Recording(ParityDetector):
            def process(self, frame, index, time_s):
                record = super().process(frame, index, time_s)
                records.append(record)
                return record

        _, run, stats = make_run(self.root, config, Recording)
        samples = build_trajectory(records, np.eye(3), WIDTH, HEIGHT, config)
        in_memory = overlay_data(records, samples, stats["in_out_calls"], WIDTH, HEIGHT, FPS)
        self.assertEqual(build_overlay(run), json.loads(json.dumps(in_memory)))
        # The analysis saved that same overlay beside the run, keyed by what it was drawn from.
        saved = saved_overlay(run, overlay_key(run, json.loads((run / "stats.json").read_text())))
        assert saved is not None
        self.assertEqual(json.loads(gzip.decompress(saved)), build_overlay(run))

    def test_a_saved_overlay_stays_current_until_what_it_was_drawn_from_changes(self):
        _, run, _ = make_run(self.root, web_settings(annotated_video=False))

        def current():
            stats = json.loads((run / "stats.json").read_text())
            return saved_overlay(run, overlay_key(run, stats)) is not None

        self.assertTrue(current())
        # The app renames the input and the game in stats.json after analysis: still current.
        stats = json.loads((run / "stats.json").read_text())
        stats.update(input="/elsewhere/source.mp4", session_name="Tuesday league")
        stats["quality"]["warnings"].append("The detector processed synthetic footage.")
        (run / "stats.json").write_text(json.dumps(stats))
        self.assertTrue(current())
        # New tracking data, or analysis settings the drawing depends on: stale.
        os.utime(run / "tracks.jsonl", ns=(1, 1))
        self.assertFalse(current())

    def test_the_trail_follows_the_settings_the_game_was_analyzed_with(self):
        _, run, _ = make_run(self.root, web_settings(annotated_video=False))
        coasted = sum(point is not None for point in build_overlay(run)["trail"])
        stats = json.loads((run / "stats.json").read_text())
        stats["analysis_config"]["trajectory"]["coast_s"] = 0.0
        (run / "stats.json").write_text(json.dumps(stats))
        self.assertLess(sum(point is not None for point in build_overlay(run)["trail"]), coasted)

    def test_missing_or_inconsistent_tracking_makes_the_overlay_unavailable(self):
        _, run, _ = make_run(self.root, web_settings(annotated_video=False))
        tracks = (run / "tracks.jsonl").read_text().splitlines(keepends=True)
        for broken in ("".join(tracks[:-1]), "".join(tracks[1:]), "not json\n" + "".join(tracks)):
            (run / "tracks.jsonl").write_text(broken)
            with self.subTest(lines=broken[:20]), self.assertRaises(OverlayUnavailable):
                build_overlay(run)
        (run / "tracks.jsonl").unlink()
        with self.assertRaises(OverlayUnavailable):
            build_overlay(run)
        (run / "stats.json").write_text("{}")
        with self.assertRaises(OverlayUnavailable):
            build_overlay(run)


class AnnotatedVideoTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def test_without_the_annotated_video_nothing_is_rendered_and_a_stale_one_goes(self):
        config = web_settings()
        clip, run, _ = make_run(self.root, config)
        self.assertTrue((run / "annotated.mp4").is_file())
        config["visual"]["annotated_video"] = False
        with patch("vantage.visualize.render_video", side_effect=AssertionError("rendered")):
            stats = run_pipeline(clip, run, config=config, detector_factory=ParityDetector)
        self.assertFalse((run / "annotated.mp4").exists())
        self.assertNotIn("audio_preserved", stats["video"])
        self.assertNotIn("encoded_width", stats["video"])
        for name in ("tracks.jsonl", "stats.json", "events.jsonl", "landing_heatmap.png"):
            self.assertTrue((run / name).is_file(), name)

    def test_the_command_line_renders_it_unless_told_not_to(self):
        clip, run, _ = make_run(self.root, web_settings(annotated_video=False))
        cached = ["--input", str(clip), "--output-dir", str(run), "--reanalyze"]
        with patch("sys.stdout"), patch("sys.stderr"):
            self.assertEqual(main([*cached, "--no-annotated-video"]), 0)
            self.assertFalse((run / "annotated.mp4").exists())
            self.assertEqual(main(cached), 0)
        self.assertTrue((run / "annotated.mp4").is_file())


class ServerTests(unittest.TestCase):
    """A saved game plays its own recording under the live overlay; command-line runs that only
    have annotated.mp4 still play that."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        clip, self.run_dir, _ = make_run(self.root, web_settings(annotated_video=False))
        # As an upload's run has it: the analyzed video beside its analysis.
        shutil.copy2(clip, self.run_dir / "source.mp4")
        jobs = patch("vantage.coaching_server.AnalysisJobs", return_value=Mock())
        jobs.start()
        self.addCleanup(jobs.stop)
        self.server = CoachingServer(("127.0.0.1", 0), self.root / "runs")
        self.cookie = sign_in(self.server)
        thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join, 3)
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        (self.sid,) = self.server.library.directories()

    def request(self, path, headers=None):
        connection = HTTPConnection("127.0.0.1", self.server.server_port, timeout=5)
        try:
            connection.request("GET", path, headers={"Cookie": self.cookie, **(headers or {})})
            response = connection.getresponse()
            return response.status, response.read(), dict(response.getheaders())
        finally:
            connection.close()

    def session(self):
        status, body, _ = self.request(f"/api/sessions/{self.sid}")
        self.assertEqual(status, 200)
        return json.loads(body)

    def test_a_game_plays_its_recording_with_the_overlay_drawn_live(self):
        session = self.session()
        self.assertEqual(session["video_url"], f"/media/{self.sid}/source.mp4")
        self.assertEqual(session["overlay_url"], f"/api/sessions/{self.sid}/overlay")
        status, body, headers = self.request(session["video_url"], {"Range": "bytes=0-9"})
        self.assertEqual((status, headers["Content-Type"]), (206, "video/mp4"))
        self.assertEqual(body, (self.run_dir / "source.mp4").read_bytes()[:10])
        status, plain, headers = self.request(session["overlay_url"])
        self.assertEqual(status, 200)
        self.assertNotIn("Content-Encoding", headers)
        self.assertEqual(json.loads(plain), build_overlay(self.run_dir))
        status, packed, headers = self.request(
            session["overlay_url"], {"Accept-Encoding": "br, gzip;q=0.8"}
        )
        self.assertEqual((status, headers["Content-Encoding"]), (200, "gzip"))
        self.assertEqual(gzip.decompress(packed), plain)
        self.assertLess(len(packed), len(plain))
        refused = self.request(session["overlay_url"], {"Accept-Encoding": "gzip;q=0"})
        self.assertNotIn("Content-Encoding", refused[2])
        listing = json.loads(self.request("/api/sessions")[1])
        self.assertTrue(listing["sessions"][0]["has_video"])

    def test_the_overlay_the_analysis_saved_is_served_and_rebuilt_once_when_stale(self):
        overlay = f"/api/sessions/{self.sid}/overlay"
        with patch("vantage.coaching_server.build_overlay", wraps=build_overlay) as built:
            for _ in range(2):
                self.assertEqual(self.request(overlay)[0], 200)
            self.assertEqual(built.call_count, 0)  # nothing read from tracks.jsonl
            # Tracking data newer than the overlay.
            os.utime(self.run_dir / "tracks.jsonl", ns=(1, 1))
            for _ in range(2):
                self.assertEqual(self.request(overlay)[0], 200)
            self.assertEqual(built.call_count, 1)  # rebuilt, saved, then served from the file

    def test_a_game_analyzed_before_gets_its_overlay_built_once_and_saved(self):
        (self.run_dir / OVERLAY_FILE).unlink()
        (self.run_dir / OVERLAY_KEY_FILE).unlink()
        shutil.copy2(self.run_dir / "source.mp4", self.run_dir / "annotated.mp4")
        # At startup, before it's opened, it keeps its annotated video's playback copy.
        self.assertEqual(self.server.library.videos(), [self.run_dir / "annotated.mp4"])
        with patch("vantage.coaching_server.build_overlay", wraps=build_overlay) as built:
            self.assertEqual(self.session()["overlay_url"], f"/api/sessions/{self.sid}/overlay")
            self.assertEqual(self.request(f"/api/sessions/{self.sid}/overlay")[0], 200)
            self.session()
            self.assertEqual(built.call_count, 1)
        self.assertTrue((self.run_dir / OVERLAY_FILE).is_file())
        # Opened once, it plays its recording from then on, and its copy goes at the next start.
        self.assertEqual(self.server.library.videos(), [])

    def test_a_game_whose_overlay_cant_be_built_plays_its_annotated_video(self):
        # An older game with annotated.mp4 beside a tracks.jsonl that was cut short.
        shutil.copy2(self.run_dir / "source.mp4", self.run_dir / "annotated.mp4")
        (self.run_dir / OVERLAY_FILE).unlink()
        (self.run_dir / OVERLAY_KEY_FILE).unlink()
        tracks = (self.run_dir / "tracks.jsonl").read_text().splitlines(keepends=True)
        (self.run_dir / "tracks.jsonl").write_text("".join(tracks[:-5]))
        with patch("vantage.coaching_server.build_overlay", wraps=build_overlay) as built:
            for _ in range(3):
                session = self.session()
                self.assertEqual(session["video_url"], f"/media/{self.sid}/playback.mp4")
                self.assertIsNone(session["overlay_url"])
                self.assertEqual(self.request(f"/api/sessions/{self.sid}/overlay")[0], 422)
            # The failure is remembered: tracks.jsonl isn't read again on every request.
            self.assertEqual(built.call_count, 1)
        # Its playback copy is kept at startup, as it still plays it.
        self.assertEqual(self.server.library.videos(), [self.run_dir / "annotated.mp4"])

    def test_older_games_keep_playing(self):
        shutil.copy2(self.run_dir / "source.mp4", self.run_dir / "annotated.mp4")
        # A game analyzed before: its recording and annotated.mp4 both. It plays the recording.
        self.assertEqual(self.session()["video_url"], f"/media/{self.sid}/source.mp4")
        self.assertEqual(self.server.library.videos(), [])
        # A command-line run has annotated.mp4 alone, with its overlay burnt in: that, no live one.
        (self.run_dir / "source.mp4").unlink()
        session = self.session()
        self.assertEqual(session["video_url"], f"/media/{self.sid}/playback.mp4")
        self.assertIsNone(session["overlay_url"])
        self.assertEqual(self.server.library.videos(), [self.run_dir / "annotated.mp4"])
        # One whose prepared.mp4 isn't the video it analyzed (a folder reused for another clip)
        # plays the annotated video rather than boxes over the wrong frames.
        (self.run_dir / "prepared.mp4").write_bytes(b"another recording")
        self.assertEqual(self.session()["video_url"], f"/media/{self.sid}/playback.mp4")
        (self.run_dir / "annotated.mp4").unlink()
        session = self.session()
        self.assertEqual(session["video_url"], f"/media/{self.sid}/prepared.mp4")
        self.assertIsNone(session["overlay_url"])

    def test_a_game_without_its_tracking_plays_without_an_overlay(self):
        (self.run_dir / "tracks.jsonl").unlink()
        session = self.session()
        self.assertEqual(session["video_url"], f"/media/{self.sid}/source.mp4")
        self.assertIsNone(session["overlay_url"])
        status, body, _ = self.request(f"/api/sessions/{self.sid}/overlay")
        self.assertEqual(status, 422)
        self.assertNotIn(str(self.root), body.decode())
        self.assertEqual(self.request(f"/api/sessions/{'0' * 20}/overlay")[0], 404)

    def test_a_finished_analysis_neither_builds_an_overlay_nor_converts_video(self):
        with (
            patch.object(self.server.playback, "get", side_effect=AssertionError("converted")),
            patch("vantage.coaching_server.build_overlay", side_effect=AssertionError("built")),
        ):
            self.server._prepare_playback(self.run_dir)
            self.assertEqual(self.request(f"/api/sessions/{self.sid}/overlay")[0], 200)


class AcceptEncodingTests(unittest.TestCase):
    def test_gzip_is_sent_only_when_the_browser_takes_it(self):
        from vantage.coaching_server import _accepts_gzip

        for header, expected in (
            ("gzip, deflate, br", True),
            ("br, gzip;q=0.8", True),
            ("GZIP", True),
            ("x-gzip", True),
            ("*", True),
            ("br, *;q=0.5", True),
            ("", False),
            ("identity", False),
            ("br, deflate", False),
            ("gzip;q=0", False),
            ("*;q=0", False),
            ("gzip;q=nonsense", False),
            # A coding named outright overrides the wildcard, either way round (RFC 9110).
            ("gzip;q=0, *", False),
            ("*, gzip;q=0", False),
            ("*;q=0, gzip", True),
        ):
            with self.subTest(header=header):
                self.assertIs(_accepts_gzip(header), expected)


if __name__ == "__main__":
    unittest.main()

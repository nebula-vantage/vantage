"""Server ownership holds during partial startup and failed cleanup."""

import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from vantage.coaching_server import CoachingServer, main


class ServerLifecycleTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)

    def test_partial_startup_releases_socket_workers_and_temporary_files(self):
        for boundary in ("PlaybackCache", "AnalysisJobs", "CoachService"):
            with self.subTest(boundary=boundary):
                # Initialised in two steps to keep the half-built server that __init__ raised from.
                server = CoachingServer.__new__(CoachingServer)
                with (
                    patch(
                        f"vantage.coaching_server.{boundary}",
                        side_effect=RuntimeError("startup failed"),
                    ),
                    self.assertRaisesRegex(RuntimeError, "startup failed"),
                ):
                    CoachingServer.__init__(server, ("127.0.0.1", 0), self.root)
                self.assertEqual(server.socket.fileno(), -1)
                self.assertFalse(list(self.root.glob(".vantage/playback/.playback-*")))
                if hasattr(server, "jobs"):
                    server.jobs._worker.join(timeout=2)
                    self.assertFalse(server.jobs._worker.is_alive())
                # HTTPServer also closes itself on bind failures: repeated close is safe.
                server.server_close()

    def test_cleanup_failure_still_releases_remaining_resources(self):
        with patch("vantage.coaching_server.CoachService") as coach:
            coach.return_value.close.side_effect = RuntimeError("close failed")
            server = CoachingServer(("127.0.0.1", 0), self.root)
        with self.assertRaisesRegex(RuntimeError, "close failed"):
            server.server_close()
        server.jobs._worker.join(timeout=2)
        self.assertFalse(server.jobs._worker.is_alive())
        self.assertFalse(list(self.root.glob(".vantage/playback/.playback-*")))
        self.assertEqual(server.socket.fileno(), -1)
        server.server_close()
        coach.return_value.close.assert_called_once()

    def test_playback_copies_live_with_the_library_and_stale_ones_go_at_startup(self):
        cache = self.root / ".vantage" / "playback"
        cache.mkdir(parents=True)
        orphan = cache / ("h264-v1-" + "0" * 64 + ".mp4")
        orphan.write_bytes(b"copy of a deleted game")
        server = CoachingServer(("127.0.0.1", 0), self.root)
        try:
            self.assertEqual(server.playback.cache_dir, cache.resolve())
            self.assertFalse(orphan.exists())
        finally:
            server.server_close()
            server.jobs._worker.join(timeout=2)

    def test_bind_failure_can_be_closed_repeatedly(self):
        server = CoachingServer.__new__(CoachingServer)
        with (
            patch.object(CoachingServer, "server_bind", side_effect=OSError("bind failed")),
            self.assertRaisesRegex(OSError, "bind failed"),
        ):
            CoachingServer.__init__(server, ("127.0.0.1", 0), self.root)
        self.assertEqual(server.socket.fileno(), -1)
        server.server_close()

    def test_browser_launch_failure_closes_server(self):
        with (
            patch("vantage.coaching_server.CoachingServer") as server,
            patch("vantage.coaching_server.webbrowser.open", side_effect=OSError("browser failed")),
            patch("builtins.print"),
            self.assertRaisesRegex(OSError, "browser failed"),
        ):
            main(["--open", "--runs-dir", str(self.root)])
        server.return_value.server_close.assert_called_once()
        server.return_value.serve_forever.assert_not_called()

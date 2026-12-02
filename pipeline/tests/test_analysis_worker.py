"""Each analysis runs in a worker process of its own, so the server keeps answering while the
detector runs. The pipelines here are worker_fixtures', which the spawned process imports."""

import io
import json
import multiprocessing
import os
import tempfile
import time
import unittest
from copy import deepcopy
from pathlib import Path
from unittest.mock import patch

import cv2
import numpy as np
from vantage.coaching_jobs import AnalysisCancelled, AnalysisJobs, _analysis_process
from vantage.config import CONFIG

CORNERS = [[10, 110], [170, 110], [170, 10], [10, 10]]


def alive(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


class WorkerProcessTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name).resolve()
        clip = self.root / "clip.mp4"
        writer = cv2.VideoWriter(str(clip), cv2.VideoWriter.fourcc(*"mp4v"), 6, (180, 120))
        for i in range(12):
            frame = np.full((120, 180, 3), 50, np.uint8)
            cv2.circle(frame, (20 + i * 5, 60), 4, (255, 255, 255), -1)
            writer.write(frame)
        writer.release()
        self.data = clip.read_bytes()
        model = self.root / "test-model.pt"
        model.write_bytes(b"test-only-placeholder")
        environment = patch.dict(os.environ, {"VANTAGE_MODEL_PATH": str(model)})
        environment.start()
        self.addCleanup(environment.stop)
        self.jobs = AnalysisJobs(self.root / "runs")
        # The worker would otherwise import PyTorch to pick the GPU: settings of its own instead.
        self.jobs.pipeline_config = deepcopy(CONFIG)
        self.addCleanup(self.close)

    def close(self):
        self.jobs.close()
        self.jobs._worker.join(timeout=10)

    def wait_for(self, identity, condition, timeout=30):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            job = self.jobs.get(identity)
            if condition(job):
                return job
            time.sleep(0.02)
        raise self.failureException(f"Timed out: {self.jobs.get(identity)}")

    def start(self, pipeline):
        self.jobs.pipeline = f"worker_fixtures:{pipeline}"
        job = self.jobs.create_upload("Weekend match.mp4", io.BytesIO(self.data), len(self.data))
        self.wait_for(job["id"], lambda j: j["status"] == "awaiting_calibration")
        return self.jobs.start(job["id"], CORNERS)["id"]

    def worker_pid(self, identity):
        path = self.jobs.uploads / identity / "result" / "worker.pid"
        deadline = time.monotonic() + 30
        while not (path.is_file() and path.read_text()):
            self.assertLess(time.monotonic(), deadline, "the worker never started")
            time.sleep(0.02)
        return int(path.read_text())

    def test_analysis_runs_in_its_own_process_and_reports_progress(self):
        identity = self.start("quick")
        progress = self.wait_for(identity, lambda j: j["frames_done"] or j["status"] == "completed")
        self.assertIn(progress["status"], ("analyzing", "completed"))
        done = self.wait_for(identity, lambda j: j["status"] in ("completed", "failed"))
        self.assertEqual(done["status"], "completed", done)
        self.assertEqual((done["frames_done"], done["total_frames"]), (12, 12))
        (run,) = [p for p in (self.root / "runs").iterdir() if not p.name.startswith(".")]
        stats = json.loads((run / "stats.json").read_text())
        self.assertNotEqual(stats["worker_pid"], os.getpid())
        self.assertFalse(alive(stats["worker_pid"]))
        self.assertEqual(stats["half_precision"], CONFIG["detection"]["half_precision"])
        self.assertTrue((run / "source.mp4").is_file())
        self.assertEqual(multiprocessing.active_children(), [])

    def test_cancelling_stops_the_worker_process_and_discards_its_work(self):
        identity = self.start("endless")
        pid = self.worker_pid(identity)
        self.wait_for(identity, lambda j: j["frames_done"] > 0)
        self.assertEqual(self.jobs.cancel(identity)["status"], "cancelled")
        deadline = time.monotonic() + 10
        while (
            alive(pid) or (self.jobs.uploads / identity).exists()
        ) and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse(alive(pid))
        self.assertFalse((self.jobs.uploads / identity).exists())
        self.assertEqual(list((self.root / "runs").glob("*/stats.json")), [])

    def test_a_worker_that_reports_no_progress_is_terminated_when_cancelled(self):
        with patch("vantage.coaching_jobs.CANCEL_GRACE_S", 0.2):
            identity = self.start("silent")
            pid = self.worker_pid(identity)
            self.jobs.cancel(identity)
            deadline = time.monotonic() + 10
            while alive(pid) and time.monotonic() < deadline:
                time.sleep(0.02)
        self.assertFalse(alive(pid))
        self.assertEqual(self.jobs.get(identity)["status"], "cancelled")

    def test_closing_the_server_stops_a_running_worker(self):
        identity = self.start("endless")
        pid = self.worker_pid(identity)
        self.jobs.close()
        self.jobs._worker.join(timeout=10)
        self.assertFalse(self.jobs._worker.is_alive())
        self.assertFalse(alive(pid))

    def test_a_worker_that_dies_fails_its_job_with_a_safe_message(self):
        with self.assertLogs("vantage.coaching_jobs", level="ERROR") as logs:
            identity = self.start("crash")
            done = self.wait_for(identity, lambda j: j["status"] in ("completed", "failed"))
        self.assertEqual(done["status"], "failed")
        self.assertIn("Analysis couldn't finish", done["error"])
        self.assertIn("exited (3)", "\n".join(logs.output))
        # The job reports its failure first, then its worker thread removes the upload.
        deadline = time.monotonic() + 10
        while (self.jobs.uploads / identity).exists() and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertFalse((self.jobs.uploads / identity).exists())

    def test_failures_keep_details_in_the_log_and_upload_errors_reach_the_browser(self):
        with self.assertLogs("vantage.coaching_jobs", level="ERROR") as logs:
            identity = self.start("fail")
            done = self.wait_for(identity, lambda j: j["status"] in ("completed", "failed"))
        self.assertNotIn("secret", done["error"])
        self.assertIn("secret/path/to/model", "\n".join(logs.output))
        identity = self.start("refuse")
        done = self.wait_for(identity, lambda j: j["status"] in ("completed", "failed"))
        self.assertEqual(done["error"], "This clip's court can't be measured.")


class WorkerLifeTests(unittest.TestCase):
    """_analysis_process itself, run here: it stops when the server can't hear it any more."""

    class Connection:
        def __init__(self, broken=False):
            self.sent, self.broken, self.closed = [], broken, False

        def send(self, message):
            if self.broken:
                raise BrokenPipeError
            self.sent.append(message)

        def close(self):
            self.closed = True

    def run_worker(self, connection, pipeline="worker_fixtures:endless"):
        # In a real worker it ignores Ctrl+C; this test process keeps its own handler.
        with (
            tempfile.TemporaryDirectory() as folder,
            patch("vantage.coaching_jobs.signal.signal") as handler,
        ):
            _analysis_process(
                connection,
                multiprocessing.Event(),
                pipeline,
                str(Path(folder) / "source.mp4"),
                folder,
                "model.pt",
                deepcopy(CONFIG),
            )
        handler.assert_called_once()
        self.assertTrue(connection.closed)

    def test_it_stops_when_the_server_that_started_it_is_gone(self):
        parent = os.getppid()
        connection = self.Connection()
        # The server dies after three progress reports: the worker is adopted by another process.
        with patch("os.getppid", side_effect=[parent, parent, parent, parent, 1, 1]):
            self.run_worker(connection)
        self.assertEqual([m[0] for m in connection.sent], ["progress"] * 3 + ["cancelled"])

    def test_it_stops_when_its_reports_cant_be_delivered(self):
        connection = self.Connection(broken=True)
        self.run_worker(connection)
        self.assertEqual(connection.sent, [])

    def test_cancellation_is_an_exception_the_pipeline_cannot_mistake_for_success(self):
        self.assertTrue(issubclass(AnalysisCancelled, RuntimeError))


if __name__ == "__main__":
    unittest.main()

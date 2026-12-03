"""Bounded local video uploads and asynchronous analysis for the coaching app.

Uploads and unfinished results are private. A complete, validated run is published
with one directory rename, so the session library never sees partial analysis.
The worker uses the real desktop pipeline; tests replace that boundary explicitly.
"""

from __future__ import annotations

import hashlib
import importlib
import importlib.util
import json
import logging
import math
import multiprocessing
import os
import queue
import re
import shutil
import signal
import threading
import time
import traceback
import uuid
from contextlib import suppress
from copy import deepcopy
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Any, Protocol

from vantage.coaching import build_report, validate_stats
from vantage.config import CONFIG
from vantage.game_names import game_name, recorded_time
from vantage.main import run_pipeline
from vantage.video_input import prepare_video

# Phones record about 60 MB a minute at 1080p30 and 90 MB at 1080p60 (HEVC), so a whole
# 20-minute game is 1.2 to 1.8 GB. MAX_DURATION_S and MAX_FRAMES bound the work; this bounds disk.
MAX_UPLOAD_BYTES = 4 * 1024**3
MAX_DURATION_S = 20 * 60
MAX_FRAMES = 72_000
# Jobs live in this server's memory and never resume after a restart, so an upload folder last
# touched this long ago belongs to a server that stopped (killed, crashed or restarted mid-job).
STALE_UPLOAD_S = 12 * 60 * 60
MAX_PIXELS = 4096 * 2160
MAX_ACTIVE_JOBS = 8
MAX_JOBS = 20
ALLOWED_SUFFIXES = {".mp4", ".mov", ".m4v", ".webm", ".avi"}
TERMINAL = {"completed", "failed", "cancelled"}
LOGGER = logging.getLogger(__name__)


class AnalysisCancelled(RuntimeError):
    """Raised by progress callbacks to stop the pipeline and discard staging."""


class UploadError(ValueError):
    """An actionable input problem that can safely be shown in the browser."""


class ByteStream(Protocol):
    """Where an upload is read from: the request body, or a file in tests."""

    def read(self, size: int, /) -> bytes: ...


@dataclass
class _Job:
    public: dict
    directory: Path
    source: Path
    model: Path
    result: Path
    destination: Path
    cancelled: threading.Event = field(default_factory=threading.Event)
    # The uploaded file's name, to rename the game once its recording time is known.
    filename: str = ""
    busy: bool = False
    synthetic: bool = False
    last_saved: float = 0
    # Set once the game is in the library: from then on the job can't be cancelled.
    published: bool = False


def library_id(root: Path, directory: Path) -> str:
    """The ID the games library lists a run folder under: a hash of its path inside the library
    (coaching_server.SessionLibrary), reported to the browser when an analysis finishes."""
    return hashlib.sha256(str(Path(directory).relative_to(root)).encode()).hexdigest()[:20]


def size_label(size: int) -> str:
    """'4 GB' or '512 MB', as the upload limit is shown."""
    return f"{size / 1024**3:g} GB" if size >= 1024**3 else f"{size // 1024**2} MB"


def _model_path():
    configured = os.environ.get("VANTAGE_MODEL_PATH", "").strip()
    return (
        Path(configured).expanduser()
        if configured
        else Path(__file__).resolve().parents[2] / "ml" / "models" / "pickleball-v1.pt"
    ).resolve()


def _read_video(path: Path):
    """Reject bad metadata before decoding/re-encoding an unbounded recording."""
    import cv2

    capture = cv2.VideoCapture(str(path))
    try:
        if not capture.isOpened():
            raise UploadError(
                "This file couldn't be opened as a video. It may be incomplete or damaged; "
                "try the original recording from your phone or camera."
            )
        fps = capture.get(cv2.CAP_PROP_FPS)
        frames = capture.get(cv2.CAP_PROP_FRAME_COUNT)
        width = capture.get(cv2.CAP_PROP_FRAME_WIDTH)
        height = capture.get(cv2.CAP_PROP_FRAME_HEIGHT)
        if not all(math.isfinite(value) and value > 0 for value in (fps, frames, width, height)):
            raise UploadError(
                "This video's timing or size couldn't be read; "
                "try the original recording from your phone or camera."
            )
        frames, width, height = round(frames), round(width), round(height)
        if not 1 <= fps <= 240 or frames < 1:
            raise UploadError("Use a video with a frame rate between 1 and 240 FPS.")
        duration = frames / fps
        if duration > MAX_DURATION_S + 1 / fps:
            raise UploadError("Choose a clip of 20 minutes or less.")
        if frames > MAX_FRAMES:
            raise UploadError(
                "This clip has more than 72,000 frames (10 minutes at 120 FPS). "
                "Trim it, or record at 30 or 60 FPS."
            )
        if width < 16 or height < 16 or width * height > MAX_PIXELS or max(width, height) > 7680:
            raise UploadError(
                "Use a video between 16 pixels and 4K resolution (up to 8.8 megapixels)."
            )
        ok, first = capture.read()
        if not ok or first is None:
            raise UploadError(
                "None of this video's frames could be read; "
                "try the original recording from your phone or camera."
            )
        if first.shape[:2] != (height, width):
            raise UploadError(
                "This video changes size partway through; "
                "try the original recording from your phone or camera."
            )
        return {
            "width": width,
            "height": height,
            "fps": fps,
            "frame_count": frames,
            "duration_s": duration,
        }, first
    finally:
        capture.release()


def _pipeline_config(model: Path):
    import torch

    config = deepcopy(CONFIG)
    config["model"] = {"path": str(model), "classes": {"player": 0, "ball": 1, "paddle": 2}}
    device = (
        "0" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"
    )
    config["detection"]["device"] = device
    # With a GPU (CUDA or Apple's MPS), detect at 1536 px and keep the ball from 0.25: on the team's
    # evaluation set (35,477 labeled pickleball frames, ml/evaluate_external.py) that tracks the
    # ball in 64.1% of labeled frames at 92.2% precision, against 60.0% at the same precision for
    # 1280 px and 0.20, and in half precision it's still faster than full precision at 1280 px.
    # A CPU runs neither half precision nor batches, so there it keeps 1280 px and 0.20.
    if device == "cpu":
        config["detection"]["ball_confidence"] = 0.20
    else:
        config["detection"]["image_size"] = 1536
        config["detection"]["ball_confidence"] = 0.25
        # Four frames per call at 1536 px, not eight: on an Apple GPU, eight 1536 px frames in half
        # precision returned no boxes at all in 4 of 5 runs, while batches of 2 and 4, and of 8 at
        # 1280 px, worked in every run.
        config["detection"]["batch_size"] = 4
    # The game page shows the statistics itself, and its 3D replay names players by court
    # position, so the video keeps boxes, the ball's trail and bounce calls, as the iPhone app's
    # playback does by default: no statistics panel, and no tracker IDs such as "Player 304".
    config["visual"]["stats_panel"] = False
    config["visual"]["track_labels"] = False
    # And no annotated.mp4: the game page plays source.mp4 itself, with its sound, and draws those
    # boxes, trail and bounce calls over it from tracks.jsonl (live_overlay.py, web/overlay.js).
    # Re-encoding every frame took about a third of the analysis, and four times the recording's
    # disk space, without its sound.
    config["visual"]["annotated_video"] = False
    return config


# Analysis runs in a process of its own, so the server keeps answering while the detector runs:
# in a thread of the server, inference, tracking and statistics held Python's interpreter lock
# against every page and API request. Spawned, not forked: a forked copy of a threaded server, or
# of Apple's GPU framework once loaded, isn't safe. The process imports the model (PyTorch and
# Ultralytics) itself, so the server never loads them, and it gives their memory back when done.
_PROCESSES = multiprocessing.get_context("spawn")
# The function the worker process runs, as "module:name" (tests name their own).
PIPELINE = "vantage.main:run_pipeline"
# How long a cancelled worker gets to stop at its next progress report before it's terminated.
CANCEL_GRACE_S = 2.0


def _analysis_process(connection, cancelled, pipeline, source, result, model, config):
    """A worker process's whole life: run `pipeline` on one calibrated upload, sending each
    progress report and then the outcome to the server. It stops at its next progress report when
    cancelled, or when the server that started it has gone (killed or restarted)."""
    # Ctrl+C in the server's terminal reaches this process too; the server stops it instead.
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    server = os.getppid()

    def progress(stage, count, total):
        if cancelled.is_set() or os.getppid() != server:
            raise AnalysisCancelled("Analysis cancelled.")
        try:
            connection.send(("progress", stage, count, total))
        except (OSError, EOFError, ValueError) as exc:
            raise AnalysisCancelled("The server stopped listening.") from exc

    outcome: tuple[Any, ...]
    try:
        module, _, name = pipeline.partition(":")
        run = getattr(importlib.import_module(module), name)
        if config is None:
            config = _pipeline_config(Path(model))
        stats = run(Path(source), Path(result), config=config, progress_callback=progress)
        outcome = ("done", stats)
    except AnalysisCancelled:
        outcome = ("cancelled",)
    except UploadError as exc:
        outcome = ("upload_error", str(exc))
    # The traceback goes to the server, which logs it; details never reach the browser.
    except BaseException:  # noqa: BLE001
        outcome = ("error", traceback.format_exc())
    try:
        connection.send(outcome)
    except (OSError, EOFError, ValueError):
        pass
    finally:
        connection.close()


class AnalysisJobs:
    """One serial daemon worker; bounded uploads and in-memory polling metadata.

    Browser refreshes may resume a job by ID while this server runs. Jobs are not
    resumed across server restarts; completed sessions remain ordinary run folders.
    Each analysis runs in a worker process (_analysis_process); `isolate=False` runs it in the
    worker thread instead, for tests that replace run_pipeline in this process.
    """

    def __init__(self, runs_dir: Path, prepare_playback=None, *, isolate=True):
        self.root = Path(runs_dir).resolve()
        # Called with a finished run's folder before its job reports it ready, so the game opens
        # with its video already playable in the browser instead of preparing it on first play.
        self._prepare_playback = prepare_playback
        self._isolate = isolate
        # What a worker process runs and with what settings (None: _pipeline_config of the model).
        self.pipeline = PIPELINE
        self.pipeline_config: dict[str, Any] | None = None
        self.uploads = self.root / ".uploads"
        self._jobs: dict[str, _Job] = {}
        self._lock = threading.RLock()
        # (job ID, "prepare" or "analyze"); None stops the worker.
        self._tasks: queue.Queue[tuple[str, str] | None] = queue.Queue()
        self._closed = False
        self._remove_stale_uploads()
        self._worker = threading.Thread(target=self._work, name="vantage-analysis", daemon=True)
        self._worker.start()

    def config(self):
        available = _model_path().is_file()
        if available:
            available = all(
                importlib.util.find_spec(name) is not None
                for name in ("cv2", "ultralytics", "imageio_ffmpeg", "torch")
            )
        result = {
            "analysis_available": available,
            "max_upload_bytes": MAX_UPLOAD_BYTES,
            "max_duration_s": MAX_DURATION_S,
            "max_frames": MAX_FRAMES,
        }
        if not available:
            result["analysis_error"] = (
                "Video analysis needs the trained pickleball model and Python dependencies. "
                "Run uv sync and provide ml/models/pickleball-v1.pt or VANTAGE_MODEL_PATH."
            )
        return result

    def create_upload(self, filename: object, stream: ByteStream, length: object):
        """Save an upload and queue its preparation. The name and length come from the request
        as sent, so both are checked here."""
        if (
            not isinstance(filename, str)
            or not filename
            or len(filename) > 255
            or any(ord(c) < 32 for c in filename)
        ):
            raise UploadError("Choose a video with a valid filename (up to 255 characters).")
        name = filename.replace("\\", "/").rsplit("/", 1)[-1]
        suffix = Path(name).suffix.lower()
        if suffix not in ALLOWED_SUFFIXES:
            raise UploadError("Choose an MP4, MOV, M4V, WebM, or AVI video.")
        if (
            isinstance(length, bool)
            or not isinstance(length, int)
            or not 0 < length <= MAX_UPLOAD_BYTES
        ):
            raise UploadError(f"Choose a nonempty video up to {size_label(MAX_UPLOAD_BYTES)}.")
        configuration = self.config()
        if not configuration["analysis_available"]:
            raise UploadError(configuration["analysis_error"])
        with self._lock:
            if self._closed:
                raise UploadError("The analysis service has stopped. Restart the workspace.")
            active = sum(job.public["status"] not in TERMINAL for job in self._jobs.values())
            if active >= MAX_ACTIVE_JOBS:
                raise UploadError(
                    "Too many videos are waiting. Finish or cancel an existing analysis first."
                )
            if len(self._jobs) >= MAX_JOBS:
                raise UploadError(
                    "This workspace has reached its upload limit. Restart it to analyze more videos."
                )
            self.root.mkdir(parents=True, exist_ok=True)
            if self.uploads.is_symlink():
                raise UploadError(
                    "The private upload folder is unavailable. Choose another runs directory."
                )
            self.uploads.mkdir(mode=0o700, exist_ok=True)
            identity = uuid.uuid4().hex
            directory = self.uploads / identity
            directory.mkdir(mode=0o700)
            slug = re.sub(r"[^a-zA-Z0-9]+", "-", Path(name).stem).strip("-")[:48] or "session"
            destination = self.root / f"{slug}-{identity[:8]}"
            public = {
                "id": identity,
                "name": game_name(name, datetime.now().astimezone()),
                "status": "preparing",
                "stage": "Uploading video",
                "progress": None,
                "frames_done": 0,
                "total_frames": 0,
                "error": None,
            }
            job = _Job(
                public,
                directory,
                directory / f"upload{suffix}",
                _model_path(),
                directory / "result",
                destination,
                filename=name,
                busy=True,
            )
            self._jobs[identity] = job
        try:
            remaining = length
            with job.source.open("xb") as target:
                while remaining:
                    self._check_cancel(job)
                    chunk = stream.read(min(1024 * 1024, remaining))
                    if not chunk or len(chunk) > remaining:
                        raise UploadError(
                            "The upload was interrupted. Choose the video and try again."
                        )
                    target.write(chunk)
                    remaining -= len(chunk)
            self._check_cancel(job)
            with self._lock:
                job.busy = False
                job.public["stage"] = "Preparing video"
                self._persist(job)
            self._tasks.put((identity, "prepare"))
            return self.get(identity)
        except Exception as exc:
            with self._lock:
                job.busy = False
                job.public.update(
                    status="cancelled" if job.cancelled.is_set() else "failed",
                    stage="Cancelled" if job.cancelled.is_set() else "Upload failed",
                    error=None
                    if job.cancelled.is_set()
                    else "The upload was interrupted. Please try again.",
                )
            self._cleanup(job)
            if isinstance(exc, (UploadError, AnalysisCancelled)):
                raise UploadError(str(exc)) from exc
            raise UploadError(
                "The upload could not be saved. Check free disk space and try again."
            ) from exc

    def get(self, identity: str):
        with self._lock:
            job = self._jobs.get(identity)
            return deepcopy(job.public) if job else None

    def preview(self, identity: str):
        with self._lock:
            job = self._jobs.get(identity)
            if not job or job.public["status"] in TERMINAL:
                return None
            path = job.directory / "preview.png"
            return path if path.is_file() else None

    def preview_at(self, identity: str, seconds: float):
        import cv2

        if not math.isfinite(seconds) or seconds < 0:
            return None
        with self._lock:
            job = self._jobs.get(identity)
            if not job or job.public["status"] != "awaiting_calibration":
                return None
            source = job.result / "source.mp4"
            video = job.public.get("video") or {}
            if not source.is_file():
                return None
            duration = float(video.get("duration_s") or 0)
            clamped = min(
                seconds, max(0.0, duration - 1.0 / max(1.0, float(video.get("fps") or 30)))
            )
            stamp_ms = round(clamped * 1000)
            if stamp_ms <= 0:
                path = job.directory / "preview.png"
                return path if path.is_file() else None
            cached = job.directory / f"preview-{stamp_ms}.png"
            if cached.is_file():
                return cached
        capture = cv2.VideoCapture(str(source))
        try:
            capture.set(cv2.CAP_PROP_POS_MSEC, float(stamp_ms))
            ok, frame = capture.read()
        finally:
            capture.release()
        if not ok or frame is None:
            return self.preview(identity)
        with self._lock:
            job = self._jobs.get(identity)
            if (
                not job
                or job.public["status"] != "awaiting_calibration"
                or not job.directory.is_dir()
            ):
                return None
            if cv2.imwrite(str(cached), frame, [cv2.IMWRITE_PNG_COMPRESSION, 3]):
                return cached
            return self.preview(identity)

    def start(self, identity: str, corners, synthetic=False):
        from vantage.court import compute_homography, save_calibration

        if not isinstance(synthetic, bool):
            raise UploadError("Synthetic footage must be true or false.")
        with self._lock:
            job = self._jobs.get(identity)
            if not job:
                raise UploadError("This upload is no longer available. Upload the video again.")
            if job.public["status"] != "awaiting_calibration":
                raise UploadError("Wait for the court preview before starting analysis.")
            if (
                not isinstance(corners, list)
                or len(corners) != 4
                or any(
                    not isinstance(point, list)
                    or len(point) != 2
                    or any(
                        isinstance(v, bool)
                        or not isinstance(v, (int, float))
                        or not -10_000_000 < v < 10_000_000
                        or not math.isfinite(v)
                        for v in point
                    )
                    for point in corners
                )
            ):
                raise UploadError(
                    "Select four court corners in order: near-left, near-right, far-right, far-left."
                )
            video = job.public["video"]
            try:
                homography = compute_homography(corners, video["width"], video["height"], CONFIG)
            except (ValueError, OverflowError) as exc:
                raise UploadError(
                    "Select four court corners forming a non-crossing court, inside the frame or "
                    "just outside it."
                ) from exc
            save_calibration(job.result, homography, corners, video["width"], video["height"])
            job.synthetic = synthetic
            job.public.update(status="queued", stage="Waiting for analysis", progress=0.0)
            self._persist(job)
            self._tasks.put((identity, "analyze"))
            return deepcopy(job.public)

    def cancel(self, identity: str):
        with self._lock:
            job = self._jobs.get(identity)
            if not job:
                raise UploadError("This upload is no longer available.")
            if job.public["status"] not in TERMINAL and not job.published:
                job.cancelled.set()
                job.public.update(status="cancelled", stage="Cancelled", progress=None, error=None)
                if not job.busy:
                    self._cleanup(job)
            return deepcopy(job.public)

    def close(self):
        with self._lock:
            if self._closed:
                return
            self._closed = True
            identities = list(self._jobs)
        for identity in identities:
            self.cancel(identity)
        self._tasks.put(None)

    def _check_cancel(self, job):
        if job.cancelled.is_set() or self._closed:
            raise AnalysisCancelled("Analysis cancelled.")

    def _run_pipeline(self, job, progress):
        """The pipeline's stats for a calibrated job, reporting through `progress` (which raises
        AnalysisCancelled once the job is cancelled): in a worker process, or in this thread."""
        source = job.result / "source.mp4"
        if not self._isolate:
            return run_pipeline(
                source, job.result, config=_pipeline_config(job.model), progress_callback=progress
            )
        receive, send = _PROCESSES.Pipe(duplex=False)
        cancelled = _PROCESSES.Event()
        process = _PROCESSES.Process(
            target=_analysis_process,
            args=(
                send,
                cancelled,
                self.pipeline,
                str(source),
                str(job.result),
                str(job.model),
                self.pipeline_config,
            ),
            name=f"vantage-analysis-{job.public['id'][:8]}",
            daemon=True,
        )
        try:
            process.start()
            send.close()

            def ended():
                # The pipe closes as the process dies, a moment before its exit code is known.
                process.join(5)
                return RuntimeError(f"Analysis process exited ({process.exitcode}).")

            while True:
                self._check_cancel(job)
                if not receive.poll(0.2):
                    if not process.is_alive() and not receive.poll():
                        raise ended()
                    continue
                try:
                    message = receive.recv()
                except EOFError as exc:
                    raise ended() from exc
                if message[0] == "progress":
                    progress(*message[1:])
                elif message[0] == "done":
                    return message[1]
                elif message[0] == "cancelled":
                    raise AnalysisCancelled("Analysis cancelled.")
                elif message[0] == "upload_error":
                    raise UploadError(message[1])
                else:
                    raise RuntimeError(f"Analysis process failed:\n{message[1]}")
        finally:
            cancelled.set()
            self._stop(process)
            send.close()
            receive.close()

    @staticmethod
    def _stop(process):
        """Wait for a worker process to end, as it does at once after its outcome or at its next
        progress report once cancelled; terminate it if it doesn't (busy loading the model, or
        computing statistics, which report no progress)."""
        if process.pid is None:
            return
        process.join(CANCEL_GRACE_S)
        if process.is_alive():
            process.terminate()
            process.join(2)
        if process.is_alive():
            process.kill()
            process.join()
        process.close()

    def _persist(self, job):
        """Write only status metadata; private source paths never enter the API."""
        if job.directory.is_dir():
            staged = job.directory / "job.tmp.json"
            staged.write_text(json.dumps(job.public, allow_nan=False) + "\n")
            staged.replace(job.directory / "job.json")
            job.last_saved = time.monotonic()

    def _cleanup(self, job):
        shutil.rmtree(job.directory, ignore_errors=True)

    def _remove_stale_uploads(self):
        """Delete upload folders a stopped server left behind: each holds a copy of a video (up to
        MAX_UPLOAD_BYTES) that nothing will use again. Recent ones are left alone, so a second
        server on the same library can't delete a job that's still running."""
        if not self.uploads.is_dir() or self.uploads.is_symlink():
            return
        cutoff = time.time() - STALE_UPLOAD_S
        try:
            folders = list(self.uploads.iterdir())
        except OSError:  # An unreadable folder (made by another user) mustn't stop the server.
            return
        for folder in folders:
            try:
                if folder.is_symlink() or not folder.is_dir():
                    continue
                touched = max(
                    [folder.stat().st_mtime]
                    + [entry.stat().st_mtime for entry in folder.iterdir() if entry.is_file()]
                )
                if touched < cutoff:
                    shutil.rmtree(folder, ignore_errors=True)
            except OSError:
                continue

    def _work(self):
        while True:
            task = self._tasks.get()
            if task is None:
                return
            identity, operation = task
            with self._lock:
                job = self._jobs.get(identity)
                if not job or job.cancelled.is_set() or self._closed:
                    continue
                job.busy = True
            try:
                self._check_cancel(job)
                if operation == "prepare":
                    self._prepare(job)
                else:
                    self._analyze(job)
            except AnalysisCancelled:
                with self._lock:
                    job.public.update(
                        status="cancelled", stage="Cancelled", progress=None, error=None
                    )
                self._cleanup(job)
            except Exception as exc:
                if not isinstance(exc, UploadError) and not job.cancelled.is_set():
                    # Keep diagnostic details on the local server, never in the
                    # browser response, before failed staging is removed.
                    LOGGER.exception("Analysis job %s failed during %s", identity, operation)
                with self._lock:
                    if job.cancelled.is_set():
                        job.public.update(
                            status="cancelled", stage="Cancelled", progress=None, error=None
                        )
                    else:
                        message = (
                            str(exc)
                            if isinstance(exc, UploadError)
                            else (
                                "This video couldn't be prepared. Check that this computer has free "
                                "disk space, then try the original recording from your phone or camera."
                                if operation == "prepare"
                                else "Analysis couldn't finish. Check that this computer has free disk "
                                "space, then try again."
                            )
                        )
                        job.public.update(
                            status="failed",
                            stage="Preparation failed"
                            if operation == "prepare"
                            else "Analysis failed",
                            progress=None,
                            error=message,
                        )
                self._cleanup(job)
            finally:
                with self._lock:
                    job.busy = False
                    if job.cancelled.is_set():
                        self._cleanup(job)

    def _prepare(self, job):
        import cv2

        _read_video(job.source)
        # A camera name says nothing of when the game was played: use the recording time the
        # video stores, now that the whole file is here, instead of the time of the upload.
        recorded = recorded_time(job.source)
        if recorded is not None:
            with self._lock:
                job.public["name"] = game_name(job.filename, datetime.now().astimezone(), recorded)
        self._check_cancel(job)
        prepared = prepare_video(job.source, job.directory / "prepared")
        self._check_cancel(job)
        metadata, first = _read_video(prepared)
        if not cv2.imwrite(
            str(job.directory / "preview.png"), first, [cv2.IMWRITE_PNG_COMPRESSION, 3]
        ):
            raise UploadError(
                "The court preview couldn't be saved. Check that this computer has free disk "
                "space, then try again."
            )
        job.result.mkdir(exist_ok=True)
        scale = min(1.0, 640 / max(first.shape[:2]))
        thumbnail = cv2.resize(
            first, (max(1, round(first.shape[1] * scale)), max(1, round(first.shape[0] * scale)))
        )
        # A thumbnail is optional; preparation and analysis still work if encoding it fails.
        with suppress(cv2.error):
            cv2.imwrite(
                str(job.result / "thumbnail.png"), thumbnail, [cv2.IMWRITE_PNG_COMPRESSION, 6]
            )
        shutil.copy2(prepared, job.result / "source.mp4")
        with self._lock:
            self._check_cancel(job)
            job.public.update(
                status="awaiting_calibration",
                stage="Select court corners",
                progress=None,
                video=metadata,
                total_frames=metadata["frame_count"],
                preview_url=f"/api/analysis/{job.public['id']}/preview",
            )
            self._persist(job)

    def _analyze(self, job):
        if not job.model.is_file():
            raise UploadError(
                "The trained model is no longer available. Restore it and upload the video again."
            )
        with self._lock:
            self._check_cancel(job)
            job.public.update(status="analyzing", stage="Loading detector", progress=0.0)
            self._persist(job)

        def progress(stage, count, total):
            self._check_cancel(job)
            with self._lock:
                self._check_cancel(job)
                # The app's analyses no longer render an annotated video (_pipeline_config), so
                # finishing up is part of analyzing, not "Creating your annotated replay".
                phase = "rendering" if stage.lower().startswith("render") else "analyzing"
                measured_progress = stage.lower().startswith(("detect", "render"))
                fraction = (
                    min(1.0, max(0.0, count / total)) if total and measured_progress else None
                )
                job.public.update(
                    status=phase,
                    stage=stage,
                    frames_done=count,
                    total_frames=total or job.public["total_frames"],
                    progress=fraction,
                )
                if time.monotonic() - job.last_saved >= 1:
                    self._persist(job)

        stats = self._run_pipeline(job, progress)
        self._check_cancel(job)
        for name in (
            "stats.json",
            "tracks.jsonl",
            "events.jsonl",
            "landing_heatmap.png",
        ):
            if not (job.result / name).is_file():
                raise RuntimeError("Incomplete output artifacts.")
        stats["input"] = str(job.destination / "source.mp4")
        stats["original_input"] = stats["input"]
        if isinstance(stats.get("source"), dict):
            stats["source"]["path"] = stats["input"]
        stats["session_name"] = job.public["name"][:120]
        if job.synthetic:
            stats["synthetic"] = True
            stats["quality"]["warnings"].append(
                "The detector processed synthetic illustrative footage, not a recorded match. These are actual detector results on that animation."
            )
        validate_stats(stats)
        report = build_report(stats)
        (job.result / "stats.json").write_text(json.dumps(stats, indent=2, allow_nan=False) + "\n")
        (job.result / "coaching-report.json").write_text(
            json.dumps(report, indent=2, allow_nan=False) + "\n"
        )
        with self._lock:
            self._check_cancel(job)
            job.result.rename(job.destination)
            job.published = True
            relative = str(job.destination.relative_to(self.root))
            listed_id = library_id(self.root, job.destination)
            if self._prepare_playback is not None:
                # The game is in the library now, so it can't be cancelled; the panel hides Cancel.
                job.public.update(
                    stage="Preparing video for playback", progress=None, cancellable=False
                )
                self._persist(job)
        if self._prepare_playback is not None:
            # The run is published; a failure here only means its video is prepared on first play.
            try:
                self._prepare_playback(job.destination)
            except Exception:
                LOGGER.warning("Could not prepare browser playback for %s", relative, exc_info=True)
        with self._lock:
            job.public.update(
                status="completed",
                stage="Ready to review",
                progress=1.0,
                frames_done=job.public["total_frames"],
                session_id=listed_id,
            )
            job.public.pop("preview_url", None)
            job.public.pop("cancellable", None)
        self._cleanup(job)

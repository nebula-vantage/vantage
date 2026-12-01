"""Stand-in pipelines for the analysis worker process, which imports them by name
("worker_fixtures:quick"): a spawned process can't receive a test's mocks or closures."""

import json
import os
import time
from pathlib import Path

import cv2
import numpy as np


def quick(source, output, *, config, progress_callback):
    """A finished analysis of `source`, with the process that ran it on record."""
    capture = cv2.VideoCapture(str(source))
    try:
        width = round(capture.get(cv2.CAP_PROP_FRAME_WIDTH))
        height = round(capture.get(cv2.CAP_PROP_FRAME_HEIGHT))
        fps = capture.get(cv2.CAP_PROP_FPS)
        frames = round(capture.get(cv2.CAP_PROP_FRAME_COUNT))
    finally:
        capture.release()
    for done in range(1, frames + 1):
        progress_callback("Detecting", done, frames)
    progress_callback("Analyzing", frames, frames)
    progress_callback("Finalizing", frames, frames)
    stats = {
        "schema_version": 2,
        "video": {
            "width": width,
            "height": height,
            "fps": fps,
            "frame_count": frames,
            "duration_s": frames / fps,
        },
        "quality": {
            "status": "insufficient_evidence",
            "ball_detection_coverage": 0,
            "observed_frames": 0,
            "warnings": [],
        },
        "rallies": [],
        "crossing_events": [],
        "in_out_calls": [],
        "rally_count": 0,
        "shot_count": 0,
        "longest_rally": 0,
        "bounce_candidate_count": 0,
        "avg_ball_speed_kmh": None,
        "source": {"path": str(source), "size_bytes": Path(source).stat().st_size},
        "worker_pid": os.getpid(),
        "half_precision": config["detection"]["half_precision"],
    }
    output = Path(output)
    (output / "stats.json").write_text(json.dumps(stats))
    (output / "tracks.jsonl").write_text(
        "".join(
            json.dumps({"index": i, "time_s": i / fps, "players": [], "ball": None}) + "\n"
            for i in range(frames)
        )
    )
    (output / "events.jsonl").write_text("")
    cv2.imwrite(str(output / "landing_heatmap.png"), np.zeros((30, 30, 3), np.uint8))
    return stats


def endless(source, output, *, config, progress_callback):
    """Detects forever, reporting progress, until it's stopped. Leaves its PID beside the output."""
    (Path(output) / "worker.pid").write_text(str(os.getpid()))
    count = 0
    while True:
        count += 1
        progress_callback("Detecting", count, 10**6)
        time.sleep(0.02)


def silent(source, output, *, config, progress_callback):
    """Busy without any progress report (as loading the model is), until it's terminated."""
    (Path(output) / "worker.pid").write_text(str(os.getpid()))
    while True:
        time.sleep(0.05)


def crash(source, output, *, config, progress_callback):
    """The worker process dies mid-analysis, as when the system runs out of memory."""
    progress_callback("Detecting", 1, 12)
    os._exit(3)


def refuse(source, output, *, config, progress_callback):
    from vantage.coaching_jobs import UploadError

    raise UploadError("This clip's court can't be measured.")


def fail(source, output, *, config, progress_callback):
    raise RuntimeError("secret/path/to/model")

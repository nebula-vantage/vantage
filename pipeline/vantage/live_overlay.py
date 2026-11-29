"""What the web app draws over a game's video, frame by frame.

The web app plays a game's own recording, with its sound, and draws the detection overlay on a
canvas over it (web/overlay.js). Analysis used to burn the overlay into annotated.mp4 instead: a
re-encode of every frame, four times the recording's size and without its sound. This module
turns a run's saved analysis into the canvas's drawing data: the player and ball boxes, the ball's
fading trail and the bounce calls that visualize.Overlay burns in, at the same video pixels, sizes
and colours, so both look the same. The statistics panel and tracker IDs stay out, as they did of
the web app's annotated videos: the game page shows the statistics.

The analysis saves the overlay beside the run as overlay.json.gz (save_overlay), keyed by what
it was drawn from (overlay_key), so the app serves a file. Everything in it comes from files every
completed run has (tracks.jsonl and stats.json), so a game analyzed before this is built from them
once (build_overlay) and saved the same way.
"""

from __future__ import annotations

import gzip
import hashlib
import json
import math
import os
import tempfile
from copy import deepcopy
from pathlib import Path

import numpy as np

from vantage.ball_physics import build_trajectory
from vantage.config import CONFIG
from vantage.records import Detection, FrameRecord

OVERLAY_VERSION = 1
# Saved beside the run's analysis: the overlay, gzipped as it's served, and what it was drawn from.
OVERLAY_FILE = "overlay.json.gz"
OVERLAY_KEY_FILE = "overlay.key.json"
# tracks.jsonl of the longest game the app analyzes (72,000 frames) is about 45 MB.
MAX_TRACK_BYTES = 512 * 1024**2
MAX_FRAMES = 200_000
# The drawing settings an overlay depends on (CONFIG["visual"]), and the detector's motion limits
# the ball's trajectory joins observations with (CONFIG["detection"]).
STYLE_KEYS = (
    "player_color",
    "ball_color",
    "estimated_color",
    "in_color",
    "out_color",
    "reference_height",
    "min_scale",
    "font_scale",
    "line_width",
    "point_radius",
    "bounce_radius",
    "margin",
    "trail_length",
    "trail_min_alpha",
)
MOTION_KEYS = ("motion_slack_diagonals", "max_motion_diagonals_s")


class OverlayUnavailable(ValueError):
    """The run lacks what the overlay needs; its video plays without one."""


def _rgb(bgr) -> list[int]:
    b, g, r = bgr
    return [int(r), int(g), int(b)]


def overlay_data(records, samples, bounces, width: int, height: int, fps: float, config=CONFIG):
    """The overlay for one analyzed video, from the pipeline's records, trajectory samples and
    bounce calls (stats.json's in_out_calls). Coordinates are video pixels, clamped into the frame
    and rounded the way visualize.Overlay draws them."""
    visual = config["visual"]
    scale = max(visual["min_scale"], height / visual["reference_height"])
    stroke = max(1, round(visual["line_width"] * scale))
    font = visual["font_scale"] * scale

    def point(x, y):
        return [round(min(max(x, 0), width - 1)), round(min(max(y, 0), height - 1))]

    def box(detection):
        x1, y1, x2, y2 = detection.box
        return [*point(x1, y1), *point(x2, y2)]

    players, balls, trail = [], [], []
    for record, sample in zip(records, samples, strict=True):
        players.append([value for player in record.players for value in box(player)])
        balls.append(box(record.ball) if record.ball is not None else None)
        trail.append(
            None
            if sample is None
            else [*point(*sample.pixel), int(sample.source == "observed"), sample.segment_id]
        )
    calls = []
    for bounce in sorted(bounces, key=lambda b: b["time_s"]):
        x, y = bounce["pixel"]
        label = (
            bounce["call"]
            + " (est.)"
            + (" ?" if "near_boundary" in (bounce.get("quality_flags") or []) else "")
        )
        calls.append(
            {
                "time_s": bounce["time_s"],
                "call": bounce["call"],
                "center": point(x, y),
                "label": label,
                "label_at": point(x, y - visual["margin"] * scale),
                # Hershey's width, so the browser's font can be sized to take the same room.
                "label_width": _text_width(label, font, stroke),
            }
        )
    return {
        "version": OVERLAY_VERSION,
        "width": width,
        "height": height,
        "fps": fps,
        "frame_count": len(records),
        "style": {
            "colors": {
                "player": _rgb(visual["player_color"]),
                "ball": _rgb(visual["ball_color"]),
                "estimated": _rgb(visual["estimated_color"]),
                "in": _rgb(visual["in_color"]),
                "out": _rgb(visual["out_color"]),
            },
            "stroke": stroke,
            "point_radius": max(1, round(visual["point_radius"] * scale)),
            "bounce_radius": max(1, round(visual["bounce_radius"] * scale)),
            "trail_length": visual["trail_length"],
            "trail_min_alpha": visual["trail_min_alpha"],
            "marker_duration_s": config["bounce"]["marker_duration_s"],
        },
        "players": players,
        "balls": balls,
        "trail": trail,
        "bounces": calls,
    }


def _text_width(text, font_scale, thickness):
    import cv2

    return cv2.getTextSize(text, cv2.FONT_HERSHEY_SIMPLEX, font_scale, thickness)[0][0]


def _detection(data):
    if data is None:
        return None
    return Detection(tuple(data["box"]), data["confidence"], data["track_id"], data["class_id"])


def _records(path: Path, frame_count: int, fps: float):
    try:
        if path.stat().st_size > MAX_TRACK_BYTES:
            raise OverlayUnavailable(
                "This game's tracking data is too large to draw over its video."
            )
        records = []
        with path.open() as stream:
            for index, line in enumerate(stream):
                if index >= min(frame_count, MAX_FRAMES):
                    raise OverlayUnavailable("This game's tracking data doesn't match its video.")
                row = json.loads(line)
                if row["index"] != index:
                    raise OverlayUnavailable("This game's tracking data is out of order.")
                records.append(
                    FrameRecord(
                        index,
                        float(row["time_s"]),
                        [_detection(d) for d in row["players"]],
                        _detection(row["ball"]),
                    )
                )
    except (OSError, ValueError, KeyError, TypeError, IndexError) as exc:
        if isinstance(exc, OverlayUnavailable):
            raise
        raise OverlayUnavailable("This game's tracking data couldn't be read.") from exc
    if len(records) != frame_count:
        raise OverlayUnavailable("This game's tracking data doesn't match its video.")
    return records


def overlay_config(stats):
    """CONFIG with the settings the run was analyzed with, as far as stats.json records them:
    the trajectory's smoothing and gaps, and the detector's motion limits it joins ball
    observations with. visual stays the current one, as the app draws today's style."""
    config = deepcopy(CONFIG)
    saved = stats.get("analysis_config")
    if isinstance(saved, dict):
        for section in ("court", "trajectory", "bounce"):
            if isinstance(saved.get(section), dict):
                config[section].update(saved[section])
    detection = (stats.get("tracking") or {}).get("detection")
    if isinstance(detection, dict):
        for key in MOTION_KEYS:
            if key in detection:
                config["detection"][key] = detection[key]
    return config


def overlay_key(run_dir: Path, stats: dict) -> dict:
    """What a run's overlay is drawn from, to tell whether a saved one is current: tracks.jsonl
    (its size and modification time), the parts of stats.json the drawing uses (the video's size
    and frame rate, the bounce calls, the trajectory settings and motion limits) and the drawing
    style. The app rewrites other fields of stats.json after analysis (the input's path, the
    game's name), which leaves the overlay current."""
    tracks = (Path(run_dir) / "tracks.jsonl").stat()
    config = overlay_config(stats)
    video = stats["video"]
    inputs = {
        "video": [video["width"], video["height"], video["fps"], video["frame_count"]],
        "calls": [
            [call["time_s"], call["pixel"], call["call"], sorted(call.get("quality_flags") or [])]
            for call in stats.get("in_out_calls") or []
        ],
        "trajectory": config["trajectory"],
        "projection_epsilon": config["court"]["projection_epsilon"],
        "marker_duration_s": config["bounce"]["marker_duration_s"],
        "motion": {key: config["detection"][key] for key in MOTION_KEYS},
        "style": {key: config["visual"][key] for key in STYLE_KEYS},
    }
    encoded = json.dumps(inputs, sort_keys=True, separators=(",", ":"), allow_nan=False)
    return {
        "version": OVERLAY_VERSION,
        "tracks": [tracks.st_size, tracks.st_mtime_ns],
        "inputs": hashlib.sha256(encoded.encode()).hexdigest(),
    }


def pack_overlay(data: dict) -> bytes:
    """The overlay as the browser gets it: compact JSON, gzipped (a fixed timestamp, so the same
    overlay is the same bytes)."""
    raw = json.dumps(data, separators=(",", ":"), allow_nan=False).encode()
    return gzip.compress(raw, compresslevel=6, mtime=0)


def _replace(path: Path, data: bytes):
    """Write a file in one step: a fresh file beside it, swapped in, so a reader never sees half
    of it and a planted link at its name is replaced rather than written through."""
    handle, staged = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(handle, "wb") as stream:
            stream.write(data)
        os.replace(staged, path)
    except BaseException:
        Path(staged).unlink(missing_ok=True)
        raise


def save_overlay(run_dir: Path, packed: bytes, key: dict):
    """Keep a packed overlay beside the run's analysis, with its key: the key goes last, so a key
    on disk always describes the overlay file beside it, or a newer one."""
    run_dir = Path(run_dir)
    _replace(run_dir / OVERLAY_FILE, packed)
    _replace(run_dir / OVERLAY_KEY_FILE, json.dumps(key, sort_keys=True).encode())


def saved_overlay(run_dir: Path, key: dict) -> bytes | None:
    """The packed overlay saved beside the run, if it was drawn from what `key` describes."""
    run_dir = Path(run_dir)
    paths = (run_dir / OVERLAY_KEY_FILE, run_dir / OVERLAY_FILE)
    try:
        if any(path.is_symlink() or not path.is_file() for path in paths):
            return None
        if json.loads(paths[0].read_bytes()) != key:
            return None
        return paths[1].read_bytes()
    except (OSError, ValueError):
        return None


def build_overlay(run_dir: Path, stats: dict | None = None) -> dict:
    """The overlay for a completed run directory, rebuilt from its tracks.jsonl and stats.json
    (`stats`, if already read). The ball trail is the pipeline's own trajectory (interpolated,
    smoothed, coasted), rebuilt with the settings the run was analyzed with, so it matches what
    annotated.mp4 showed."""
    run_dir = Path(run_dir)
    try:
        if stats is None:
            stats = json.loads((run_dir / "stats.json").read_text())
        video = stats["video"]
        width, height = int(video["width"]), int(video["height"])
        fps, frame_count = float(video["fps"]), int(video["frame_count"])
        bounces = [
            {
                "time_s": float(call["time_s"]),
                "pixel": [float(call["pixel"][0]), float(call["pixel"][1])],
                "call": str(call["call"]),
                "quality_flags": list(call.get("quality_flags") or []),
            }
            for call in stats.get("in_out_calls") or []
        ]
    except (OSError, ValueError, KeyError, TypeError, IndexError) as exc:
        raise OverlayUnavailable("This game's analysis couldn't be read.") from exc
    if not (width > 0 and height > 0 and math.isfinite(fps) and fps > 0 and frame_count >= 0):
        raise OverlayUnavailable("This game's analysis couldn't be read.")
    records = _records(run_dir / "tracks.jsonl", frame_count, fps)
    config = overlay_config(stats)
    # The trail needs image positions only; the homography just fills in court positions the
    # overlay never draws, so an identity stands in and the calibration file isn't needed.
    samples = build_trajectory(records, np.eye(3), width, height, config)
    return overlay_data(records, samples, bounces, width, height, fps, config)

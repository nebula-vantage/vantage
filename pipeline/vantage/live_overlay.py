"""What the web app draws over a game's video, frame by frame.

The web app plays a game's own recording, with its sound, and draws the detection overlay on a
canvas over it (web/overlay.js). Analysis used to burn the overlay into annotated.mp4 instead: a
re-encode of every frame, four times the recording's size and without its sound. This module
turns a run's saved analysis into the canvas's drawing data: the player and ball boxes, the ball's
fading trail and the bounce calls that visualize.Overlay burns in, at the same video pixels, sizes
and colours, so both look the same. The statistics panel and tracker IDs stay out, as they did of
the web app's annotated videos: the game page shows the statistics.

Everything comes from files every completed run already has (tracks.jsonl and stats.json), so
games analyzed before annotated.mp4 was dropped get the live overlay too.
"""

from __future__ import annotations

import json
import math
from copy import deepcopy
from pathlib import Path

import numpy as np

from vantage.ball_physics import build_trajectory
from vantage.config import CONFIG
from vantage.records import Detection, FrameRecord

OVERLAY_VERSION = 1
# tracks.jsonl of the longest game the app analyzes (72,000 frames) is about 45 MB.
MAX_TRACK_BYTES = 512 * 1024**2
MAX_FRAMES = 200_000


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


def _analysis_config(stats):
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
        for key in ("motion_slack_diagonals", "max_motion_diagonals_s"):
            if key in detection:
                config["detection"][key] = detection[key]
    return config


def build_overlay(run_dir: Path) -> dict:
    """The overlay for a completed run directory, rebuilt from its tracks.jsonl and stats.json.
    The ball trail is the pipeline's own trajectory (interpolated, smoothed, coasted), rebuilt
    with the settings the run was analyzed with, so it matches what annotated.mp4 showed."""
    run_dir = Path(run_dir)
    try:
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
    config = _analysis_config(stats)
    # The trail needs image positions only; the homography just fills in court positions the
    # overlay never draws, so an identity stands in and the calibration file isn't needed.
    samples = build_trajectory(records, np.eye(3), width, height, config)
    return overlay_data(records, samples, bounces, width, height, fps, config)

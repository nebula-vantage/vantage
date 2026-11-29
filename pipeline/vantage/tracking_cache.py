"""Validated reuse of completed tracking runs while iterating on statistics."""

import hashlib
import json
import math
from copy import deepcopy
from pathlib import Path

from vantage.records import Detection, FrameRecord


def source_signature(path):
    info = path.stat()
    return {"path": str(path.resolve()), "size_bytes": info.st_size, "mtime_ns": info.st_mtime_ns}


def tracking_settings(config):
    settings = deepcopy(
        {key: config[key] for key in ("model", "detection", "tracker", "ball_tracker")}
    )
    # A path alone cannot identify weights: training/export can replace the file
    # without changing its name, size, or timestamp. Custom detector adapters may
    # not use a local weights file, in which case configuration remains their key.
    model = Path(config["model"]["path"])
    settings["model_sha256"] = file_digest(model) if model.is_file() else None
    return settings


def file_digest(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _detection(data):
    if data is None:
        return None
    return Detection(tuple(data["box"]), data["confidence"], data["track_id"], data["class_id"])


def read_tracks(path, fps):
    """A run's tracks.jsonl as FrameRecords, in order. Raises ValueError (KeyError or TypeError
    for a malformed row) unless each row is the next frame, timed index / fps."""
    records = []
    with Path(path).open() as stream:
        for index, line in enumerate(stream):
            row = json.loads(line)
            if row["index"] != index or not math.isclose(row["time_s"], index / fps, abs_tol=1e-9):
                raise ValueError(
                    "Cached observations have inconsistent timestamps or frame indices."
                )
            records.append(
                FrameRecord(
                    index,
                    row["time_s"],
                    [_detection(d) for d in row["players"]],
                    _detection(row["ball"]),
                    [_detection(d) for d in row.get("paddles") or []],
                )
            )
    return records


def load_cached_tracks(output_dir, source, config, fps, width, height, *, tracking=None):
    try:
        metadata = json.loads((output_dir / "stats.json").read_text())
        path = output_dir / "tracks.jsonl"
        video = metadata["video"]
        if (
            metadata.get("source") != source
            or metadata.get("tracking")
            != (tracking_settings(config) if tracking is None else tracking)
            or metadata.get("tracks_sha256") != file_digest(path)
            or (video["width"], video["height"]) != (width, height)
            or not math.isclose(video["fps"], fps, rel_tol=1e-9)
        ):
            raise ValueError("Video, tracking settings, or cached observations have changed.")

        records = read_tracks(path, fps)
        if not records or len(records) != video["frame_count"]:
            raise ValueError("Cached observation count does not match the completed run.")
        return records
    except (OSError, ValueError, KeyError, TypeError) as exc:
        raise ValueError(
            f"Cannot reanalyze this tracking cache: {exc} Run again without --reanalyze."
        ) from exc

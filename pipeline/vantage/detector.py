"""One YOLO inference pass, player ByteTrack, and independent ball motion tracking."""

from __future__ import annotations

import contextlib
import math
import sys
from pathlib import Path
from types import SimpleNamespace
from typing import TYPE_CHECKING, cast

from vantage.ball_tracker import BallTracker
from vantage.records import Detection, FrameRecord

if TYPE_CHECKING:
    import numpy as np
    from ultralytics.engine.results import Results


def precision_arguments(config: dict) -> dict:
    """Ultralytics predict() arguments for the configured precision: half precision on a GPU,
    nothing (full precision) on a CPU. Ultralytics 8.4 asks for half precision as `quantize=16`;
    its old `half` argument still works but logs a deprecation warning on every call (a warning
    per batch, 13,500 an hour of video), even as `half=False`. Older releases only know `half`."""
    detection = config["detection"]
    if not detection["half_precision"] or str(detection["device"]).lower() == "cpu":
        return {}
    from ultralytics.cfg import DEFAULT_CFG_DICT

    return {"quantize": 16} if "quantize" in DEFAULT_CFG_DICT else {"half": True}


class Detector:
    def __init__(self, config: dict, width: int, height: int, fps: float, work_dir: Path):
        self.config = config
        self.ball_tracker = BallTracker(config, width, height)
        self.raw_balls: list[Detection] = []
        tracker = dict(config["tracker"])
        # BYTETracker's buffer is measured in frames. Older releases default
        # to a nominal 30 FPS (unit scaling); newer releases use frames directly.
        tracker["track_buffer"] = max(1, round(tracker.pop("track_buffer_s") * fps))
        try:
            with contextlib.redirect_stdout(sys.stderr):
                from ultralytics import YOLO
                from ultralytics.trackers.byte_tracker import BYTETracker
                from ultralytics.utils import LOGGER

                for handler in LOGGER.handlers:
                    if hasattr(handler, "setStream"):
                        handler.setStream(sys.stderr)
                self.model = YOLO(config["model"]["path"])
                self.player_tracker = BYTETracker(SimpleNamespace(**tracker))
        except Exception as exc:
            raise RuntimeError(
                f"Could not load model {config['model']['path']!r} or player tracker. Run uv sync; "
                "the first run needs internet to download weights. "
                "For offline use, pre-download weights and set CONFIG['model']['path']. "
                f"Details: {exc}"
            ) from exc
        expected = set(config["model"]["classes"].values())
        if not expected.issubset(set(self.model.names)):
            raise RuntimeError("Model class IDs do not match CONFIG['model']['classes'].")
        self.precision = precision_arguments(config)

    def process(self, frame: np.ndarray, index: int, time_s: float) -> FrameRecord:
        return self.process_batch([frame], [index], [time_s])[0]

    def process_batch(
        self, frames: list[np.ndarray], indices: list[int], times: list[float]
    ) -> list[FrameRecord]:
        """Detect consecutive frames in one model call (faster on a GPU), then track them one by
        one in order, exactly as if each had been processed alone."""
        results = self._detect(list(frames))
        return [
            self._track(result, frame, index, time_s)
            for result, frame, index, time_s in zip(results, frames, indices, times, strict=True)
        ]

    def _detect(self, frames: list) -> list[Results]:
        results = self._predict(frames)
        # An Apple GPU can return nothing at all for a large half-precision batch (8 frames at
        # 1536 px gave no boxes in 4 of 5 runs), which would leave a game without players or
        # ball. A batch without a single box is detected again a frame at a time, which doesn't
        # fail that way; a stretch that's really empty, such as the court before play, costs a
        # second pass.
        if len(frames) > 1 and not any(r.boxes is not None and len(r.boxes) for r in results):
            results = [self._predict([frame])[0] for frame in frames]
        return results

    def _predict(self, frames: list) -> list[Results]:
        cfg = self.config["detection"]
        classes = self.config["model"]["classes"]
        with contextlib.redirect_stdout(sys.stderr):
            # Without stream=True, predict() returns one Results per frame, in a list.
            return cast(
                "list[Results]",
                self.model.predict(
                    frames,
                    classes=list(classes.values()),
                    conf=cfg["confidence"],
                    iou=cfg["iou"],
                    imgsz=cfg["image_size"],
                    device=cfg["device"],
                    max_det=cfg["max_detections"],
                    verbose=False,
                    save=False,
                    **self.precision,
                ),
            )

    def _track(self, result: Results, frame: np.ndarray, index: int, time_s: float) -> FrameRecord:
        cfg = self.config["detection"]
        classes = self.config["model"]["classes"]
        record = FrameRecord(index, time_s)
        self.raw_balls = []
        boxes = result.boxes
        if boxes is not None:
            boxes = boxes.cpu()
            player_indices = []
            for i, (box, score, class_id) in enumerate(
                zip(boxes.xyxy.tolist(), boxes.conf.tolist(), boxes.cls.tolist(), strict=True)
            ):
                if (
                    not all(math.isfinite(v) for v in [*box, score, class_id])
                    or box[2] <= box[0]
                    or box[3] <= box[1]
                ):
                    continue
                detection = Detection(tuple(box), float(score), None, int(class_id))
                if class_id == classes["player"]:
                    player_indices.append(i)
                elif class_id == classes["ball"]:
                    self.raw_balls.append(detection)
                elif class_id == classes["paddle"] and score >= cfg["paddle_confidence"]:
                    # Paddles are raw observations for contact suppression, not identities.
                    record.paddles.append(detection)
            # Update even on empty player frames so missing-track lifetimes advance.
            tracked = self.player_tracker.update(boxes[player_indices].numpy(), frame)
            for row in tracked:
                x1, y1, x2, y2, track_id, score, class_id, _ = row
                if score >= cfg["player_confidence"]:
                    record.players.append(
                        Detection(
                            (float(x1), float(y1), float(x2), float(y2)),
                            float(score),
                            int(track_id),
                            int(class_id),
                        )
                    )
        else:
            # Standard detection Results use empty Boxes rather than None, but
            # still age the player tracker if an adapter returns no boxes.
            import numpy as np
            from ultralytics.engine.results import Boxes

            self.player_tracker.update(Boxes(np.empty((0, 6)), frame.shape[:2]), frame)
        record.ball = self.ball_tracker.select(self.raw_balls, time_s)
        return record

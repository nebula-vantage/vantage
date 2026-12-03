import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import numpy as np
from helpers import settings
from ultralytics.engine.results import Results
from vantage.detector import Detector

NAMES = {0: "person", 32: "sports ball", 38: "tennis racket"}


def detections(frame: np.ndarray, boxes: np.ndarray) -> Results:
    """Ultralytics Results from numpy rows of (x1, y1, x2, y2, confidence, class)."""
    # Results hands `boxes` to Boxes, which takes numpy arrays as well as tensors, but annotates
    # the parameter as a tensor only.
    return Results(frame, path="test", names=NAMES, boxes=boxes)  # type: ignore[arg-type]


class DetectorTests(unittest.TestCase):
    def test_one_inference_routes_raw_balls_and_paddles_around_player_tracker(self):
        cfg = settings()
        frame = np.zeros((360, 640, 3), dtype=np.uint8)

        def result(x):
            boxes = np.array(
                [
                    [20, 40, 80, 200, 0.9, 0],
                    [x - 2, 98, x + 2, 102, 0.11, 32],
                    [90, 95, 95, 105, 0.8, 38],
                ],
                dtype=np.float32,
            )
            return detections(frame, boxes)

        empty = detections(frame, np.empty((0, 6), dtype=np.float32))
        with tempfile.TemporaryDirectory() as tmp, patch("ultralytics.YOLO") as factory:
            model = factory.return_value
            model.names = NAMES
            model.predict.side_effect = [[result(100)], [result(125)], [empty], [result(175)]]
            detector = Detector(cfg, 640, 360, 30, Path(tmp))
            with patch.object(
                detector.player_tracker, "update", wraps=detector.player_tracker.update
            ) as update:
                records = [detector.process(frame, i, i / 30) for i in range(4)]
                self.assertEqual(update.call_count, 4)
                for call in update.call_args_list:
                    self.assertTrue(all(c == 0 for c in call.args[0].cls))
            self.assertEqual(model.predict.call_count, 4)
            model.track.assert_not_called()
            self.assertIsNone(records[0].ball)  # Two observations confirm acquisition.
            retained, rejoined = records[1].ball, records[3].ball
            assert retained is not None  # A weak, non-overlapping ball is retained.
            self.assertIsNone(records[2].ball)  # No fabricated measurement over a gap.
            assert rejoined is not None
            self.assertEqual(retained.track_id, rejoined.track_id)
            self.assertEqual(records[0].players[0].track_id, records[1].players[0].track_id)
            self.assertEqual(len(records[1].paddles), 1)
            self.assertIsNone(records[1].paddles[0].track_id)
            self.assertEqual(detector.player_tracker.frame_id, 4)

    def predict_arguments(self, **detection):
        """The keyword arguments a Detector with these detection settings passes to predict()."""
        frame = np.zeros((360, 640, 3), dtype=np.uint8)
        empty = detections(frame, np.empty((0, 6), dtype=np.float32))
        cfg = settings()
        cfg["detection"].update(detection)
        with tempfile.TemporaryDirectory() as tmp, patch("ultralytics.YOLO") as factory:
            model = factory.return_value
            model.names = NAMES
            model.predict.return_value = [empty]
            Detector(cfg, 640, 360, 30, Path(tmp)).process(frame, 0, 0.0)
            return model.predict.call_args.kwargs

    def test_half_precision_only_on_a_gpu(self):
        # Ultralytics 8.4 asks for half precision as quantize=16; CPU runs at full precision.
        for device, quantize in (("cpu", None), ("mps", 16), ("0", 16)):
            with self.subTest(device=device):
                arguments = self.predict_arguments(device=device)
                self.assertEqual(arguments.get("quantize"), quantize)
                self.assertNotIn("half", arguments)
        arguments = self.predict_arguments(device="mps", half_precision=False)
        self.assertNotIn("quantize", arguments)
        self.assertNotIn("half", arguments)

    def test_predict_arguments_log_no_deprecation_warnings(self):
        # `half`, even half=False, made Ultralytics warn on every model call: 225 times for a
        # 30-second clip on an Apple GPU. Its own argument handling must now stay quiet.
        from ultralytics.cfg import _handle_deprecation
        from ultralytics.utils import LOGGER

        for device in ("cpu", "mps", "0"):
            arguments = self.predict_arguments(device=device)
            with self.subTest(device=device), self.assertNoLogs(LOGGER, level="WARNING"):
                handled = _handle_deprecation(dict(arguments))
            self.assertEqual(handled.get("quantize"), None if device == "cpu" else 16)

    def test_older_ultralytics_without_quantize_still_gets_half_precision(self):
        from ultralytics.cfg import DEFAULT_CFG_DICT

        older = {key: value for key, value in DEFAULT_CFG_DICT.items() if key != "quantize"}
        with patch.dict("ultralytics.cfg.DEFAULT_CFG_DICT", older, clear=True):
            arguments = self.predict_arguments(device="mps")
        self.assertIs(arguments.get("half"), True)
        self.assertNotIn("quantize", arguments)


if __name__ == "__main__":
    unittest.main()

import unittest

import numpy as np
from helpers import settings
from vantage.records import Detection, FrameRecord, Rally
from vantage.visualize import Overlay


class OverlayTests(unittest.TestCase):
    def test_total_shots_persist_but_current_rally_ends(self):
        rallies = [Rally(1, 0, 2, [0.5, 1.5]), Rally(2, 4, 6, [4.5])]
        overlay = Overlay(640, 360, [], rallies, settings(), 0.21)
        for time_s, expected_total, expected_current in (
            (0, 0, "no supported rally"),
            (1, 1, "1 | Shots: 1"),
            (3, 2, "no supported rally"),
            (5, 3, "2 | Shots: 1"),
            (7, 3, "no supported rally"),
        ):
            frame = FrameRecord(round(time_s * 30), time_s)
            overlay.draw(np.zeros((360, 640, 3), dtype=np.uint8), frame, None, None)
            lines = overlay.stats_lines(frame, None, None)
            self.assertIn(f"Shots (est.): {expected_total}", lines[0])
            self.assertIn(expected_current, lines[1])
            self.assertIn("21%", lines[-1])
            self.assertIn("limited evidence", lines[-1])

    def test_panel_and_track_labels_can_be_left_out(self):
        def draw(**visual):
            config = settings()
            config["visual"].update(visual)
            frame = FrameRecord(0, 0.0, players=[Detection((300, 200, 360, 340), 0.9, 304, 0)])
            image = np.zeros((360, 640, 3), dtype=np.uint8)
            return Overlay(640, 360, [], [], config, 0.21).draw(image, frame, None, None)

        full = draw()
        self.assertTrue(full[:40, :200].any(), "statistics panel, top left")
        self.assertTrue(full[150:195, 300:420].any(), "Player 304 label above the box")
        plain = draw(stats_panel=False, track_labels=False)
        self.assertFalse(plain[:40, :200].any())
        self.assertFalse(plain[150:195, 300:420].any())
        self.assertTrue(plain[200:341, 300:361].any(), "the box itself is still drawn")

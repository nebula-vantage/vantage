import unittest

import numpy as np
from helpers import record, settings
from vantage.ball_physics import build_trajectory, detect_bounces, in_out
from vantage.records import Detection, FrameRecord


class PhysicsTests(unittest.TestCase):
    def setUp(self):
        self.cfg = settings()
        self.h = np.array([[0.01, 0, 0], [0, 0.02, 0], [0, 0, 1]])

    def test_short_gap_interpolates_long_gap_does_not(self):
        records = [FrameRecord(i, i / 30) for i in range(30)]
        for i in (0, 1, 4, 25):
            records[i] = record(i, x=100 + i)
        samples = build_trajectory(records, self.h, 640, 360, self.cfg)
        interpolated, coasted = samples[2], samples[5]
        before_gap, after_gap = samples[4], samples[25]
        assert interpolated is not None and coasted is not None
        assert before_gap is not None and after_gap is not None
        self.assertEqual(interpolated.source, "interpolated")
        self.assertAlmostEqual(interpolated.pixel[0], 102)
        self.assertEqual(coasted.source, "coasted")
        self.assertIsNone(samples[15])
        self.assertNotEqual(before_gap.segment_id, after_gap.segment_id)

    def test_track_switch_and_jump_split(self):
        records = [record(0), record(1, track_id=2), record(2, x=600, track_id=2)]
        trajectory = build_trajectory(records, self.h, 640, 360, self.cfg)
        samples = [s for s in trajectory if s is not None]
        self.assertEqual(len(samples), 3)
        self.assertEqual(len({s.segment_id for s in samples}), 3)

    def test_boundary_calls(self):
        for p in ((0, 0), (6.1, 13.41), (3, 4)):
            self.assertEqual(in_out(p, self.cfg)[0], "IN")
        self.assertEqual(in_out((-0.01, 4), self.cfg), ("OUT", ["near_boundary"]))
        self.assertEqual(in_out((-1, 4), self.cfg), ("OUT", []))

    def test_single_supported_kink_and_paddle_suppression(self):
        records = [record(i, y=200 - abs(i - 15) * 3) for i in range(31)]
        samples = build_trajectory(records, self.h, 640, 360, self.cfg)
        events = detect_bounces(records, samples, self.h, 640, 360, self.cfg)
        self.assertEqual(len(events), 1)
        self.assertEqual(events[0].frame_index, 15)
        self.assertEqual(events[0].call, "IN")
        for r in records:
            r.paddles = [Detection((90, 140, 110, 220), 0.8, 3, 38)]
        self.assertEqual(detect_bounces(records, samples, self.h, 640, 360, self.cfg), [])

    def test_straight_line_is_not_bounce_and_gap_cannot_create_one(self):
        records = [record(i, y=100 + i) for i in range(31)]
        samples = build_trajectory(records, self.h, 640, 360, self.cfg)
        self.assertEqual(detect_bounces(records, samples, self.h, 640, 360, self.cfg), [])
        records = [record(i, y=200 - abs(i - 15) * 3) for i in range(31)]
        for i in range(10, 21):
            records[i].ball = None
        samples = build_trajectory(records, self.h, 640, 360, self.cfg)
        self.assertEqual(detect_bounces(records, samples, self.h, 640, 360, self.cfg), [])

    def test_bounce_far_outside_court_is_rejected(self):
        records = [record(i, y=200 - abs(i - 15) * 3) for i in range(31)]
        far_projection = np.array([[0.01, 0, 0], [0, 0.2, 0], [0, 0, 1]])
        samples = build_trajectory(records, far_projection, 640, 360, self.cfg)
        self.assertEqual(detect_bounces(records, samples, far_projection, 640, 360, self.cfg), [])

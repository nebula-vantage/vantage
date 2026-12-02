import unittest

import numpy as np
from helpers import settings
from vantage.ball_physics import build_trajectory
from vantage.ball_tracker import BallTracker
from vantage.records import Detection, FrameRecord


def ball(x, y=100, confidence=0.2):
    return Detection((x - 2, y - 2, x + 2, y + 2), confidence, None, 32)


class BallTrackerTests(unittest.TestCase):
    def setUp(self):
        self.cfg = settings()
        self.tracker = BallTracker(self.cfg, 640, 360)

    def selected(self, candidates: list[Detection], time_s: float) -> Detection:
        """The tracker's selection at a step where the test expects one."""
        selection = self.tracker.select(candidates, time_s)
        assert selection is not None, f"no ball selected at {time_s:.3f} s"
        return selection

    def test_low_confidence_fast_ball_needs_no_box_overlap(self):
        self.assertIsNone(self.tracker.select([ball(100, confidence=0.11)], 0))
        # Every step selects a ball (selected() fails the test otherwise).
        observed = [
            self.selected([ball(100 + i * 25, confidence=0.11)], i / 30) for i in range(1, 6)
        ]
        self.assertEqual(len({b.track_id for b in observed}), 1)
        self.assertEqual(observed[-1].center, (225, 100))
        self.assertEqual(observed[-1].confidence, 0.11)

    def test_short_loss_returns_no_fabricated_detection_and_rejoins(self):
        self.tracker.select([ball(100)], 0)
        first = self.selected([ball(110)], 1 / 30)
        self.assertIsNone(self.tracker.select([], 2 / 30))
        self.assertIsNone(self.tracker.select([], 3 / 30))
        last = self.selected([ball(140)], 4 / 30)
        self.assertEqual(first.track_id, last.track_id)
        self.assertEqual(last.center, (140, 100))

    def test_long_loss_requires_confirmation_and_new_identity(self):
        self.tracker.select([ball(100)], 0)
        first = self.selected([ball(110)], 1 / 30)
        self.assertIsNone(self.tracker.select([], 0.5))
        self.assertIsNone(self.tracker.select([ball(400)], 0.6))
        last = self.selected([ball(410)], 0.6 + 1 / 30)
        self.assertNotEqual(first.track_id, last.track_id)

    def test_stationary_high_confidence_sign_cannot_block_acquisition(self):
        sign = ball(500, confidence=0.99)
        for i in range(10):
            self.assertIsNone(self.tracker.select([sign], i / 30))
        self.assertIsNone(self.tracker.select([sign, ball(100)], 10 / 30))
        self.assertEqual(self.selected([sign, ball(110)], 11 / 30).center, (110, 100))

    def test_motion_wins_over_higher_confidence_distractor(self):
        self.tracker.select([ball(100)], 0)
        self.tracker.select([ball(120)], 1 / 30)
        selected = self.selected([ball(140), ball(110, confidence=0.99)], 2 / 30)
        self.assertEqual(selected.center, (140, 100))

    def test_abrupt_reversal_keeps_identity(self):
        self.tracker.select([ball(100)], 0)
        before = self.selected([ball(130)], 1 / 30)
        after = self.selected([ball(100)], 2 / 30)
        self.assertEqual(before.track_id, after.track_id)
        self.assertEqual(self.selected([ball(70)], 3 / 30).track_id, before.track_id)

    def test_impossible_jump_and_invalid_boxes_rejected(self):
        self.tracker.select([ball(100)], 0)
        self.tracker.select([ball(110)], 1 / 30)
        self.assertIsNone(self.tracker.select([ball(600)], 2 / 30))
        self.assertIsNone(
            self.tracker.select(
                [
                    ball(float("nan")),
                    ball(-20),
                    ball(120, confidence=0.09),
                    Detection((120, 100, 119, 102), 0.9, None, 32),
                ],
                3 / 30,
            )
        )

    def test_stationary_track_is_released(self):
        self.tracker.select([ball(100)], 0)
        self.tracker.select([ball(110)], 1 / 30)
        observed = [self.tracker.select([ball(110)], i / 30) for i in range(2, 25)]
        self.assertTrue(all(b is None for b in observed[-5:]))

    def test_acquisition_requires_distinct_increasing_times(self):
        self.assertIsNone(self.tracker.select([ball(100), ball(110)], 0))
        for time_s in (0, -1, float("nan")):
            with self.assertRaises(ValueError):
                self.tracker.select([ball(120)], time_s)

    def test_persistent_static_clutter_is_suppressed(self):
        # A leaf detected every frame jitters by about 1 px. Before the filter engages
        # (1 s), the tracker can follow it until the stationary release; after that,
        # it is never selected again, so no new identities are created for it.
        def leaf(i):
            return ball(500 + (i % 2), confidence=0.3)

        selected = [self.tracker.select([leaf(i)], i / 30) for i in range(90)]
        self.assertTrue(all(s is None for s in selected[31:]))
        # A moving ball elsewhere is still acquired while the leaf is suppressed.
        self.assertIsNone(self.tracker.select([leaf(90), ball(100)], 90 / 30))
        self.assertEqual(self.selected([leaf(91), ball(115)], 91 / 30).center, (115, 100))

    def test_ball_crossing_same_spot_twice_is_not_suppressed(self):
        # Out and back along the same line, 1.5 s apart: each spot is seen at most twice.
        times = [i / 30 for i in range(60)]
        xs = [100 + 8 * i if i < 30 else 100 + 8 * (59 - i) for i in range(60)]
        selected = [self.tracker.select([ball(x)], t) for x, t in zip(xs, times, strict=True)]
        self.assertEqual(sum(s is not None for s in selected), 59)
        self.assertEqual(len({s.track_id for s in selected if s}), 1)

    def test_static_suppression_is_frame_rate_independent(self):
        for fps in (30, 120):
            tracker = BallTracker(self.cfg, 640, 360)
            for i in range(2 * fps):
                tracker.select([ball(500, confidence=0.3)], i / fps)
            kept = tracker._without_static([ball(500), ball(100)], 2 + 1 / fps, 2)
            self.assertEqual([c.center for c in kept], [(100, 100)], fps)

    def test_capture_fps_does_not_change_speed_or_gap_lifetime(self):
        for fps in (30, 120):
            tracker = BallTracker(self.cfg, 640, 360)
            records = []
            for i in range(fps):
                time_s = i / fps
                selected = tracker.select([ball(100 + 120 * time_s)], time_s)
                records.append(FrameRecord(i, time_s, ball=selected))
            self.assertAlmostEqual(tracker.velocity[0], 120)
            first = next(r.ball for r in records if r.ball)
            self.assertTrue(all(r.ball.track_id == first.track_id for r in records if r.ball))
            samples = build_trajectory(records, np.eye(3), 640, 360, self.cfg)
            self.assertTrue(all(s.source == "observed" for s in samples if s))
            self.assertIsNone(tracker.select([], 1.3))
            self.assertIsNone(tracker.select([ball(300)], 1.4))


if __name__ == "__main__":
    unittest.main()

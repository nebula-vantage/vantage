import unittest

from vantage.rallies import play_segments, segment_rallies
from vantage.records import Rally
from helpers import record, settings


class RallyTests(unittest.TestCase):
    def setUp(self):
        self.cfg = settings()
        self.records = [record(i) for i in range(30 * 60)]  # One minute with a tracked ball.

    def rallies(self, onsets, crossings=()):
        return segment_rallies(self.records, onsets, list(crossings), self.cfg)

    def test_regular_hits_form_one_rally(self):
        rally, = self.rallies([2.0, 3.1, 4.0, 5.2, 8.9, 10.0])  # Includes a 3.7 s quiet dink stretch.
        self.assertEqual((rally.start_s, rally.end_s), (2.0, 10.0))
        self.assertEqual(rally.shots, 6)

    def test_feeding_balls_back_is_not_a_rally(self):
        self.assertEqual(self.rallies([10.0, 11.5, 20.0, 30.0]), [])

    def test_long_quiet_gap_splits_rallies(self):
        rallies = self.rallies([1.0, 2.0, 3.0, 8.0, 9.0, 10.0])
        self.assertEqual([(r.start_s, r.end_s) for r in rallies], [(1.0, 3.0), (8.0, 10.0)])

    def test_hits_without_a_tracked_ball_are_another_court(self):
        for r in self.records[30 * 5:30 * 15]:
            r.ball = None
        self.assertEqual(self.rallies([6.0, 7.0, 8.0, 9.0]), [])

    def test_crossings_inside_a_rally_are_attached(self):
        rally, = self.rallies([1.0, 2.0, 3.0], crossings=[{"time_s": 1.5}, {"time_s": 7.0}])
        self.assertEqual(rally.crossing_times_s, [1.5])
        self.assertEqual(rally.shots, 3)

    def test_no_audio_means_no_rallies(self):
        self.assertEqual(self.rallies(None), [])


class SegmentTests(unittest.TestCase):
    def setUp(self):
        self.cfg = settings()

    def test_padding_clamps_to_video(self):
        segments = play_segments([Rally(1, .5, 5, [2]), Rally(2, 20, 29.5, [21])], 30, self.cfg)
        self.assertEqual(segments, [{"start_s": 0.0, "end_s": 6, "rally_ids": [1]},
                                    {"start_s": 19, "end_s": 30, "rally_ids": [2]}])

    def test_padding_merges_close_rallies(self):
        segments = play_segments([Rally(1, 2, 5, [3]), Rally(2, 6.5, 9, [7])], 30, self.cfg)
        self.assertEqual(segments, [{"start_s": 1, "end_s": 10, "rally_ids": [1, 2]}])

    def test_no_rallies_keeps_nothing(self):
        self.assertEqual(play_segments([], 30, self.cfg), [])


if __name__ == "__main__":
    unittest.main()

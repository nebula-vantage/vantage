import unittest

from make_stats_fixtures import build_fixture, estimated_fps, swift_config
from vantage.config import CONFIG

# Near-left, near-right, far-right, far-left of a court on a 640x360 frame.
CORNERS = [[20, 340], [620, 340], [520, 40], [120, 40]]


def frame(i, paddle_confidence=None):
    """A ball coming down and bouncing at frame 15, a player on court, a spectator just beyond
    the player margins, a weak detection, and optionally a paddle at the bounce."""
    y = 200 - abs(i - 15) * 3
    detections = [
        {"classID": 32, "confidence": 0.9, "box": [98, y - 2, 102, y + 2]},
        {"classID": 0, "confidence": 0.9, "box": [300, 150, 340, 250]},
        {"classID": 0, "confidence": 0.9, "box": [0, 0, 10, 30]},
        {"classID": 0, "confidence": 0.1, "box": [400, 150, 440, 250]},
    ]
    if paddle_confidence is not None and i == 15:
        detections.append(
            {"classID": 38, "confidence": paddle_confidence, "box": [95, 190, 125, 215]}
        )
    return {
        "timeSeconds": i / 30,
        "width": 640,
        "height": 360,
        "inferenceMilliseconds": 1,
        "detections": detections,
    }


class MakeStatsFixturesTests(unittest.TestCase):
    def test_records_inputs_trajectory_bounce_and_stats(self):
        fixture = build_fixture([frame(i) for i in range(31)], CORNERS, "synthetic")
        expected = fixture["expected"]
        self.assertEqual((fixture["width"], fixture["height"], fixture["fps"]), (640, 360, 30.0))
        # [time, balls, paddles, players]. The weak detection is left out; the spectator, 1.8 m
        # past a sideline, stays in so the Swift player filter is exercised. People are kept on
        # every third frame.
        self.assertEqual(
            fixture["frames"][0],
            [
                0.0,
                [[98, 153, 102, 157, 0.9]],
                [],
                [[300, 150, 340, 250, 0.9], [0, 0, 10, 30, 0.9]],
            ],
        )
        self.assertEqual(fixture["frames"][1][3], [])
        self.assertIsNone(expected["trajectory"][0])  # acquisition needs two observations
        self.assertEqual(expected["trajectory"][15][:3], ["o", 0, 1])
        self.assertEqual([c[0] for c in expected["bounce_candidates"]], [14, 15, 16])
        stats = expected["stats"]
        self.assertEqual([b["frame_index"] for b in stats["in_out_calls"]], [15])
        self.assertEqual(stats["in_out_calls"][0]["call"], "IN")
        self.assertEqual(stats["tracking_summary"]["frames_with_players"], 11)
        self.assertEqual(stats["tracking_summary"]["max_simultaneous_player_detections"], 1)
        self.assertEqual(stats["tracking_summary"]["player_tracks"], [])
        self.assertEqual(
            stats["motion"],
            {"measurement_type": "partial_per_track_footpoint_distance", "player_tracks": []},
        )
        # The phone runs the trained pickleball model: no COCO caveat.
        self.assertIn("Ball track IDs change after prolonged loss.", stats["quality"]["warnings"])
        self.assertEqual(len(expected["homography"]), 3)

    def test_paddle_at_the_threshold_suppresses_the_bounce(self):
        below = build_fixture([frame(i, 0.19) for i in range(31)], CORNERS, "below")
        at = build_fixture([frame(i, 0.20) for i in range(31)], CORNERS, "at")
        self.assertEqual(
            [b["frame_index"] for b in below["expected"]["stats"]["in_out_calls"]], [15]
        )
        self.assertEqual([b["frame_index"] for b in at["expected"]["stats"]["in_out_calls"]], [14])
        self.assertEqual(below["frames"][15][2], [[95, 190, 125, 215, 0.19]])

    def test_fps_from_timestamps(self):
        self.assertEqual(estimated_fps([0, 0.5, 1.0]), 2.0)
        self.assertEqual(estimated_fps([3.0]), 30.0)

    def test_config_uses_swift_property_names(self):
        config = swift_config(CONFIG)
        self.assertEqual(config["bounceMinFitImprovement"], 0.45)
        self.assertEqual(config["schemaVersion"], 2)
        self.assertEqual(config["tracker"]["confidenceWeight"], 0.15)
        self.assertEqual(config["cornerMarginFraction"], 0.12)
        self.assertEqual(len(config), 32)


if __name__ == "__main__":
    unittest.main()

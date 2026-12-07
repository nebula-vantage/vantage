import unittest

from make_replay_fixtures import build_fixture, frame_range, swift_config
from vantage.config import CONFIG
from vantage.replay import _image_point, camera_model

# Near-left, near-right, far-right, far-left of a court on a 640x360 frame.
CORNERS = [[20, 340], [620, 340], [520, 40], [120, 40]]


def ball(i, camera):
    """The ball's box in frame i of a flight from (3, 2, 1) m at (0.5, 8, 3) m/s."""
    t = i / 30
    u, v = _image_point(
        camera["projection"], (3.0 + 0.5 * t, 2.0 + 8.0 * t, 1.0 + 3.0 * t - 4.905 * t * t)
    )
    return {"classID": 32, "confidence": 0.9, "box": [u - 2, v - 2, u + 2, v + 2]}


def frame(i, camera):
    """The ball in flight for 0.8 s; a player on each side, a weaker person below the player
    confidence but within the fixtures' slack, a weak detection and a spectator off the court."""
    detections = [ball(i, camera)] if i < 24 else []
    detections += [
        {"classID": 0, "confidence": 0.9, "box": [300, 250, 340, 330]},
        {"classID": 0, "confidence": 0.8, "box": [310, 60, 324, 100]},
        {"classID": 0, "confidence": 0.22, "box": [100, 250, 140, 330]},
        {"classID": 0, "confidence": 0.1, "box": [400, 250, 440, 330]},
        {"classID": 0, "confidence": 0.9, "box": [0, 0, 10, 30]},
    ]
    return {
        "timeSeconds": i / 30,
        "width": 640,
        "height": 360,
        "inferenceMilliseconds": 1,
        "detections": detections,
    }


class MakeReplayFixturesTests(unittest.TestCase):
    def setUp(self):
        camera = camera_model(CORNERS, 640, 360)
        assert camera is not None
        self.fixture = build_fixture([frame(i, camera) for i in range(45)], CORNERS, "synthetic")

    def test_records_every_frames_people_and_the_inputs(self):
        frames = self.fixture["frames"]
        self.assertEqual(len(frames), 45)
        # [time, balls, paddles, players]: people on every frame (not every third, as the stats
        # fixtures keep them), the weaker person within the slack included, the weak one not.
        self.assertEqual(
            frames[31],
            [
                31 / 30,
                [],
                [],
                [
                    [300, 250, 340, 330, 0.9],
                    [310, 60, 324, 100, 0.8],
                    [100, 250, 140, 330, 0.22],
                    [0, 0, 10, 30, 0.9],
                ],
            ],
        )
        self.assertEqual(len(frames[0][1]), 1)
        self.assertEqual((self.fixture["width"], self.fixture["height"]), (640, 360))
        self.assertEqual(self.fixture["corners"], CORNERS)

    def test_expected_replay_is_build_replays_from_the_phones_rows(self):
        expected = self.fixture["expected"]
        # Only people at or above detection.player_confidence are rows' players: one per side.
        self.assertEqual([p["label"] for p in expected["players"]], ["Near player", "Far player"])
        self.assertEqual([p["id"] for p in expected["players"]], ["near-1", "far-1"])
        self.assertTrue(expected["camera"]["focal_estimated"])
        self.assertEqual(expected["camera"]["corner_error_px"], 0.0)
        # The tracker acquires the ball on its second observation; one arc fits the rest.
        [piece] = expected["ball"]
        self.assertEqual((piece["quality"], piece["observations"]), ("fitted", 23))
        for value, truth in zip(piece["p0"], (3.0 + 0.5 / 30, 2.0 + 8.0 / 30, 1.095), strict=True):
            self.assertAlmostEqual(value, truth, delta=0.05)
        # No events.jsonl: no hits, and bounces only from the stats' IN/OUT calls (none here).
        self.assertEqual(expected["events"], [])
        self.assertEqual(
            self.fixture["summary"]["pieces"], {"fitted": 1, "approximate": 0, "bridged": 0}
        )

    def test_frame_range(self):
        self.assertEqual(frame_range("10:20"), slice(10, 20))
        self.assertEqual(frame_range(":5"), slice(None, 5))
        self.assertEqual(frame_range("3:"), slice(3, None))

    def test_config_uses_swift_property_names(self):
        config = swift_config(CONFIG)
        self.assertEqual(config, self.fixture["config"])
        self.assertEqual(config["ballBreakRunS"], 0.05)
        self.assertEqual(config["playerHeightRangeM"], [1.4, 2.1])
        self.assertEqual(config["kitchenDepthM"], 2.1336)
        # The court and kitchen sizes and every CONFIG["replay"] value.
        self.assertEqual(len(config), len(CONFIG["replay"]) + 3)


if __name__ == "__main__":
    unittest.main()

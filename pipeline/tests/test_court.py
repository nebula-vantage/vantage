import re
import tempfile
import unittest
from pathlib import Path

import numpy as np
from helpers import settings
from vantage.court import (
    compute_homography,
    load_calibration,
    project,
    save_calibration,
    stands_near_court,
)


class CourtTests(unittest.TestCase):
    def setUp(self):
        self.cfg = settings()
        self.corners = [[20, 220], [300, 220], [280, 20], [40, 20]]

    def test_corner_mapping_and_inverse(self):
        h = compute_homography(self.corners, 320, 240, self.cfg)
        expected = [(0, 0), (6.10, 0), (6.10, 13.41), (0, 13.41)]
        np.testing.assert_allclose([project(p, h) for p in self.corners], expected, atol=1e-5)
        net = (3.05, 6.705)
        np.testing.assert_allclose(project(project(net, np.linalg.inv(h)), h), net, atol=1e-5)

    def test_invalid_corners(self):
        for corners in (
            [[0, 0]] * 4,
            [[0, 0], [319, 239], [319, 0], [0, 239]],
            [[0, 0], [999, 0], [30, 30], [0, 30]],
        ):
            with self.assertRaises(ValueError):
                compute_homography(corners, 320, 240, self.cfg)

    def test_corners_may_sit_just_outside_the_frame(self):
        # A steep or fence mount can cut a corner off: it may be marked up to 12% of the frame's
        # shorter side (28.8 px of 240) past an edge, as a real court with one corner cropped.
        self.assertEqual(self.cfg["court"]["corner_margin_fraction"], 0.12)
        cropped = [[-28, 220], [300, 220 + 47], [280, 20], [40, -28]]
        h = compute_homography(cropped, 320, 240, self.cfg)
        np.testing.assert_allclose(project(cropped[0], h), (0, 0), atol=1e-5)
        # Each corner moved just past the margin, with its position in the list.
        too_far: list[tuple[list[float], int]] = [
            ([-29, 220], 0),
            ([349, 220], 1),
            ([280, 268.9], 2),
            ([40, -28.9], 3),
        ]
        for corner, at in too_far:
            corners: list[list[float]] = [list(point) for point in cropped]
            corners[at] = corner
            with self.subTest(corner=corner), self.assertRaisesRegex(ValueError, "video frame"):
                compute_homography(corners, 320, 240, self.cfg)

    def test_the_web_app_marks_corners_within_the_same_margin(self):
        app = (Path(__file__).resolve().parents[1] / "vantage" / "web" / "app.js").read_text()
        fraction = re.search(r"const CORNER_MARGIN_FRACTION = ([0-9.]+);", app)
        assert fraction is not None, "app.js no longer declares CORNER_MARGIN_FRACTION"
        self.assertEqual(float(fraction.group(1)), self.cfg["court"]["corner_margin_fraction"])

    def test_cache_validation(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            h = compute_homography(self.corners, 320, 240, self.cfg)
            save_calibration(path, h, self.corners, 320, 240)
            np.testing.assert_allclose(load_calibration(path, 320, 240, self.cfg), h)
            self.assertIsNone(load_calibration(path, 640, 480, self.cfg))
            np.save(path / "homography.npy", np.eye(3))
            self.assertIsNone(load_calibration(path, 320, 240, self.cfg))
            (path / "calibration.json").write_text("invalid")
            self.assertIsNone(load_calibration(path, 320, 240, self.cfg))

    def test_horizon_returns_none(self):
        self.assertIsNone(project((1, 0), np.array([[1, 0, 0], [0, 1, 0], [0, 1, 0]])))

    def test_people_count_as_players_only_on_or_beside_the_court(self):
        h = compute_homography(self.corners, 320, 240, self.cfg)
        to_image = np.linalg.inv(h)

        def standing_at(x_m, y_m):
            feet_x, feet_y = project((x_m, y_m), to_image)
            return (feet_x - 8, feet_y - 40, feet_x + 8, feet_y)

        # Margins (config replay.player_*_margin_m): 1.5 m past a sideline, 2.5 m behind a baseline.
        for x_m, y_m in ((3.05, 6.7), (-1.0, 5.0), (7.4, 9.0), (3.0, -2.0), (1.0, 15.5)):
            with self.subTest(court_point=(x_m, y_m)):
                self.assertTrue(stands_near_court(standing_at(x_m, y_m), h, self.cfg))
        for x_m, y_m in ((-2.0, 5.0), (8.5, 10.0), (3.0, -3.0), (3.0, 16.5), (-6.0, 20.0)):
            with self.subTest(court_point=(x_m, y_m)):
                self.assertFalse(stands_near_court(standing_at(x_m, y_m), h, self.cfg))
        # Feet at the homography's horizon can't be placed on the court at all.
        horizon = np.array([[1, 0, 0], [0, 1, 0], [0, 1, 0]], dtype=float)
        self.assertFalse(stands_near_court((0, -10, 2, 0), horizon, self.cfg))

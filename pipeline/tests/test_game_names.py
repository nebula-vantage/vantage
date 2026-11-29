import unittest
from datetime import datetime

from vantage.game_names import game_name, part_of_day, readable_name

SATURDAY_EVENING = datetime(2026, 11, 28, 19, 5)


class GameNameTests(unittest.TestCase):
    def test_device_names_become_the_day_and_time(self):
        for filename in (
            "IMG_4021.MOV",
            "IMG_E4021.mov",
            "MVI_0042.MP4",
            "DSC_0012.mp4",
            "DSCN0012.AVI",
            "GX010123.MP4",
            "GOPR0042.MP4",
            "DJI_0001.MP4",
            "VID-0001.mp4",
            "Video 1.mov",
            "trim.4B2A9C1D-77E0-4C55-9D2A-7F1E2B3C4D5E.MOV",
            "RPReplay_Final1690000000.MP4",
            "Screen Recording 2026-11-28 at 7.05.12 PM.mov",
            "1700000000.mp4",
            "4b2a9c1d-77e0-4c55-9d2a-7f1e2b3c4d5e.mp4",
        ):
            with self.subTest(filename):
                self.assertEqual(game_name(filename, SATURDAY_EVENING), "Saturday evening game")

    def test_a_timestamp_in_the_file_name_wins_over_the_analysis_time(self):
        self.assertEqual(
            game_name("PXL_20261126_073015123.mp4", SATURDAY_EVENING), "Thursday morning game"
        )
        self.assertEqual(
            game_name("VID_20261127_134501.mp4", SATURDAY_EVENING), "Friday afternoon game"
        )
        self.assertEqual(game_name("20261129_221500.mp4", SATURDAY_EVENING), "Sunday night game")
        # Not a real date: fall back to when it was analyzed.
        self.assertEqual(
            game_name("VID_20261399_250000.mp4", SATURDAY_EVENING), "Saturday evening game"
        )

    def test_names_people_wrote_are_kept_and_read_as_words(self):
        cases = {
            "Weekend match.mp4": "Weekend match",
            "../Weekend match.mp4": "Weekend match",
            "C:\\Videos\\Sam vs PJ.mov": "Sam vs PJ",
            "indoor_doubles_fwuks_0500_long_mid_baseline.mp4": (
                "Indoor doubles fwuks 0500 long mid baseline"
            ),
            "tuesday-league-final.mov": "Tuesday league final",
            "Finals - game 2.mp4": "Finals - game 2",
            "Mixed   doubles__semis.webm": "Mixed doubles semis",
            "Videos of the finals.mp4": "Videos of the finals",
            "Clipper Cup.mp4": "Clipper Cup",
            "no-suffix": "No suffix",
        }
        for filename, expected in cases.items():
            with self.subTest(filename):
                self.assertEqual(game_name(filename, SATURDAY_EVENING), expected)

    def test_shown_names_are_stable_and_keep_their_dots(self):
        for name in (
            "Saturday evening game",
            "Indoor doubles fwuks 0500 long mid baseline",
            "Finals v1.2",
        ):
            with self.subTest(name):
                self.assertEqual(readable_name(name, SATURDAY_EVENING), name)
        self.assertEqual(readable_name("IMG_4021", SATURDAY_EVENING), "Saturday evening game")

    def test_long_names_are_cut_to_the_stored_length(self):
        name = game_name("A" * 200 + ".mp4", SATURDAY_EVENING)
        self.assertEqual(len(name), 120)

    def test_parts_of_the_day(self):
        self.assertEqual(
            [part_of_day(hour) for hour in (4, 5, 11, 12, 16, 17, 20, 21, 23)],
            [
                "night",
                "morning",
                "morning",
                "afternoon",
                "afternoon",
                "evening",
                "evening",
                "night",
                "night",
            ],
        )


if __name__ == "__main__":
    unittest.main()

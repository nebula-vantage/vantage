import os
import subprocess
import tempfile
import time
import unittest
from datetime import UTC, datetime
from pathlib import Path

import cv2
import numpy as np
from imageio_ffmpeg import get_ffmpeg_exe
from vantage.game_names import game_name, part_of_day, readable_name, recorded_time


def wall_clock(year: int, month: int, day: int, hour: int, minute: int) -> datetime:
    """A naive local wall-clock time. Game names and recorded_time() use these on purpose:
    "Saturday evening" means the clock where the game was played, not a UTC instant."""
    return datetime(year, month, day, hour, minute)  # noqa: DTZ001 - naive on purpose


SATURDAY_EVENING = wall_clock(2026, 11, 28, 19, 5)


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
            "C0042.MP4",
            "video.mp4",
            "Movie 2.mov",
            "untitled.mov",
        ):
            with self.subTest(filename):
                self.assertEqual(game_name(filename, SATURDAY_EVENING), "Saturday evening game")

    def test_a_timestamp_in_the_file_name_wins_over_the_analysis_time(self):
        self.assertEqual(
            game_name("VID_20261126_073015.mp4", SATURDAY_EVENING), "Thursday morning game"
        )
        # With separators, as WhatsApp writes it.
        self.assertEqual(
            game_name("WhatsApp Video 2026-11-26 at 07.30.15.mp4", SATURDAY_EVENING),
            "Thursday morning game",
        )
        self.assertEqual(
            game_name("2026-11-26 07.30.15.mov", SATURDAY_EVENING), "Thursday morning game"
        )

    def test_twelve_hour_times_are_read_as_such(self):
        for filename, name in (
            ("Screen Recording 2026-11-28 at 10.05.12 PM.mov", "Saturday night game"),
            ("Screen Recording 2026-11-28 at 7.05.12 PM.mov", "Saturday evening game"),
            ("Screen Recording 2026-11-28 at 12.30.00 AM.mov", "Saturday night game"),
            ("Screen Recording 2026-11-28 at 12.30.00 PM.mov", "Saturday afternoon game"),
            ("WhatsApp Video 2026-11-26 at 11.15.02 PM.mp4", "Thursday night game"),
        ):
            with self.subTest(filename):
                self.assertEqual(game_name(filename, SATURDAY_EVENING), name)

    def test_pixel_names_are_utc_times(self):
        # Pixel phones name videos by the UTC time: 00:05 UTC on Nov 29 is 19:05 on Saturday
        # Nov 28 in Toronto.
        previous = os.environ.get("TZ")
        os.environ["TZ"] = "America/Toronto"
        time.tzset()
        try:
            self.assertEqual(
                game_name("PXL_20261129_000500123.mp4", SATURDAY_EVENING), "Saturday evening game"
            )
        finally:
            if previous is None:
                os.environ.pop("TZ", None)
            else:
                os.environ["TZ"] = previous
            time.tzset()

    def test_vantage_camera_names_are_utc_times(self):
        # The iPhone app's camera names a take by when it started, in UTC: 00:05 UTC on Nov 29 is
        # 19:05 on Saturday Nov 28 in Toronto.
        previous = os.environ.get("TZ")
        os.environ["TZ"] = "America/Toronto"
        time.tzset()
        try:
            self.assertEqual(
                game_name("Match-2026-11-29T000500-4F2A9C.mov", SATURDAY_EVENING),
                "Saturday evening game",
            )
            self.assertEqual(
                game_name("Match-2026-11-26T123015-0B1C2D.mov", SATURDAY_EVENING),
                "Thursday morning game",
            )
        finally:
            if previous is None:
                os.environ.pop("TZ", None)
            else:
                os.environ["TZ"] = previous
            time.tzset()
        # Names people give their matches are kept.
        self.assertEqual(game_name("Match-point-final.mov", SATURDAY_EVENING), "Match point final")
        self.assertEqual(game_name("Match 2026-11-28.mov", SATURDAY_EVENING), "Match 2026-11-28")

    def test_names_with_a_camera_like_word_are_kept(self):
        for filename, name in (
            ("C0042 finals.mp4", "C0042 finals"),
            ("Video of the final.mov", "Video of the final"),
            ("clipboard.mp4", "Clipboard"),
        ):
            with self.subTest(filename):
                self.assertEqual(game_name(filename, SATURDAY_EVENING), name)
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

    def test_long_coded_names_tools_make_become_the_day_and_time(self):
        # Four or more parts joined by underscores or dashes, one a code (a four-digit zero-padded
        # number, or nine or more digits): a tool or a dataset named it, not the player.
        for filename in (
            "indoor_doubles_fwuks_0500_long_mid_baseline.mp4",
            "burlington_gold_0300_low_steep_corner.mp4",
            "court-cam-export-1700000000.mp4",
        ):
            with self.subTest(filename):
                self.assertEqual(game_name(filename, SATURDAY_EVENING), "Saturday evening game")
        # Names people number themselves, short names, and names with spaces are the player's.
        for filename, expected in {
            "round_01.mp4": "Round 01",
            "Club_Finals_Game_01.mp4": "Club Finals Game 01",
            "league-night-week-03.mov": "League night week 03",
            "tournament_round_2_court_07.mp4": "Tournament round 2 court 07",
            "smith-jones-vs-lee-02.mp4": "Smith jones vs lee 02",
            "2026-05-01-doubles.mp4": "2026 05 01 doubles",
            "sunday-doubles-round-robin-game-2.mp4": "Sunday doubles round robin game 2",
            "Finals 0500 doubles final cut.mp4": "Finals 0500 doubles final cut",
        }.items():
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

    def test_separators_around_a_camera_name_are_ignored(self):
        # "clip_" is a bare "clip", as a camera names it. Kept as "Clip", the games list would
        # read the saved name again and show the day and time instead.
        for filename in (
            "clip__.mov",
            "_video.mp4",
            "video-.mp4",
            "untitled_3_.mov",
            "-IMG_4021-.MOV",
            "untitled\t3.mov",
            "img__20261128__20261128_img_.mp4",
        ):
            with self.subTest(filename):
                self.assertEqual(game_name(filename, SATURDAY_EVENING), "Saturday evening game")

    def test_every_made_name_reads_back_unchanged(self):
        # A saved game keeps the name made at upload, and the games list reads it again later.
        later = wall_clock(2026, 12, 2, 9, 0)
        for filename in (
            "IMG_4021.MOV",
            "Screen Recording 2026-11-28 at 7.05.12 PM.mov",
            "clip__.mov",
            "_video.mp4",
            "clipboard.mp4",
            "Clipper Cup.mp4",
            "C0042 finals.mp4",
            "Video of the final.mov",
            "no-suffix",
            "Mixed   doubles__semis.webm",
            "tuesday-league-final.mov",
            "Finals - game 2.mp4",
            "2026-05-01-doubles.mp4",
            "round_01.mp4",
            "indoor_doubles_fwuks_0500_long_mid_baseline.mp4",
            "A" * 200 + ".mp4",
            "Video\tof the final.mov",
            # Cut to 120 characters, this loses its only spaces, which kept its dashes.
            "league-night-" * 12 + "final round.mp4",
            "a-b " + "x" * 130 + ".mp4",
        ):
            made = game_name(filename, SATURDAY_EVENING)
            with self.subTest(filename):
                self.assertEqual(readable_name(made, later), made)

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


class RecordedTimeTests(unittest.TestCase):
    """Camera names are named from the recording time a video stores, not the upload time."""

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.plain = self.root / "plain.mp4"
        writer = cv2.VideoWriter(str(self.plain), cv2.VideoWriter.fourcc(*"mp4v"), 6, (64, 48))
        for _ in range(4):
            writer.write(np.zeros((48, 64, 3), np.uint8))
        writer.release()

    def tagged(self, name, *metadata):
        out = self.root / name
        command = [
            get_ffmpeg_exe(),
            "-y",
            "-loglevel",
            "error",
            "-i",
            str(self.plain),
            "-c",
            "copy",
        ]
        command += ["-movflags", "use_metadata_tags"]
        for item in metadata:
            command += ["-metadata", item]
        subprocess.run([*command, str(out)], check=True)
        return out

    def test_an_iphone_recording_time_is_its_local_time(self):
        video = self.tagged(
            "IMG_6001.MOV",
            "com.apple.quicktime.creationdate=2026-11-21T10:15:00-0500",
            "creation_time=2026-11-21T15:15:00Z",
        )
        self.assertEqual(recorded_time(video), wall_clock(2026, 11, 21, 10, 15))

    def test_a_utc_creation_time_reads_in_this_computers_time_zone(self):
        video = self.tagged("VID_0001.mp4", "creation_time=2026-11-21T15:15:00Z")
        expected = datetime(2026, 11, 21, 15, 15, tzinfo=UTC).astimezone()
        self.assertEqual(recorded_time(video), expected.replace(tzinfo=None))

    def test_no_or_implausible_metadata_reads_as_unknown(self):
        self.assertIsNone(recorded_time(self.plain))
        zero = self.tagged("zero.mp4", "creation_time=1970-01-01T00:00:00Z")
        self.assertIsNone(recorded_time(zero))
        self.assertIsNone(recorded_time(self.root / "missing.mp4"))

    def test_metadata_in_another_encoding_is_skipped_not_fatal(self):
        out = self.root / "latin1.mp4"
        command = [
            get_ffmpeg_exe(),
            "-y",
            "-loglevel",
            "error",
            "-i",
            str(self.plain),
            "-c",
            "copy",
        ]
        command += [
            "-metadata",
            b"title=Caf\xe9 final",
            "-metadata",
            "creation_time=2026-11-21T15:15:00Z",
        ]
        subprocess.run([*command, str(out)], check=True)
        expected = datetime(2026, 11, 21, 15, 15, tzinfo=UTC).astimezone()
        self.assertEqual(recorded_time(out), expected.replace(tzinfo=None))

    def test_the_recording_time_names_camera_files_only(self):
        played = wall_clock(2026, 11, 21, 10, 15)  # Saturday morning
        self.assertEqual(
            game_name("IMG_6001.MOV", SATURDAY_EVENING, played), "Saturday morning game"
        )
        self.assertEqual(game_name("League final.mov", SATURDAY_EVENING, played), "League final")
        # A time in the file name is the recording time too, and wins.
        self.assertEqual(
            game_name("VID_20261126_073015.mp4", SATURDAY_EVENING, played),
            "Thursday morning game",
        )


if __name__ == "__main__":
    unittest.main()

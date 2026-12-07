import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from make_coaching_fixtures import OUTPUT, QUESTIONS, build_fixture, encode, main, variants
from vantage.coaching import FOCUSES, validate_stats


class MakeCoachingFixturesTests(unittest.TestCase):
    def test_committed_fixture_matches_the_python_coach(self):
        # The Swift coach is tested against this file, so it must say what coaching.py says now.
        self.assertEqual(
            OUTPUT.read_text(),
            encode(build_fixture()),
            "Regenerate it: uv run python tools/coreml/make_coaching_fixtures.py",
        )

    def test_variants_are_valid_statistics_reaching_other_branches(self):
        sample = json.loads(json.dumps(build_fixture()["cases"][0]["stats"]))
        games = dict(variants(sample))
        for name, stats in games.items():
            with self.subTest(name):
                validate_stats(stats)
                self.assertNotIn("synthetic", stats)
        statuses = {
            name: validate_stats(stats)["quality"]["status"] for name, stats in games.items()
        }
        self.assertEqual(statuses["no-ball-evidence"], "insufficient_evidence")
        self.assertEqual(statuses["limited-evidence"], "limited_evidence")
        fixture = build_fixture()
        headlines = {
            case["name"]: case["reports"]["consistency"]["headline"] for case in fixture["cases"]
        }
        self.assertEqual(
            headlines["zero-crossing-rally"],
            "Review the recording before choosing a practice goal",
        )
        limited = next(c for c in fixture["cases"] if c["name"] == "limited-evidence")
        warnings = limited["reports"]["review"]["quality"]["warnings"]
        self.assertIn("Low ball detection coverage.", warnings)
        self.assertFalse(any("COCO" in warning for warning in warnings))

    def test_main_writes_the_fixture(self):
        with tempfile.TemporaryDirectory() as folder:
            output = Path(folder) / "coaching.json"
            argv = ["make_coaching_fixtures.py", "--output", str(output)]
            with mock.patch("sys.argv", argv), contextlib.redirect_stdout(io.StringIO()) as printed:
                main()
            self.assertEqual(output.read_text(), encode(build_fixture()))
            self.assertIn("11 games", printed.getvalue())

    def test_every_focus_answers_every_question(self):
        for case in build_fixture()["cases"]:
            self.assertEqual(sorted(case["reports"]), sorted(FOCUSES))
            for focus in FOCUSES:
                questions = [answer["question"] for answer in case["answers"][focus]]
                self.assertEqual(questions, list(QUESTIONS))


if __name__ == "__main__":
    unittest.main()

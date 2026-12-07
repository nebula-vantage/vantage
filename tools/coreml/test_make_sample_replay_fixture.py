import unittest

from make_sample_replay_fixture import FIXTURE, build_fixture, encoded


class MakeSampleReplayFixtureTests(unittest.TestCase):
    def test_the_committed_fixture_is_current(self):
        # A plain comparison: a few hundred kilobytes of JSON would make assertEqual's diff
        # unreadable.
        current = FIXTURE.read_text() == encoded(build_fixture())
        self.assertTrue(
            current,
            "demo_replay changed: regenerate the fixture with "
            "`uv run python tools/coreml/make_sample_replay_fixture.py` and port the change to "
            "VantageKit's SampleReplay.",
        )


if __name__ == "__main__":
    unittest.main()

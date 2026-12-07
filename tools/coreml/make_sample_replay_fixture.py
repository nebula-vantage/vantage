"""Generate the sample game's 3D replay parity fixture for the Swift port (VantageKit tests).

The iPhone app's sample game shows `replay.demo_replay` of the web's sample stats
(pipeline/vantage/web/demo-stats.json, bundled in the app as sample-game-stats.json), as the
web's sample game does. VantageKit's `SampleReplay` ports it and `SampleReplayParityTests`
compares the two through this fixture. test_make_sample_replay_fixture.py fails while the
committed fixture differs from what demo_replay gives now, so a change to the Python side has
to be regenerated, and then ported, before it lands:

    uv run python tools/coreml/make_sample_replay_fixture.py
"""

import json
from pathlib import Path

from vantage.replay import demo_replay

ROOT = Path(__file__).resolve().parents[2]
STATS = ROOT / "pipeline/vantage/web/demo-stats.json"
FIXTURE = ROOT / "ios/VantageKit/Tests/VantageKitTests/Fixtures/replay-sample.json"


def build_fixture():
    """The web's sample replay, as the server sends it."""
    return demo_replay(json.loads(STATS.read_text()))


def encoded(fixture):
    return json.dumps(fixture, separators=(",", ":"), allow_nan=False) + "\n"


def main():
    FIXTURE.write_text(encoded(build_fixture()))
    print(FIXTURE.relative_to(ROOT))


if __name__ == "__main__":
    main()

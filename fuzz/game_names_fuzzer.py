"""Fuzz target: every video file name gets a game name, and that name reads back unchanged.

The web app saves the name it makes at upload and reads it again whenever it lists games
(coaching_server._game_name), so readable_name() has to map each name it makes to itself.
ClusterFuzzLite runs this (.clusterfuzzlite/); fuzz/README.md says how to run it yourself.
"""

import sys
from datetime import datetime

import atheris

with atheris.instrument_imports(include=["vantage"]):
    from vantage.game_names import MAX_LENGTH, game_name, readable_name

# Game names use local wall-clock times, so these are naive on purpose.
UPLOADED = datetime(2026, 11, 28, 19, 5)  # noqa: DTZ001
LISTED = datetime(2026, 12, 2, 9, 30)  # noqa: DTZ001


def test_one_input(data: bytes) -> None:
    stem = data.decode("utf-8", errors="replace")
    made = readable_name(stem, UPLOADED)
    if not made or len(made) > MAX_LENGTH:
        raise AssertionError(f"{stem!r} was named {made!r}")
    again = readable_name(made, LISTED)
    if again != made:
        raise AssertionError(f"{stem!r} was named {made!r}, which reads back as {again!r}")
    game_name(f"{stem}.mov", UPLOADED)


def main() -> None:
    atheris.Setup(sys.argv, test_one_input)
    atheris.Fuzz()


if __name__ == "__main__":
    main()

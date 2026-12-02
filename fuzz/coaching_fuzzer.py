"""Fuzz target: statistics sent for a coaching report are either refused with a ValueError or
turned into a report and offline answers without crashing.

An input is a question, a newline, then the statistics as JSON; the seed corpus starts from the
sample game's (pipeline/vantage/web/demo-stats.json). ClusterFuzzLite runs this
(.clusterfuzzlite/); fuzz/README.md says how to run it yourself.
"""

import contextlib
import json
import sys

import atheris

with atheris.instrument_imports(include=["vantage"]):
    from vantage.coaching import FOCUSES, build_report, local_answer, validate_stats


def test_one_input(data: bytes) -> None:
    question, _, document = data.decode("utf-8", errors="replace").partition("\n")
    try:
        stats = validate_stats(json.loads(document))
    except (ValueError, RecursionError):
        return  # Not JSON, or statistics the page is told are invalid.
    for focus in sorted(FOCUSES):
        report = build_report(stats, focus)
        # An empty or overlong question is refused with a message to show.
        with contextlib.suppress(ValueError):
            local_answer(report, question)


def main() -> None:
    atheris.Setup(sys.argv, test_one_input)
    atheris.Fuzz()


if __name__ == "__main__":
    main()

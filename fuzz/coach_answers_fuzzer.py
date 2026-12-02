"""Fuzz target: whatever an AI coach engine answers, the answer is cleaned to what the app can
show (only this game's moment ids, only times inside the video) or refused with EngineError,
never another exception.

Engine replies are model output that coach_engines.py parses as JSON, so the input is parsed
as JSON and given to sanitize_chat() and sanitize_analysis(). ClusterFuzzLite runs this
(.clusterfuzzlite/); fuzz/README.md says how to run it yourself.
"""

import contextlib
import json
import sys

import atheris

# Imported before instrumentation, which only covers the vantage package. build.sh bundles
# NumPy's hidden numpy._core._exceptions module for fuzzers that import NumPy at the top.
import numpy  # noqa: F401

with atheris.instrument_imports(include=["vantage"]):
    from vantage.coach_engines import EngineError
    from vantage.video_coach import sanitize_analysis, sanitize_chat

DURATION_S = 60.0
EVIDENCE = {"moments": [{"id": "m01"}, {"id": "m02"}], "video": {"duration_s": DURATION_S}}
CHAT_IDS = ["m01", "m02", "t-000300"]


def _check(items: list, allowed: set[str]) -> None:
    for item in items:
        times, ids = item.get("time_s", []), item.get("moment_ids", [])
        if not all(0 <= t <= DURATION_S for t in times) or not set(ids) <= allowed:
            raise AssertionError(f"kept an invalid reference: {item!r}")


def test_one_input(data: bytes) -> None:
    try:
        raw = json.loads(data.decode("utf-8", errors="replace"))
    except (ValueError, RecursionError):
        return
    with contextlib.suppress(EngineError):  # An answer with nothing usable in it.
        _check([sanitize_chat(raw, CHAT_IDS, DURATION_S)], set(CHAT_IDS))
    for player in (None, "me"):
        with contextlib.suppress(EngineError):
            analysis = sanitize_analysis(raw, EVIDENCE, player)
            _check(analysis["strengths"] + analysis["improvements"], {"m01", "m02"})
            notes = {note["moment_id"] for note in analysis["moment_notes"]}
            if not notes <= {"m01", "m02"}:
                raise AssertionError(f"kept a note for an unknown moment: {notes!r}")


def main() -> None:
    atheris.Setup(sys.argv, test_one_input)
    atheris.Fuzz()


if __name__ == "__main__":
    main()

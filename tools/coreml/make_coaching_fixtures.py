"""Generate coaching parity fixtures for the Swift port (VantageKit's Coach).

The iPhone coaches a game with a Swift port of the web app's local coach
(pipeline/vantage/coaching.py): the same report for each focus, and the same fixed answers.
This feeds games through `build_report` and `local_answer` and records what they return; the
Swift tests (CoachingParityTests) coach the same statistics and must write the same words.

The games are the sample game (bundled by the app as sample-game-stats.json), the two
statistics parity fixtures (stats the desktop engine computed from real clips) and variants of
the sample that reach the coach's other branches: no ball evidence, limited evidence, sparse
rallies, no rallies, a rally with no crossings, landings without close calls, no speed, and a
COCO caveat. Statistics are read as the phone's analysis writes them, by the trained
pickleball model.

    uv run python tools/coreml/make_coaching_fixtures.py

The committed fixture must match a fresh run (test_make_coaching_fixtures.py), so a change to
the Python coach fails until the fixture is regenerated and the Swift port matches it.
"""

import argparse
import json
from copy import deepcopy
from pathlib import Path

from vantage.coaching import FOCUSES, build_report, local_answer

ROOT = Path(__file__).resolve().parents[2]
SAMPLE = ROOT / "ios/VantageMobile/Resources/sample-game-stats.json"
FIXTURES = ROOT / "ios/VantageKit/Tests/VantageKitTests/Fixtures"
OUTPUT = FIXTURES / "coaching.json"
# Stats parity fixtures whose expected statistics are coached as they are.
STATS_FIXTURES = ("stats-outdoor-webcam.json", "stats-indoor-doubles.json")
# The phone's model (make_stats_fixtures.phone_config): the trained pickleball model, so a
# COCO caveat is dropped from the warnings, as the desktop does for its analyses.
PHONE_MODEL = {"path": "pickleball-v1.pt", "classes": {"player": 0, "ball": 1, "paddle": 2}}
COCO_WARNING = "Low ball detection coverage; COCO may miss pickleballs and paddles."
# Each case's questions, asked of every focus's report: one for each kind of answer, with a
# question about coverage's "accuracy score" (about the evidence, not out of scope) and one in
# surrounding spaces.
QUESTIONS = (
    "What should I practice next?",
    "Which moment should I review?",
    "How reliable are these observations?",
    "How fast was the ball going?",
    "Were any balls out? Show me the line calls.",
    "Who won the game?",
    "My wrist is in pain after this session",
    "What is the coverage accuracy score?",
    "Tell me about this session",
    "  How can I improve my serve?  ",
)


def with_rallies(stats, rallies):
    """`stats` with these rallies, and the counts and crossings that follow from them."""
    stats = deepcopy(stats)
    fps = stats["video"]["fps"]
    for rally in rallies:
        times = rally.get("crossing_times_s", [])
        if len(times) != rally["shots"]:
            step = (rally["end_s"] - rally["start_s"]) / (rally["shots"] + 1)
            times = [round(rally["start_s"] + step * (i + 1), 3) for i in range(rally["shots"])]
        rally["crossing_times_s"] = times
        rally["duration_s"] = rally["end_s"] - rally["start_s"]
    stats["rallies"] = rallies
    stats["rally_count"] = len(rallies)
    stats["shots_per_rally"] = [r["shots"] for r in rallies]
    stats["shot_count"] = sum(stats["shots_per_rally"])
    stats["longest_rally"] = max(stats["shots_per_rally"], default=0)
    stats["crossing_events"] = [
        {"frame_index": int(t * fps), "time_s": t} for r in rallies for t in r["crossing_times_s"]
    ]
    return stats


def variants(sample):
    """Variants of the sample game for the coach's other branches, none of them synthetic."""
    real = deepcopy(sample)
    real.pop("synthetic", None)
    real.pop("session_name", None)

    no_ball = deepcopy(real)
    no_ball["quality"].update(
        status="insufficient_evidence", ball_detection_coverage=0.0, observed_frames=0
    )

    # A heuristic status with under 30% coverage reads as limited evidence; a COCO caveat goes.
    limited = deepcopy(real)
    limited["quality"].update(ball_detection_coverage=0.24, observed_frames=1296)
    limited["quality"]["warnings"].append(COCO_WARNING)

    # No rally has enough of the ball seen to be supported: the best is still reviewed.
    sparse_rallies = deepcopy(real["rallies"])
    for rally in sparse_rallies:
        rally["ball_observation_coverage"] = round(rally["ball_observation_coverage"] / 4, 4)
    sparse = with_rallies(real, sparse_rallies)

    # Ties: rally 7 matches rally 3's crossings and coverage, rally 8 rally 2's crossings.
    tied_rallies = deepcopy(real["rallies"])
    tied_rallies[6].update(shots=14, ball_observation_coverage=0.86)
    tied_rallies[7].update(shots=4)
    tied = with_rallies(real, tied_rallies)

    no_rallies = with_rallies(real, [])

    zero_shot = deepcopy(real["rallies"][0])
    zero_shot.update(shots=0, crossing_times_s=[])
    zero_shot_rally = with_rallies(real, [zero_shot])

    # No close calls: the first landing projected out is the one to review.
    out_only = deepcopy(real)
    for bounce in out_only["in_out_calls"]:
        bounce["quality_flags"] = ["heuristic_bounce"]

    # Every landing inside and no valid speed samples: the first landing, and no speed.
    inside_no_speed = deepcopy(out_only)
    for bounce in inside_no_speed["in_out_calls"]:
        bounce["call"] = "IN"
    inside_no_speed["quality"].update(valid_speed_coverage=0.0, valid_speed_duration_s=0.0)

    return [
        ("no-ball-evidence", no_ball),
        ("limited-evidence", limited),
        ("sparse-rallies", sparse),
        ("tied-rallies", tied),
        ("no-rallies", no_rallies),
        ("zero-crossing-rally", zero_shot_rally),
        ("landings-out-no-close-calls", out_only),
        ("landings-inside-no-speed", inside_no_speed),
    ]


def swift_report(report):
    """The report as the Swift port writes it: no schema version or session id (the app keys
    a game's plan by the game), and evidence values as text."""
    report = {
        key: value for key, value in report.items() if key not in ("schema_version", "session_id")
    }
    for insight in report["insights"]:
        for item in insight["evidence"]:
            item["value"] = str(item["value"])
    return report


def coach_case(name, stats, *, synthetic=False, stats_fixture=None):
    coached = {**deepcopy(stats), "model": PHONE_MODEL}
    if synthetic:
        coached["synthetic"] = True
    else:
        coached.pop("synthetic", None)
    case = {"name": name, "synthetic": synthetic}
    if stats_fixture:
        case["stats_fixture"] = stats_fixture
    else:
        case["stats"] = stats
    case["reports"] = {}
    case["answers"] = {}
    for focus in FOCUSES:
        report = build_report(coached, focus)
        case["reports"][focus] = swift_report(report)
        case["answers"][focus] = [
            {"question": question, **swift_answer(local_answer(report, question))}
            for question in QUESTIONS
        ]
    return case


def swift_answer(answer):
    return {"answer": answer["answer"], "evidence_ids": answer["evidence_ids"]}


def build_fixture():
    sample = json.loads(SAMPLE.read_text())
    cases = [coach_case("sample-game", sample, synthetic=True)]
    for file_name in STATS_FIXTURES:
        stats = json.loads((FIXTURES / file_name).read_text())["expected"]["stats"]
        cases.append(coach_case(Path(file_name).stem, stats, stats_fixture=file_name))
    cases += [coach_case(name, stats) for name, stats in variants(sample)]
    return {"questions": list(QUESTIONS), "cases": cases}


def encode(fixture):
    return json.dumps(fixture, ensure_ascii=False, separators=(",", ":"), allow_nan=False) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--output", type=Path, default=OUTPUT, help="fixture JSON path")
    args = parser.parse_args()
    fixture = build_fixture()
    args.output.write_text(encode(fixture))
    print(f"{len(fixture['cases'])} games, {args.output.stat().st_size:,} bytes: {args.output}")


if __name__ == "__main__":
    main()

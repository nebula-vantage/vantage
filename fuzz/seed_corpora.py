"""Writes the fuzz targets' seed corpora into a directory (ClusterFuzzLite's $OUT):
<target>_seed_corpus.zip, the inputs each fuzzer starts from before it mutates them.

    python3 fuzz/seed_corpora.py OUT_DIR
"""

import json
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
QUESTIONS = ["How was my placement?", "What should I practice?", "Did I get to the kitchen?", ""]
FILE_NAMES = [
    "IMG_4021",
    "PXL_20261129_000500123",
    "Screen Recording 2026-11-28 at 7.05.12 PM",
    "WhatsApp Video 2026-11-26 at 07.30.15",
    "clip__",
    "untitled_3_",
    "Clipper Cup",
    "tuesday-league-final",
    "Mixed   doubles__semis",
    "indoor_doubles_fwuks_0500_long_mid_baseline",
]


COACH_ANSWERS = [
    {
        "answer": "Move up to the kitchen line together after the return.",
        "moment_ids": ["m01", "t-000300"],
        "time_s": [12.5, 30],
        "follow_ups": ["Why does it matter?"],
    },
    {
        "headline": "Get both partners to the kitchen line together.",
        "summary": "The far team holds the line; the near-right player stays back.",
        "players": [{"label": "Near-left player", "side": "near", "description": "Yellow top."}],
        "strengths": [{"title": "Steady returns", "detail": "Deep.", "moment_ids": ["m02"]}],
        "improvements": [
            {
                "title": "Close in after the return",
                "priority": "high",
                "observation": "Stays at the baseline.",
                "drill": {"name": "Split step", "instructions": "Return, move.", "target": "10"},
                "moment_ids": ["m01"],
                "time_s": [5.25],
            }
        ],
        "moment_notes": [{"moment_id": "m01", "note": "Back at the baseline."}],
        "next_focus": "Transition zone.",
        "limitations": "Stills only.",
    },
    # JSON allows integers of any length: a few more digits make this too large for a float.
    {"answer": "Watch the far serve.", "moment_ids": ["m02"], "time_s": [10**305]},
]


def main(out: Path) -> None:
    stats = (ROOT / "pipeline/vantage/web/demo-stats.json").read_bytes()
    with zipfile.ZipFile(out / "coaching_fuzzer_seed_corpus.zip", "w") as corpus:
        for index, question in enumerate(QUESTIONS):
            corpus.writestr(f"sample-game-{index}", question.encode() + b"\n" + stats)
    with zipfile.ZipFile(out / "coach_answers_fuzzer_seed_corpus.zip", "w") as corpus:
        for index, answer in enumerate(COACH_ANSWERS):
            corpus.writestr(f"answer-{index}", json.dumps(answer))
    with zipfile.ZipFile(out / "game_names_fuzzer_seed_corpus.zip", "w") as corpus:
        for index, name in enumerate(FILE_NAMES):
            corpus.writestr(f"file-name-{index}", name.encode())


if __name__ == "__main__":
    main(Path(sys.argv[1]))

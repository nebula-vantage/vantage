"""Writes the fuzz targets' seed corpora into a directory (ClusterFuzzLite's $OUT):
<target>_seed_corpus.zip, the inputs each fuzzer starts from before it mutates them.

    python3 fuzz/seed_corpora.py OUT_DIR
"""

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


def main(out: Path) -> None:
    stats = (ROOT / "pipeline/vantage/web/demo-stats.json").read_bytes()
    with zipfile.ZipFile(out / "coaching_fuzzer_seed_corpus.zip", "w") as corpus:
        for index, question in enumerate(QUESTIONS):
            corpus.writestr(f"sample-game-{index}", question.encode() + b"\n" + stats)
    with zipfile.ZipFile(out / "game_names_fuzzer_seed_corpus.zip", "w") as corpus:
        for index, name in enumerate(FILE_NAMES):
            corpus.writestr(f"file-name-{index}", name.encode())


if __name__ == "__main__":
    main(Path(sys.argv[1]))

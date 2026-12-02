"""Score analyzer JSONL on the frozen source keyframes. Run from the repository root."""

import argparse
import hashlib
import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "ml"))
from labeling import best_raw_balls, evaluate, load_detections, tracked_balls  # noqa: E402


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("detections", type=Path, help="directory of <clip>.jsonl files")
    parser.add_argument("--source", type=Path, default=ROOT / "ml/external/eval/arnav-pickleball")
    args = parser.parse_args()
    manifest = json.loads(Path(__file__).with_name("frozen-manifest.json").read_text())
    totals = {
        kind: {"correct": 0, "missed": 0, "false_detection": 0} for kind in ("raw", "tracked")
    }
    report = {}
    for clip in manifest["clips"]:
        name = clip["clip"]
        video = args.source / "clips" / f"{name}.mp4"
        source = args.source / "labels" / f"{name}.json"
        if digest(video) != clip["video_sha256"] or digest(source) != clip["source_labels_sha256"]:
            raise ValueError(f"{name}: source differs from the frozen inputs")
        data = json.loads(source.read_text())
        labels = {int(i): lab for i, lab in data["frames"].items() if not lab.get("interpolated")}
        if sorted(labels) != clip["keyframe_ids"] or any(
            lab["ball"] is None for lab in labels.values()
        ):
            raise ValueError(f"{name}: source keyframes differ from the manifest")
        frames = load_detections(args.detections / f"{name}.jsonl")
        if len(frames) != clip["total_frames"]:
            raise ValueError(
                f"{name}: expected {clip['total_frames']} analyzer frames, got {len(frames)}"
            )
        for i, frame in enumerate(frames):
            if [frame["width"], frame["height"]] != clip["size"] or abs(
                frame["timeSeconds"] * clip["fps"] - i
            ) > 0.55:
                raise ValueError(f"{name}: unexpected frame size or timestamp at frame {i}")
        if any(
            a["timeSeconds"] >= b["timeSeconds"] for a, b in zip(frames, frames[1:], strict=False)
        ):
            raise ValueError(f"{name}: detection timestamps must increase strictly")
        radius = 0.01 * math.hypot(*clip["size"])
        report[name] = {}
        for kind, predictor in (("raw", best_raw_balls), ("tracked", tracked_balls)):
            row = evaluate(predictor(frames), labels, radius)
            if row["labeled"] != clip["keyframe_count"] or row["visible"] != row["labeled"]:
                raise ValueError(f"{name}: incomplete scored labels")
            report[name][kind] = row
            for key in totals[kind]:
                totals[kind][key] += row[key]

    for row in totals.values():
        row["recall"] = row["correct"] / (row["correct"] + row["missed"])
        row["precision"] = row["correct"] / (row["correct"] + row["false_detection"])
    print(json.dumps({"clips": report, "pooled": totals}, indent=2))


if __name__ == "__main__":
    main()

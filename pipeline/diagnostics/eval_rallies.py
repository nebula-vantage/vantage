"""Score the pipeline's rallies against hand-labeled rallies, replaying cached tracks.

Run the pipeline once on a clip, then edit the rally settings in CONFIG and rerun this.
It rebuilds the trajectory, bounces and rallies from tracks.jsonl and the saved
calibration, without inference or rendering, so each run takes seconds. Tracking settings
(model, detection, trackers) come from the run, so changing them in CONFIG, such as the
detector's device, doesn't stop a run from being scored.
"""

import argparse
import json
from copy import deepcopy
from pathlib import Path
from typing import Any

from vantage.ball_physics import build_trajectory, detect_bounces
from vantage.config import CONFIG
from vantage.court import load_calibration
from vantage.rallies.audio import video_hit_onsets
from vantage.stats import aggregate
from vantage.tracking_cache import load_cached_tracks

Interval = tuple[float, float]


TRACKING_KEYS = ("model", "detection", "tracker", "ball_tracker")


def with_run_tracking(config: dict, tracking: dict) -> dict:
    """The config with the tracking sections the run was made with.

    The tracks are already fixed, so settings like the detector's device can't change the
    score; only the analysis settings (trajectory, bounces, rallies) come from config.
    """
    merged = deepcopy(config)
    for key in TRACKING_KEYS:
        if key in tracking:
            merged[key] = deepcopy(tracking[key])
    return merged


def replay(run_dir: Path, config: dict) -> dict[str, Any]:
    """Recompute stats.json's statistics for a completed run with the given analysis config."""
    saved = json.loads((run_dir / "stats.json").read_text())
    video = saved["video"]
    width, height, fps = video["width"], video["height"], video["fps"]
    config = with_run_tracking(config, saved["tracking"])
    # The tracks' checksum is still verified against the run's stats.json.
    records = load_cached_tracks(
        run_dir, saved["source"], config, fps, width, height, tracking=saved["tracking"]
    )
    homography = load_calibration(run_dir, width, height, config)
    if homography is None:
        raise ValueError(f"No valid calibration in {run_dir}; run the pipeline on this clip first.")
    samples = build_trajectory(records, homography, width, height, config)
    bounces = detect_bounces(records, samples, homography, width, height, config)
    stats, _, _ = aggregate(records, samples, bounces, fps, width, height, config)
    return stats


def load_labels(path: Path, duration_s: float) -> list[Interval]:
    """Labeled rallies as ordered, non-overlapping (start, end) seconds inside the video."""
    data = json.loads(path.read_text())
    rallies = [(float(start), float(end)) for start, end in data["rallies"]]
    previous_end = 0.0
    for start, end in rallies:
        # A label may end on the last frame, which rounding can put just past the duration.
        if not previous_end <= start < end <= duration_s + 0.05:
            raise ValueError(
                f"{path}: rallies must be ordered, non-overlapping and inside the video."
            )
        previous_end = end
    return rallies


def overlap(a: Interval, b: Interval) -> float:
    return max(0.0, min(a[1], b[1]) - max(a[0], b[0]))


def score(
    predicted: list[Interval], labels: list[Interval], duration_s: float, keep_fraction: float
) -> dict[str, Any]:
    """Compare predicted rally intervals with labeled ones.

    Predicted intervals are assumed not to overlap each other, as the pipeline's rallies don't.
    """
    play_s = sum(end - start for start, end in labels)
    predicted_s = sum(end - start for start, end in predicted)
    play_kept_s = sum(overlap(p, label) for p in predicted for label in labels)
    per_rally = []
    for label in labels:
        matches = [p for p in predicted if overlap(p, label)]
        per_rally.append(
            {
                "start_s": label[0],
                "end_s": label[1],
                "kept_fraction": sum(overlap(p, label) for p in matches) / (label[1] - label[0]),
                "predicted_rallies": len(matches),
            }
        )
    return {
        "labeled_rallies": len(labels),
        "rallies_found": sum(r["predicted_rallies"] > 0 for r in per_rally),
        "rallies_kept": sum(r["kept_fraction"] >= keep_fraction for r in per_rally),
        "predicted_rallies": len(predicted),
        "predicted_without_label": sum(
            not any(overlap(p, label) for label in labels) for p in predicted
        ),
        "play_s": play_s,
        "play_lost_s": play_s - play_kept_s,
        "downtime_s": duration_s - play_s,
        "downtime_kept_s": predicted_s - play_kept_s,
        "per_rally": per_rally,
    }


def onset_report(onsets: list[float], labels: list[Interval], duration_s: float) -> dict[str, Any]:
    """How densely hit onsets fall inside labeled rallies versus downtime."""
    play_s = sum(end - start for start, end in labels)
    downtime_s = duration_s - play_s
    in_play = sum(any(start <= t <= end for start, end in labels) for t in onsets)
    return {
        "onsets": len(onsets),
        "play_rate_s": in_play / play_s if play_s else 0.0,
        "downtime_rate_s": (len(onsets) - in_play) / downtime_s if downtime_s else 0.0,
        "per_rally": [sum(start <= t <= end for t in onsets) for start, end in labels],
    }


def print_onsets(run_dir: Path, labels: list[Interval], duration_s: float) -> None:
    # The video the run analyzed: prepared.mp4 for phone recordings, which keeps the sound.
    video = Path(json.loads((run_dir / "stats.json").read_text())["input"])
    onsets = video_hit_onsets(video, CONFIG)
    if onsets is None:
        print(f"Audio hit onsets: {video} has no audio track")
        return
    report = onset_report(onsets, labels, duration_s)
    print(
        f"Audio hit onsets: {report['onsets']} "
        f"({report['play_rate_s']:.2f}/s in labeled play, "
        f"{report['downtime_rate_s']:.2f}/s in downtime)"
    )
    for (start, end), count in zip(labels, report["per_rally"], strict=True):
        print(f"  labeled   {start:7.1f}-{end:7.1f} s  {count} onsets")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_dir", type=Path, help="The pipeline's --output-dir for the clip")
    parser.add_argument("labels", type=Path, help="ml/labels/rallies/<clip>.json")
    parser.add_argument(
        "--keep-fraction",
        type=float,
        default=0.9,
        help="Share of a labeled rally that must be predicted to count it as kept",
    )
    parser.add_argument(
        "--onsets",
        action="store_true",
        help="Also report paddle-hit sounds (CONFIG['audio']) in labeled play versus downtime",
    )
    args = parser.parse_args()
    stats = replay(args.run_dir, CONFIG)
    duration = stats["video"]["duration_s"]
    predicted = [(r["start_s"], r["end_s"]) for r in stats["rallies"]]
    labels = load_labels(args.labels, duration)
    report = score(predicted, labels, duration, args.keep_fraction)
    labeled = report["labeled_rallies"]
    print(f"Rallies found:  {report['rallies_found']}/{labeled}")
    print(f"Rallies kept (>= {args.keep_fraction:.0%}): {report['rallies_kept']}/{labeled}")
    print(f"Play lost:      {report['play_lost_s']:6.1f} s of {report['play_s']:.1f} s")
    print(f"Downtime kept:  {report['downtime_kept_s']:6.1f} s of {report['downtime_s']:.1f} s")
    print(
        f"Predicted rallies: {report['predicted_rallies']} "
        f"({report['predicted_without_label']} with no labeled rally)"
    )
    for rally in report["per_rally"]:
        print(
            f"  labeled   {rally['start_s']:7.1f}-{rally['end_s']:7.1f} s  "
            f"kept {rally['kept_fraction']:4.0%}  in {rally['predicted_rallies']} predicted"
        )
    for start, end in predicted:
        print(f"  predicted {start:7.1f}-{end:7.1f} s")
    if args.onsets:
        print_onsets(args.run_dir, labels, duration)


if __name__ == "__main__":
    main()

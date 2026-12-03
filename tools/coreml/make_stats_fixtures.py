"""Generate Swift match-stat parity cases from real tracker inputs and synthetic play.

Run: uv run python tools/coreml/make_stats_fixtures.py
Calibration on real inputs is arbitrary: these test implementation parity, not accuracy.
Display-only coasting is disabled, as in the Swift statistics engine.
"""

import copy
import json
import math
from pathlib import Path

from vantage.ball_physics import build_trajectory, detect_bounces
from vantage.ball_tracker import BallTracker
from vantage.config import CONFIG
from vantage.court import compute_homography
from vantage.records import Detection, FrameRecord
from vantage.stats import aggregate

FOLDER = Path("ios/VantageKit/Tests/VantageKitTests/Fixtures")


def make_case(name, frames, width, height):
    config = copy.deepcopy(CONFIG)
    config["trajectory"]["coast_s"] = 0
    corners = [[width * x, height * y] for x, y in [(0.1, 0.9), (0.9, 0.9), (0.9, 0.1), (0.1, 0.1)]]
    h = compute_homography(corners, width, height, config)
    tracker = BallTracker(config, width, height)
    records = []
    for i, frame in enumerate(frames):
        detections = [
            Detection(tuple(d["box"]), d["confidence"], None, d["classID"])
            for d in frame["detections"]
        ]
        ball = tracker.select([d for d in detections if d.class_id == 32], frame["timeSeconds"])
        records.append(
            FrameRecord(
                i,
                frame["timeSeconds"],
                ball=ball,
                paddles=[d for d in detections if d.class_id == 38],
            )
        )
    times = [r.time_s for r in records]
    gaps = sorted(b - a for a, b in zip(times, times[1:], strict=False))
    interval = gaps[len(gaps) // 2] if gaps else 1 / 30
    fps = len(times) / (times[-1] - times[0] + interval)
    samples = build_trajectory(records, h, width, height, config)
    bounces = detect_bounces(records, samples, h, width, height, config)
    stats, _, _ = aggregate(records, samples, bounces, fps, width, height, config)
    # Swift does not yet track players; these fixtures focus on ball-derived measurements.
    stats["motion"] = {
        "measurement_type": "partial_per_track_footpoint_distance",
        "player_tracks": [],
    }
    return {
        "name": name,
        "frames": frames,
        "calibration": {"width": width, "height": height, "corners": corners},
        "expected": stats,
    }


def main():
    cases = []
    for path in sorted(FOLDER.glob("tracker-*.json")):
        source = json.loads(path.read_text())
        w, h = int(source["width"]), int(source["height"])
        frames = [
            {
                "timeSeconds": f["t"],
                "width": w,
                "height": h,
                "inferenceMilliseconds": 0,
                "detections": [
                    {"classID": 32, "confidence": c[4], "box": c[:4]} for c in f["candidates"]
                ],
            }
            for f in source["frames"]
        ]
        cases.append(make_case(source["name"], frames, w, h))
    # Repeated observed net crossings and raw image-y hinge turns (bounce candidates).
    for name in ["synthetic-play", "synthetic-gaps", "synthetic-paddle"]:
        frames = []
        for i in range(240):
            t = i / 60
            phase = (t % 1.6) / 1.6
            y = 250 + 500 * (1 - abs(2 * phase - 1))
            x = 400 + 20 * math.sin(t)
            detections = [{"classID": 32, "confidence": 0.95, "box": [x - 4, y - 4, x + 4, y + 4]}]
            if name == "synthetic-gaps" and (35 <= i <= 38 or 80 <= i <= 210):
                detections = []
            if name == "synthetic-paddle":
                detections.append(
                    {"classID": 38, "confidence": 0.95, "box": [x - 10, y - 10, x + 10, y + 10]}
                )
            frames.append(
                {
                    "timeSeconds": t,
                    "width": 1000,
                    "height": 1000,
                    "inferenceMilliseconds": 0,
                    "detections": detections,
                }
            )
        cases.append(make_case(name, frames, 1000, 1000))
    (FOLDER / "match-stats.json").write_text(
        json.dumps(cases, separators=(",", ":"), allow_nan=False) + "\n"
    )
    for case in cases:
        s = case["expected"]
        print(
            case["name"],
            "shots",
            s["shot_count"],
            "rallies",
            s["rally_count"],
            "bounces",
            s["bounce_candidate_count"],
        )
    assert cases[-3]["expected"]["shot_count"] > 0
    assert cases[-3]["expected"]["bounce_candidate_count"] > 0
    assert cases[-1]["expected"]["bounce_candidate_count"] == 0


if __name__ == "__main__":
    main()

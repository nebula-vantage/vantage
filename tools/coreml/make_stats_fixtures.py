"""Generate post-game statistics parity fixtures for the Swift port (VantageKit tests).

Feeds an on-device detections.jsonl (written by the iPhone app or `vantage-analyze`) and the
four court corners through the desktop pipeline the way the phone's `GameStats.compute` does:
the desktop BallTracker picks the ball from the raw candidates, paddles at or above
detection.paddle_confidence can suppress bounces, and players are the people at or above
detection.player_confidence who stand near the court (the phone has no player tracker, so they
carry no track IDs). compute_homography, build_trajectory, detect_bounces and aggregate then
give the expected homography, per-frame trajectory, speeds, bounces, crossings, rallies and
stats. The Swift tests replay the same inputs and must reproduce them.

    uv run python tools/coreml/make_stats_fixtures.py \
        /tmp/vantage-stats-engine/outdoor_webcam.jsonl \
        ios/VantageKit/Tests/VantageKitTests/Fixtures/stats-outdoor-webcam.json \
        --corners 435,712 1482,712 1244,323 676,324
"""

import argparse
import json
import math
from copy import deepcopy
from pathlib import Path

from make_tracker_fixtures import swift_config as tracker_config
from vantage.ball_physics import build_trajectory, detect_bounces
from vantage.ball_tracker import BallTracker
from vantage.config import CONFIG
from vantage.court import compute_homography, project, stands_near_court
from vantage.motion_stream import MotionStream
from vantage.records import Detection, FrameRecord
from vantage.stats import aggregate, speed_series

# detections.jsonl class IDs (VantageKit DetectionClass, COCO numbering).
PLAYER, BALL, PADDLE = 0, 32, 38
# Inputs are kept compact. Ball candidates are all kept. Paddles and people this far below their
# confidence threshold, paddles this many bounce radii from a ball candidate, and people
# standing this far beyond the player margins stay in, so the Swift filters are exercised;
# anything further out can't change the statistics. People are kept on every third frame only
# (other frames list none), so the fixture's player counts cover those frames.
CONFIDENCE_SLACK = 0.05
PADDLE_SLACK_RADII = 2.0
PLAYER_SLACK_M = 1.0
PLAYER_FRAME_STRIDE = 3
SOURCES = {"observed": "o", "interpolated": "i", "coasted": "c"}
# The phone's fps estimate when timestamps can't give one (a single frame).
FALLBACK_FPS = 30.0


def phone_config():
    """config.py as the phone uses it. The phone runs the trained pickleball model
    (VantageDetector, exported from pickleball-v1), as web uploads do
    (coaching_jobs._pipeline_config), so its stats carry the trained model's warnings."""
    config = deepcopy(CONFIG)
    config["model"] = {
        "path": "pickleball-v1.pt",
        "classes": {"player": 0, "ball": 1, "paddle": 2},
    }
    return config


def swift_config(config):
    """Python settings under the Swift StatsConfig property names."""
    d, c, t = config["detection"], config["court"], config["trajectory"]
    b, s, r = config["bounce"], config["stats"], config["replay"]
    return {
        "playerConfidence": d["player_confidence"],
        "paddleConfidence": d["paddle_confidence"],
        "courtWidthM": c["width_m"],
        "courtLengthM": c["length_m"],
        "minCourtAreaFraction": c["min_area_fraction"],
        "cornerMarginFraction": c["corner_margin_fraction"],
        "lineToleranceM": c["line_tolerance_m"],
        "projectionEpsilon": c["projection_epsilon"],
        "boundaryEpsilonM": c["boundary_epsilon_m"],
        "coastSeconds": t["coast_s"],
        "smoothWindowSeconds": t["smooth_window_s"],
        "smoothDegree": t["smooth_degree"],
        "maxProjectedSpeedKmh": t["max_projected_speed_kmh"],
        "bounceMaxOutsideCourtM": b["max_outside_court_m"],
        "bounceFitHalfWindowSeconds": b["fit_half_window_s"],
        "bounceMinSideObservations": b["min_side_observations"],
        "bounceMinVerticalVelocityHeightsPerSecond": b["min_vertical_velocity_heights_s"],
        "bounceMinFitImprovement": b["min_fit_improvement"],
        "bounceMinSingleRMSEHeight": b["min_single_rmse_height"],
        "bounceCooldownSeconds": b["cooldown_s"],
        "bouncePaddleRadiusDiagonals": b["paddle_radius_diagonals"],
        "netDeadbandM": s["net_deadband_m"],
        "crossingSupportSeconds": s["crossing_support_s"],
        "crossingCooldownSeconds": s["crossing_cooldown_s"],
        "rallyGapSeconds": s["rally_gap_s"],
        "inactiveSpeedKmh": s["inactive_speed_kmh"],
        "speedSmoothWindowSeconds": s["speed_smooth_window_s"],
        "lowCoverageFraction": s["low_coverage_fraction"],
        "playerSideMarginM": r["player_side_margin_m"],
        "playerEndMarginM": r["player_end_margin_m"],
        "schemaVersion": config["runtime"]["schema_version"],
        # Ball tracking and the interpolation gate; phone_config leaves these at config.py's.
        "tracker": tracker_config(),
    }


def estimated_fps(times):
    """The phone's estimate: frame intervals over the timestamp span."""
    if len(times) < 2 or not times[-1] > times[0]:
        return FALLBACK_FPS
    return (len(times) - 1) / (times[-1] - times[0])


def valid(row):
    """The desktop detector's check (detector.py): finite, with a positive width and height."""
    return all(math.isfinite(v) for v in row) and row[2] > row[0] and row[3] > row[1]


def could_stand_near_court(row, homography, config):
    x1, _, x2, y2 = row[:4]
    ground = project(((x1 + x2) / 2, y2), homography, config["court"]["projection_epsilon"])
    if ground is None:
        return False
    side = config["replay"]["player_side_margin_m"] + PLAYER_SLACK_M
    end = config["replay"]["player_end_margin_m"] + PLAYER_SLACK_M
    return (
        -side <= ground[0] <= config["court"]["width_m"] + side
        and -end <= ground[1] <= config["court"]["length_m"] + end
    )


def frame_inputs(index, frame, homography, width, height, config):
    """One frame's compact inputs: [time, balls, paddles, players], where each detection is
    [x1, y1, x2, y2, confidence] in detector order."""
    d = config["detection"]
    detections = [(det["classID"], [*det["box"], det["confidence"]]) for det in frame["detections"]]
    balls = [values for class_id, values in detections if class_id == BALL]
    reach = (
        PADDLE_SLACK_RADII * config["bounce"]["paddle_radius_diagonals"] * math.hypot(width, height)
    )

    def center(values):
        return ((values[0] + values[2]) / 2, (values[1] + values[3]) / 2)

    paddles = [
        values
        for class_id, values in detections
        if class_id == PADDLE
        and values[4] >= d["paddle_confidence"] - CONFIDENCE_SLACK
        and any(math.dist(center(values), center(ball)) <= reach for ball in balls)
    ]
    players = [
        values
        for class_id, values in detections
        if class_id == PLAYER
        and index % PLAYER_FRAME_STRIDE == 0
        and values[4] >= d["player_confidence"] - CONFIDENCE_SLACK
        and could_stand_near_court(values, homography, config)
    ]
    return [frame["timeSeconds"], balls, paddles, players]


def build_records(inputs, width, height, homography, config):
    """FrameRecords as the phone builds them from its saved detections."""
    d = config["detection"]
    tracker = BallTracker(config, width, height)
    records = []
    for index, (time_s, balls, paddles, players) in enumerate(inputs):
        try:
            ball = tracker.select(
                [Detection(tuple(b[:4]), b[4], None, BALL) for b in balls], time_s
            )
        except ValueError:
            # Non-increasing timestamps: no ball for that frame, as on the phone.
            ball = None
        records.append(
            FrameRecord(
                index,
                time_s,
                players=[
                    Detection(tuple(p[:4]), p[4], None, PLAYER)
                    for p in players
                    if valid(p)
                    and p[4] >= d["player_confidence"]
                    and stands_near_court(p[:4], homography, config)
                ],
                ball=ball,
                paddles=[
                    Detection(tuple(p[:4]), p[4], None, PADDLE)
                    for p in paddles
                    if valid(p) and p[4] >= d["paddle_confidence"]
                ],
            )
        )
    return records


def sample_row(sample):
    """[source, segment, track, pixel x, pixel y, court x, court y]; no court is null."""
    if sample is None:
        return None
    court = [None, None] if sample.court is None else list(sample.court)
    return [
        SOURCES[sample.source],
        sample.segment_id,
        sample.track_id,
        *sample.pixel,
        *court,
    ]


def build_fixture(frames, corners, name):
    frames = sorted(frames, key=lambda f: f["timeSeconds"])
    width, height = int(frames[0]["width"]), int(frames[0]["height"])
    config = phone_config()
    homography = compute_homography(corners, width, height, config)
    inputs = [
        frame_inputs(index, frame, homography, width, height, config)
        for index, frame in enumerate(frames)
    ]
    records = build_records(inputs, width, height, homography, config)
    fps = estimated_fps([frame[0] for frame in inputs])
    samples = build_trajectory(records, homography, width, height, config)
    bounces = detect_bounces(records, samples, homography, width, height, config)
    # Every candidate, before the cooldown keeps the strongest of neighbouring ones.
    no_cooldown = deepcopy(config)
    no_cooldown["bounce"]["cooldown_s"] = 0.0
    candidates = detect_bounces(records, samples, homography, width, height, no_cooldown)
    stats, _, _ = aggregate(records, samples, bounces, fps, width, height, config)
    speeds, durations = speed_series(samples, config)
    motion = MotionStream(homography, width, height, fps, config)
    for record in records:
        motion.update(record)
    summary = motion.summary()
    stats["motion"] = {key: summary[key] for key in ("measurement_type", "player_tracks")}
    return {
        "name": name,
        "config": swift_config(config),
        "width": width,
        "height": height,
        "fps": fps,
        "corners": [list(corner) for corner in corners],
        "summary": {
            "frames": len(records),
            "observed": stats["quality"]["observed_frames"],
            "interpolated": stats["quality"]["interpolated_frames"],
            "coasted": stats["quality"]["coasted_frames"],
            "bounce_candidates": len(candidates),
            "bounces": stats["bounce_candidate_count"],
            "crossings": stats["shot_count"],
            "rallies": stats["rally_count"],
            "shots_per_rally": stats["shots_per_rally"],
            "avg_ball_speed_kmh": stats["avg_ball_speed_kmh"],
        },
        "frames": inputs,
        "expected": {
            "homography": homography.tolist(),
            "trajectory": [sample_row(sample) for sample in samples],
            # [frame index, fit improvement] of every bounce candidate, cooldown aside.
            "bounce_candidates": [[c.frame_index, c.fit_improvement] for c in candidates],
            # [frame index, median-filtered speed in km/h, valid duration in s] where measured.
            "speeds": [
                [index, speed, durations[index]]
                for index, speed in enumerate(speeds)
                if speed is not None
            ],
            "stats": stats,
        },
    }


def corner(text):
    x, y = (float(value) for value in text.split(","))
    return [x, y]


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument(
        "detections", type=Path, help="detections.jsonl from the app or vantage-analyze"
    )
    parser.add_argument("output", type=Path, help="fixture JSON path")
    parser.add_argument(
        "--corners",
        type=corner,
        nargs=4,
        required=True,
        metavar="X,Y",
        help="outer court corners in pixels: near-left, near-right, far-right, far-left",
    )
    parser.add_argument("--name", help="fixture name (default: the output file's stem)")
    args = parser.parse_args()
    frames = [json.loads(line) for line in args.detections.read_text().splitlines() if line.strip()]
    fixture = build_fixture(frames, args.corners, args.name or args.output.stem)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(fixture, separators=(",", ":"), allow_nan=False) + "\n")
    print(json.dumps(fixture["summary"]))


if __name__ == "__main__":
    main()

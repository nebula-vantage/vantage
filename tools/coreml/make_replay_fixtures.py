"""Generate 3-D replay parity fixtures for the Swift port (VantageKit tests).

Builds the estimated 3-D replay of an on-device detections.jsonl (written by the iPhone app or
`vantage-analyze`) with the four court corners from exactly what the phone's
`ReplayBuilder.build` reads. The stats are the ones `GameStats.compute` makes, built as
make_stats_fixtures builds them (the desktop BallTracker picks the ball from the raw candidates,
then build_trajectory, detect_bounces and aggregate). The tracks.jsonl rows are built the phone's
way: each frame's time, the tracker's ball, and every valid person at or above
detection.player_confidence, without a track ID (the phone has no player tracker). replay.py's
build_replay then reads them from a temporary run directory without an events.jsonl, as the phone
has none, so its bounces come from the stats' in_out_calls and there are no hits. The Swift tests
rebuild the replay from the same inputs and must reproduce it.

People are kept on every frame (the stats fixtures keep them on every third, which would leave
the replay's player slots empty). A long clip can be cut to a stretch of its frames with
`--frames START:STOP` to keep the fixture small; that stretch is then the whole game for both.

The fixtures, from the stats fixtures' clips analyzed with `vantage-analyze` (run in
ios/VantageKit: `swift run -c release vantage-analyze <model.mlpackage> <clip> <jsonl>`, with
artifacts/pickleball-v1-1280/VantageDetector.mlpackage and the clips in
ml/external/eval/arnav-pickleball/clips) and a portrait game analyzed by the app (its run
folder's detections.jsonl, with the corners from its calibration.json):

    uv run python tools/coreml/make_replay_fixtures.py \
        /tmp/vantage-replay-helper/outdoor_webcam.jsonl \
        ios/VantageKit/Tests/VantageKitTests/Fixtures/replay-outdoor-webcam.json \
        --corners 435,712 1482,712 1244,323 676,324
    uv run python tools/coreml/make_replay_fixtures.py \
        /tmp/vantage-replay-helper/indoor_doubles.jsonl \
        ios/VantageKit/Tests/VantageKitTests/Fixtures/replay-indoor-doubles.json \
        --corners 43,914 1904,905 1148,526 766,526
    uv run python tools/coreml/make_replay_fixtures.py \
        /tmp/vantage-replay-helper/portrait.jsonl \
        ios/VantageKit/Tests/VantageKitTests/Fixtures/replay-portrait.json \
        --corners 712.9302325581394,1485.395348837209 712.9302325581394,448 \
        322.9767441860464,686.1395348837209 324.4651162790697,1254.6976744186045
"""

import argparse
import json
import tempfile
from pathlib import Path

from make_stats_fixtures import (
    CONFIDENCE_SLACK,
    PLAYER,
    build_records,
    corner,
    could_stand_near_court,
    estimated_fps,
    frame_inputs,
    phone_config,
    valid,
)
from vantage.ball_physics import build_trajectory, detect_bounces
from vantage.court import compute_homography
from vantage.replay import build_replay
from vantage.stats import aggregate


def swift_config(config):
    """Python settings under the Swift ReplayConfig property names."""
    c, r = config["court"], config["replay"]
    return {
        "courtWidthM": c["width_m"],
        "courtLengthM": c["length_m"],
        "kitchenDepthM": config["heatmap"]["kitchen_depth_m"],
        "sampleRateHz": r["sample_rate_hz"],
        "gravityMS2": r["gravity_m_s2"],
        "netPostHeightM": r["net_post_height_m"],
        "netCenterHeightM": r["net_center_height_m"],
        "focalRangeWidths": list(r["focal_range_widths"]),
        "defaultFocalWidths": r["default_focal_widths"],
        "minPerspectiveRatio": r["min_perspective_ratio"],
        "minCameraHeightM": r["min_camera_height_m"],
        "playerSideMarginM": r["player_side_margin_m"],
        "playerEndMarginM": r["player_end_margin_m"],
        "playersPerSide": r["players_per_side"],
        "playerContinuityBonusM": r["player_continuity_bonus_m"],
        "playerMaxSpeedMS": r["player_max_speed_m_s"],
        "playerJumpSlackM": r["player_jump_slack_m"],
        "playerReacquireS": r["player_reacquire_s"],
        "playerMinFragmentS": r["player_min_fragment_s"],
        "playerGapFillS": r["player_gap_fill_s"],
        "playerFootJitterHeights": r["player_foot_jitter_heights"],
        "playerAccelMS2": r["player_accel_m_s2"],
        "playerGateSigmas": r["player_gate_sigmas"],
        "playerGateResetS": r["player_gate_reset_s"],
        "playerMinCoverage": r["player_min_coverage"],
        "playerHeightRangeM": list(r["player_height_range_m"]),
        "ballMaxGapS": r["ball_max_gap_s"],
        "ballMinObservations": r["ball_min_observations"],
        "ballFitMinObservations": r["ball_fit_min_observations"],
        "ballFitMinSpanS": r["ball_fit_min_span_s"],
        "ballPixelSigmaDiagonals": r["ball_pixel_sigma_diagonals"],
        "ballPointToleranceDiagonals": r["ball_point_tolerance_diagonals"],
        "ballFittedRMSDiagonals": r["ball_fitted_rms_diagonals"],
        "ballBreakRunS": r["ball_break_run_s"],
        "ballHeightPriorM": r["ball_height_prior_m"],
        "ballHeightPriorSigmaM": r["ball_height_prior_sigma_m"],
        "ballFallbackSigmaM": r["ball_fallback_sigma_m"],
        "bounceAnchorSigmaM": r["bounce_anchor_sigma_m"],
        "bounceAnchorReachS": r["bounce_anchor_reach_s"],
        "ballGroundToleranceM": r["ball_ground_tolerance_m"],
        "ballMaxHeightM": r["ball_max_height_m"],
        "ballMaxSpeedMS": r["ball_max_speed_m_s"],
        "ballEstimatedMaxSpeedMS": r["ball_estimated_max_speed_m_s"],
        "ballCourtMarginM": r["ball_court_margin_m"],
        "bridgeMaxGapS": r["bridge_max_gap_s"],
    }


def fixture_frame(frame, homography, width, height, config):
    """One frame's compact inputs, [time, balls, paddles, players] like make_stats_fixtures',
    with the frame's people whatever its index: the replay follows players frame by frame."""
    time_s, balls, paddles, _ = frame_inputs(0, frame, homography, width, height, config)
    floor = config["detection"]["player_confidence"] - CONFIDENCE_SLACK
    people = [[*d["box"], d["confidence"]] for d in frame["detections"] if d["classID"] == PLAYER]
    players = [
        values
        for values in people
        if values[4] >= floor and could_stand_near_court(values, homography, config)
    ]
    return [time_s, balls, paddles, players]


def track_rows(inputs, records, config):
    """tracks.jsonl rows as `ReplayBuilder` reads a DetectionTimeline: each frame's time, valid
    people at or above detection.player_confidence (no track IDs) and the tracked ball."""
    threshold = config["detection"]["player_confidence"]
    return [
        {
            "time_s": time_s,
            "players": [
                {"box": p[:4], "track_id": None, "confidence": p[4]}
                for p in players
                if valid(p) and p[4] >= threshold
            ],
            "ball": None if record.ball is None else {"box": list(record.ball.box)},
        }
        for (time_s, _, _, players), record in zip(inputs, records, strict=True)
    ]


def build_fixture(frames, corners, name):
    frames = sorted(frames, key=lambda f: f["timeSeconds"])
    width, height = int(frames[0]["width"]), int(frames[0]["height"])
    config = phone_config()
    homography = compute_homography(corners, width, height, config)
    inputs = [fixture_frame(frame, homography, width, height, config) for frame in frames]
    records = build_records(inputs, width, height, homography, config)
    fps = estimated_fps([row[0] for row in inputs])
    samples = build_trajectory(records, homography, width, height, config)
    bounces = detect_bounces(records, samples, homography, width, height, config)
    stats, _, _ = aggregate(records, samples, bounces, fps, width, height, config)
    with tempfile.TemporaryDirectory() as temp:
        run = Path(temp)
        (run / "stats.json").write_text(json.dumps(stats))
        calibration = {"width": width, "height": height, "corners": corners}
        (run / "calibration.json").write_text(json.dumps(calibration))
        rows = track_rows(inputs, records, config)
        (run / "tracks.jsonl").write_text("".join(json.dumps(row) + "\n" for row in rows))
        replay = build_replay(run, config)
    pieces = replay["ball"]
    return {
        "name": name,
        "config": swift_config(config),
        "width": width,
        "height": height,
        "fps": fps,
        "corners": [list(c) for c in corners],
        "summary": {
            "frames": len(frames),
            "ball_observations": sum(row["ball"] is not None for row in rows),
            "players": [p["label"] for p in replay["players"]],
            "pieces": {
                quality: sum(p["quality"] == quality for p in pieces)
                for quality in ("fitted", "approximate", "bridged")
            },
            "bounces": sum(e["type"] == "bounce" for e in replay["events"]),
            "crossings": sum(e["type"] == "net_crossing" for e in replay["events"]),
            "rallies": len(replay["rallies"]),
            "focal_estimated": replay["camera"]["focal_estimated"],
        },
        "frames": inputs,
        "expected": replay,
    }


def frame_range(text):
    start, stop = (int(value) if value else None for value in text.split(":"))
    return slice(start, stop)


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
    parser.add_argument(
        "--frames",
        type=frame_range,
        default=slice(None),
        metavar="START:STOP",
        help="the frames (in time order) that make the game, like a Python slice (default: all)",
    )
    parser.add_argument("--name", help="fixture name (default: the output file's stem)")
    args = parser.parse_args()
    frames = [json.loads(line) for line in args.detections.read_text().splitlines() if line.strip()]
    frames = sorted(frames, key=lambda f: f["timeSeconds"])[args.frames]
    fixture = build_fixture(frames, args.corners, args.name or args.output.stem)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(fixture, separators=(",", ":"), allow_nan=False) + "\n")
    print(json.dumps(fixture["summary"]))


if __name__ == "__main__":
    main()

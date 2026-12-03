import Foundation
import XCTest
@testable import VantageKit

/// Speeds, crossings, rallies and the stats.json aggregate, ported from
/// pipeline/tests/test_stats.py, and `GameStats.compute` end to end.
final class StatsEngineTests: XCTestCase {
    /// An observed sample at `index / fps` on court point (x, y).
    static func sample(_ index: Int, x: Double = 3, y: Double = 5, fps: Double = 30, segment: Int = 0,
                       source: TrajectorySample.Source = .observed) -> TrajectorySample {
        TrajectorySample(frameIndex: index, time: Double(index) / fps, pixel: PixelPoint(x: x * 20, y: y * 20),
                         court: CourtPoint(x: x, y: y), source: source, segmentID: segment, trackID: 1)
    }

    static func aggregate(_ samples: [TrajectorySample?], bounces: [Bounce] = []) -> GameStats {
        StatsEngine.aggregate(records: samples.indices.map { BallPhysicsTests.record($0) }, samples: samples,
                              bounces: bounces, fps: 30, width: 640, height: 360, config: StatsConfig())
    }

    func testKnownSpeedAndNoSpeedAcrossAGap() throws {
        var samples: [TrajectorySample?] = (0..<30).map { Self.sample($0, x: Double($0) / 30) }
        let (speeds, durations) = StatsEngine.speedSeries(samples, config: StatsConfig())
        XCTAssertNil(speeds[0])
        for speed in speeds.dropFirst() { XCTAssertEqual(try XCTUnwrap(speed), 3.6, accuracy: 1e-8) }
        XCTAssertEqual(durations[1], 1.0 / 30, accuracy: 1e-12)
        samples[10] = nil
        let (gapped, _) = StatsEngine.speedSeries(samples, config: StatsConfig())
        XCTAssertNil(gapped[10])
        XCTAssertNil(gapped[11])
        XCTAssertEqual(try XCTUnwrap(Self.aggregate(samples).avgBallSpeedKmh), 3.6, accuracy: 1e-9)
    }

    func testProjectionSpikesAreNotSpeeds() {
        // 0.2 m in 1/30 s is 21.6 km/h; 2 m is 216 km/h, over the 180 km/h limit.
        let samples: [TrajectorySample?] = [Self.sample(0, x: 1), Self.sample(1, x: 1.2), Self.sample(2, x: 3.2)]
        let (speeds, _) = StatsEngine.speedSeries(samples, config: StatsConfig())
        XCTAssertNil(speeds[2])
        XCTAssertEqual(speeds[1] ?? 0, 21.6, accuracy: 1e-9)
    }

    func testSpeedsAreMedianFiltered() {
        // One fast step among slow ones is replaced by its neighbourhood's median.
        let xs = [0, 0.01, 0.02, 0.03, 0.5, 0.51, 0.52, 0.53]
        let samples: [TrajectorySample?] = xs.enumerated().map { Self.sample($0.offset, x: $0.element) }
        let (speeds, _) = StatsEngine.speedSeries(samples, config: StatsConfig())
        XCTAssertEqual(speeds[4] ?? 0, 1.08, accuracy: 1e-9)
    }

    func testCrossingDebounceAndMissingEvidence() {
        var samples: [TrajectorySample?] = (0..<40).map { Self.sample($0, y: 5 + Double($0) / 10) }
        XCTAssertEqual(StatsEngine.crossingEvents(samples, config: StatsConfig()).count, 1)
        for i in 15..<23 { samples[i] = nil }
        XCTAssertEqual(StatsEngine.crossingEvents(samples, config: StatsConfig()), [])
        let jitter: [TrajectorySample?] = (0..<40).map { Self.sample($0, y: 6.705 + ($0 % 2 == 1 ? 0.1 : -0.1)) }
        XCTAssertEqual(StatsEngine.crossingEvents(jitter, config: StatsConfig()), [])
    }

    func testInterpolatedFramesCannotSupportACrossing() {
        let samples: [TrajectorySample?] = (0..<40).map {
            Self.sample($0, y: 5 + Double($0) / 10, source: (16...19).contains($0) ? .interpolated : .observed)
        }
        XCTAssertEqual(StatsEngine.crossingEvents(samples, config: StatsConfig()), [])
    }

    func testExchangesAreGroupedThenSplitAfterLoss() {
        let ys = (0..<40).map { 5 + Double($0) / 10 } + (0..<40).map { 9 - Double($0) / 10 }
        var samples: [TrajectorySample?] = ys.enumerated().map { Self.sample($0.offset, y: $0.element) }
        samples += Array(repeating: nil, count: 90)
        samples += (0..<40).map { Self.sample($0 + 170, y: 5 + Double($0) / 10) }
        let stats = Self.aggregate(samples)
        XCTAssertEqual(stats.rallyCount, 2)
        XCTAssertEqual(stats.shotsPerRally, [2, 1])
        XCTAssertEqual(stats.longestRally, 2)
        XCTAssertEqual(stats.shotCount, 3)
        XCTAssertEqual(stats.rallies.map(\.id), [1, 2])
    }

    func testInactivitySplitsRallies() {
        let ys = (0..<40).map { 5 + Double($0) / 10 } + Array(repeating: 8.9, count: 90)
            + (0..<40).map { 8.9 - Double($0) / 10 }
        let samples: [TrajectorySample?] = ys.enumerated().map { Self.sample($0.offset, y: $0.element) }
        XCTAssertEqual(Self.aggregate(samples).shotsPerRally, [1, 1])
    }

    func testNoBallIsValidAndExplicit() {
        let stats = Self.aggregate(Array(repeating: nil, count: 30))
        XCTAssertEqual(stats.rallyCount, 0)
        XCTAssertEqual(stats.longestRally, 0)
        XCTAssertNil(stats.avgBallSpeedKmh)
        XCTAssertEqual(stats.inOutCalls, [])
        XCTAssertEqual(stats.quality.ballDetectionCoverage, 0)
        XCTAssertEqual(stats.quality.status, .insufficientEvidence)
        XCTAssertEqual(stats.quality.warnings, [
            "Speed is a court-plane projection, not true airborne ball speed.",
            "Bounce calls and net-crossing shot counts are heuristic estimates.",
            "Rallies are grouped by ball inactivity/loss, not official scoring rules.",
            "Ball track IDs change after prolonged loss.",
            "Low ball detection coverage: zero counts do not establish that no play occurred.",
            "No supported bounce candidates; IN/OUT calls are unavailable.",
            "Insufficient consecutive ball observations to estimate speed.",
        ])
    }

    func testLowClipCoverageDoesNotEraseSupportedEventsOrSpeed() throws {
        let tracked: [TrajectorySample?] = (0..<40).map { Self.sample($0, y: 5 + Double($0) / 10) }
        let short = Self.aggregate(tracked)
        let sparse = Self.aggregate(tracked + Array(repeating: nil, count: 300))
        XCTAssertEqual(short.quality.status, .heuristic)
        XCTAssertEqual(sparse.quality.status, .limitedEvidence)
        XCTAssertEqual(sparse.quality.observedFrames, 40)
        XCTAssertEqual(sparse.shotCount, 1)
        XCTAssertEqual(sparse.rallyCount, 1)
        XCTAssertEqual(sparse.rallies, short.rallies)
        XCTAssertEqual(try XCTUnwrap(sparse.avgBallSpeedKmh), try XCTUnwrap(short.avgBallSpeedKmh), accuracy: 1e-12)
    }

    func testRallyEvidenceAndQuality() {
        let samples: [TrajectorySample?] = (0..<40).map { Self.sample($0, y: 5 + Double($0) / 10) }
        let bounce = Bounce(frameIndex: 5, timeS: 5.0 / 30, pixel: PixelPoint(x: 100, y: 100),
                            court: CourtPoint(x: 2, y: 3), call: .inBounds, fitImprovement: 0.8,
                            qualityFlags: ["heuristic_bounce"])
        let stats = Self.aggregate(samples, bounces: [bounce])
        XCTAssertEqual(stats.shotCount, stats.shotsPerRally.reduce(0, +))
        XCTAssertEqual(stats.rallies.first?.ballObservationCoverage, 1)
        XCTAssertEqual(stats.rallies.first?.durationS ?? 0, 39.0 / 30, accuracy: 1e-12)
        XCTAssertEqual(stats.rallies.first?.qualityFlags, ["heuristic_rally"])
        XCTAssertEqual(stats.inOutCalls, [bounce])
        XCTAssertEqual(stats.bounceCandidateCount, 1)
        XCTAssertEqual(stats.quality.status, .heuristic)
        XCTAssertEqual(stats.quality.warnings.count, 4)
        XCTAssertEqual(stats.video, VideoInfo(width: 640, height: 360, fps: 30, frameCount: 40, durationS: 40.0 / 30))
        XCTAssertEqual(stats.motion, Motion(measurementType: "partial_per_track_footpoint_distance", playerTracks: []))
    }

    func testTrackingSummaryCountsPlayerFramesAndBallContiguity() {
        var records = (0..<5).map { BallPhysicsTests.record($0, trackID: $0 < 3 ? 1 : 2) }
        let player = Detection(classID: DetectionClass.player, confidence: 0.9, box: [20, 20, 40, 80])
        for i in [0, 1, 4] { records[i].players = [player] }
        records[1].players.append(player)
        records[2].ball = nil
        let summary = StatsEngine.trackingSummary(records: records, fps: 30)
        XCTAssertEqual(summary.playerDetectionCoverage, 3.0 / 5)
        XCTAssertEqual(summary.framesWithPlayers, 3)
        XCTAssertEqual(summary.maxSimultaneousPlayerDetections, 2)
        // Phone detections carry no player identities.
        XCTAssertEqual(summary.playerTrackCount, 0)
        XCTAssertEqual(summary.playerTracks, [])
        XCTAssertEqual(summary.ballTrackCount, 2)
        XCTAssertEqual(summary.longestContiguousBallObservationS, 2.0 / 30, accuracy: 1e-12)
    }

    // MARK: - GameStats.compute

    /// Corners of a court on a 640×360 frame (near-left, near-right, far-right, far-left).
    static let calibration = CourtCalibration(
        width: 640, height: 360,
        corners: [PixelPoint(x: 20, y: 340), PixelPoint(x: 620, y: 340), PixelPoint(x: 520, y: 40),
                  PixelPoint(x: 120, y: 40)])

    /// A ball that comes down and bounces at frame 15, a player on the court, one below the
    /// confidence threshold, a spectator off it, one at the threshold every other frame, and
    /// optionally a paddle at the bounce.
    static func bouncingBall(paddleConfidence: Double? = nil) -> [FrameDetections] {
        (0...30).map { i in
            let y = 200 - abs(Double(i) - 15) * 3
            var detections = [
                Detection(classID: DetectionClass.ball, confidence: 0.9, box: [98, y - 2, 102, y + 2]),
                Detection(classID: DetectionClass.player, confidence: 0.9, box: [300, 150, 340, 250]),
                Detection(classID: DetectionClass.player, confidence: 0.24, box: [400, 150, 440, 250]),
                Detection(classID: DetectionClass.player, confidence: 0.9, box: [0, 0, 10, 30]),
            ]
            if i.isMultiple(of: 2) {
                detections.append(Detection(classID: DetectionClass.player, confidence: 0.25, box: [200, 200, 240, 300]))
            }
            if let paddleConfidence, i == 15 {
                detections.append(Detection(classID: DetectionClass.paddle, confidence: paddleConfidence,
                                            box: [95, 190, 125, 215]))
            }
            return FrameDetections(timeSeconds: Double(i) / 30, width: 640, height: 360, inferenceMilliseconds: 1,
                                   detections: detections)
        }
    }

    /// The desktop pipeline's results for `bouncingBall` (make_stats_fixtures.py's pipeline).
    func testComputeMatchesTheDesktopOnABounce() throws {
        let stats = try GameStats.compute(frames: Self.bouncingBall(), calibration: Self.calibration)
        XCTAssertEqual(stats.video, VideoInfo(width: 640, height: 360, fps: 30, frameCount: 31,
                                              durationS: 1.0333333333333334))
        XCTAssertEqual(stats.inOutCalls.map(\.frameIndex), [15])
        let bounce = try XCTUnwrap(stats.inOutCalls.first)
        XCTAssertEqual(bounce.timeS, 0.5)
        XCTAssertEqual(bounce.pixel, PixelPoint(x: 100, y: 200))
        XCTAssertEqual(bounce.court.x, 0.4013157848506093, accuracy: 1e-12)
        XCTAssertEqual(bounce.court.y, 4.940526293488771, accuracy: 1e-12)
        XCTAssertEqual(bounce.call, .inBounds)
        XCTAssertEqual(bounce.fitImprovement, 1, accuracy: 1e-12)
        XCTAssertEqual(bounce.qualityFlags, ["heuristic_bounce"])
        // Players: the one on court every frame, plus the one at the threshold every other frame.
        XCTAssertEqual(stats.trackingSummary, TrackingSummary(
            playerDetectionCoverage: 1, framesWithPlayers: 31, maxSimultaneousPlayerDetections: 2,
            playerTrackCount: 0, playerTracks: [], ballTrackCount: 1, longestContiguousBallObservationS: 1))
        XCTAssertEqual(stats.quality.status, .heuristic)
        XCTAssertEqual(stats.quality.observedFrames, 30)  // the tracker needs two frames to acquire
        XCTAssertEqual(stats.quality.ballDetectionCoverage, 30.0 / 31, accuracy: 1e-15)
        XCTAssertEqual(stats.quality.validSpeedDurationS, 0.9666666666666667, accuracy: 1e-15)
        XCTAssertEqual(stats.quality.validSpeedCoverage, 0.9354838709677419, accuracy: 1e-15)
    }

    func testPaddlesAtTheConfidenceThresholdSuppressBounces() throws {
        // Just below paddleConfidence, a paddle at the contact changes nothing.
        let below = try GameStats.compute(frames: Self.bouncingBall(paddleConfidence: 0.19), calibration: Self.calibration)
        XCTAssertEqual(below.inOutCalls.map(\.frameIndex), [15])
        // At it, the contact is a possible hit, and the next strongest candidate (as on the desktop) remains.
        let at = try GameStats.compute(frames: Self.bouncingBall(paddleConfidence: 0.20), calibration: Self.calibration)
        XCTAssertEqual(at.inOutCalls.map(\.frameIndex), [14])
        XCTAssertEqual(at.inOutCalls.first?.fitImprovement ?? 0, 0.7692307692307687, accuracy: 1e-9)
        XCTAssertEqual(at.inOutCalls.first?.court.y ?? 0, 5.066393636080836, accuracy: 1e-12)
    }

    func testComputeExplainsWhatIsWrong() {
        func reason(_ frames: [FrameDetections], _ calibration: CourtCalibration = Self.calibration) -> String? {
            do {
                _ = try GameStats.compute(frames: frames, calibration: calibration)
                return nil
            } catch {
                return error.localizedDescription
            }
        }
        XCTAssertEqual(reason([]), "The analysis has no frames.")
        let frames = Self.bouncingBall()
        XCTAssertEqual(reason(frames, CourtCalibration(width: 1280, height: 720, corners: Self.calibration.corners)),
                       "The court corners were marked on a 1280×720 frame, but the video is 640×360. "
                       + "Mark the corners again.")
        var crossed = Self.calibration
        crossed.corners.swapAt(1, 2)
        XCTAssertEqual(reason(frames, crossed), "Corners must form a non-crossing court with a visible area.")
        let resized = frames + [FrameDetections(timeSeconds: 2, width: 320, height: 180, inferenceMilliseconds: 1,
                                                detections: [])]
        XCTAssertEqual(reason(resized), "The video changes size partway through.")
    }

    func testASingleFrameHasNoEvidence() throws {
        let stats = try GameStats.compute(frames: [Self.bouncingBall()[0]], calibration: Self.calibration)
        XCTAssertEqual(stats.video.fps, 30)
        XCTAssertEqual(stats.video.frameCount, 1)
        XCTAssertEqual(stats.video.durationS, 1.0 / 30, accuracy: 1e-12)
        XCTAssertEqual(stats.quality.status, .insufficientEvidence)
        XCTAssertEqual(stats.quality.observedFrames, 0)
        XCTAssertEqual(stats.rallyCount, 0)
        XCTAssertEqual(stats.shotCount, 0)
        XCTAssertEqual(stats.bounceCandidateCount, 0)
        XCTAssertEqual(stats.trackingSummary.framesWithPlayers, 1)
        XCTAssertNil(stats.avgBallSpeedKmh)
        XCTAssertNil(stats.averageShotsPerRally)
    }

    func testFrameRateComesFromTheTimestamps() {
        let frames = (0..<5).map {
            FrameDetections(timeSeconds: 10 + Double($0) * 1001 / 30000, width: 640, height: 360,
                            inferenceMilliseconds: 0, detections: [])
        }
        XCTAssertEqual(StatsEngine.estimatedFPS(frames), 30000.0 / 1001, accuracy: 1e-9)
        XCTAssertEqual(StatsEngine.estimatedFPS(Array(frames.prefix(1))), 30)
    }
}

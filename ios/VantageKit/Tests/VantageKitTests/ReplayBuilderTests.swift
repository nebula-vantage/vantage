import Foundation
import XCTest
@testable import VantageKit

/// ReplayBuilder's behaviour beyond the parity fixtures: replay.py's reasons for having no
/// replay, a lens the court's perspective can't fix, a game without a tracked ball, and what it
/// reads from a timeline.
final class ReplayBuilderTests: XCTestCase {
    /// The outdoor parity clip's corners on its 1920×1080 frame.
    static let corners = [(435.0, 712.0), (1482.0, 712.0), (1244.0, 323.0), (676.0, 324.0)]

    static func calibration(_ corners: [(Double, Double)] = corners, width: Int = 1920,
                            height: Int = 1080) -> CourtCalibration {
        CourtCalibration(width: width, height: height, corners: corners.map { PixelPoint(x: $0.0, y: $0.1) })
    }

    /// A second of 30 fps video with a player on each side of the net.
    static let frames: [FrameDetections] = (0 ..< 30).map { i in
        FrameDetections(timeSeconds: Double(i) / 30, width: 1920, height: 1080, inferenceMilliseconds: 0, detections: [
            Detection(classID: DetectionClass.player, confidence: 0.9, box: [900, 450, 1020, 700]),
            Detection(classID: DetectionClass.player, confidence: 0.9, box: [930, 220, 990, 340]),
        ])
    }

    private func reason(_ build: () throws -> MatchReplay) -> ReplayUnavailable? {
        do {
            _ = try build()
            return nil
        } catch {
            return error as? ReplayUnavailable
        }
    }

    func testCalibrationOfAnotherSizeHasNoReplay() {
        let calibration = Self.calibration(width: 1280, height: 720)
        XCTAssertEqual(reason {
            try ReplayBuilder.build(timeline: DetectionTimeline(frames: Self.frames), calibration: calibration,
                                    stats: .sample)
        }, .calibrationMismatch)
        XCTAssertEqual(ReplayUnavailable.calibrationMismatch.errorDescription,
                       "The court calibration doesn't match this video.")
    }

    func testMissingFramesOrFrameRateHaveNoReplay() {
        XCTAssertEqual(reason {
            try ReplayBuilder.build(timeline: DetectionTimeline(frames: []), calibration: Self.calibration(),
                                    stats: .sample)
        }, .incompleteTracking)
        var stats = GameStats.sample
        stats.video.fps = 0
        XCTAssertEqual(reason {
            try ReplayBuilder.build(timeline: DetectionTimeline(frames: Self.frames), calibration: Self.calibration(),
                                    stats: stats)
        }, .incompleteTracking)
    }

    /// A frame rate that isn't a number can't sample the players, and an infinite one can't follow
    /// the ball: replay.py fails part way for both.
    func testFrameRateThatIsNotFiniteHasNoReplay() throws {
        var stats = GameStats.sample
        stats.video.fps = .nan
        XCTAssertEqual(reason {
            try ReplayBuilder.build(timeline: DetectionTimeline(frames: Self.frames), calibration: Self.calibration(),
                                    stats: stats)
        }, .reconstructionFailed)
        stats.video.fps = .infinity
        let fixture = try XCTUnwrap(ReplayBuilderParityTests.fixtures().first { $0.name == "replay-outdoor-webcam" })
        XCTAssertEqual(reason {
            try ReplayBuilder.build(timeline: DetectionTimeline(frames: fixture.frameDetections),
                                    calibration: fixture.calibration, stats: stats)
        }, .reconstructionFailed)
        // Without a ball, replay.py gets through: every frame is at the same instant, so nobody stays long enough.
        let replay = try ReplayBuilder.build(timeline: DetectionTimeline(frames: Self.frames),
                                             calibration: Self.calibration(), stats: stats)
        XCTAssertTrue(replay.players.isEmpty)
        XCTAssertTrue(replay.ball.isEmpty)
    }

    func testInvalidCornersHaveNoReplay() {
        // The far corners swapped: the court's outline crosses itself.
        let crossing = Self.calibration([(435, 712), (1482, 712), (676, 324), (1244, 323)])
        XCTAssertEqual(reason {
            try ReplayBuilder.build(timeline: DetectionTimeline(frames: Self.frames), calibration: crossing,
                                    stats: .sample)
        }, .invalidCalibration)
    }

    func testCornersThatPutTheCameraBelowTheCourtHaveNoReplay() {
        // The far baseline marked as the near one: replay.py's camera_model finds no camera above the court.
        let mirrored = Self.calibration([(676, 324), (1244, 323), (1482, 712), (435, 712)])
        XCTAssertEqual(reason {
            try ReplayBuilder.build(timeline: DetectionTimeline(frames: Self.frames), calibration: mirrored,
                                    stats: .sample)
        }, .cameraBelowCourt)
    }

    /// A court seen from straight above fits any focal length: a typical phone lens is assumed,
    /// with a warning. Expected values are replay.py's camera_view for these corners.
    func testCourtSeenFromAboveAssumesATypicalLens() throws {
        let calibration = Self.calibration([(660, 1000), (1260, 1000), (1260, 80), (660, 80)])
        let replay = try ReplayBuilder.build(timeline: DetectionTimeline(frames: Self.frames), calibration: calibration,
                                             stats: .sample)
        let camera = replay.camera
        XCTAssertFalse(camera.focalEstimated)
        for (value, python) in [(camera.positionM.x, 3.594), (camera.positionM.y, 5.51), (camera.positionM.z, 17.249)] {
            XCTAssertEqual(value, python, accuracy: 0.0005)
        }
        for (value, python) in [(camera.forward, CourtVector(x: 0, y: 0, z: -1)), (camera.up, CourtVector(x: 0, y: 1, z: 0))] {
            XCTAssertEqual(value.x, python.x, accuracy: 0.00005)
            XCTAssertEqual(value.y, python.y, accuracy: 0.00005)
            XCTAssertEqual(value.z, python.z, accuracy: 0.00005)
        }
        XCTAssertEqual(camera.verticalFovDeg, 41.11, accuracy: 0.005)
        XCTAssertEqual(camera.cornerErrorPx, 219.18, accuracy: 0.005)
        XCTAssertTrue(replay.quality.warnings.contains(ReplayBuilder.Warning.lensAssumed))
    }

    /// Without a tracked ball the players are as they were, and the replay says no flight could be
    /// reconstructed.
    func testGameWithoutBallStillHasPlayers() throws {
        let fixture = try XCTUnwrap(ReplayBuilderParityTests.fixtures().first { $0.name == "replay-outdoor-webcam" })
        let frames = fixture.frameDetections.map { frame in
            FrameDetections(timeSeconds: frame.timeSeconds, width: frame.width, height: frame.height,
                            inferenceMilliseconds: 0, detections: frame.detections.filter { $0.classID != DetectionClass.ball })
        }
        let stats = try GameStats.compute(frames: frames, calibration: fixture.calibration)
        let replay = try ReplayBuilder.build(timeline: DetectionTimeline(frames: frames), calibration: fixture.calibration,
                                             stats: stats)
        XCTAssertTrue(replay.ball.isEmpty)
        XCTAssertTrue(replay.events.isEmpty)
        XCTAssertEqual(replay.quality.warnings, [ReplayBuilder.Warning.ballHeightEstimated,
                                                 ReplayBuilder.Warning.playersArePositions,
                                                 ReplayBuilder.Warning.noBallFlight])
        XCTAssertEqual([replay.quality.ballObservationsUsed, replay.quality.ballFittedS, replay.quality.ballBridgedS,
                        replay.quality.ballTimeFraction], [0, 0, 0, 0])
        // The players don't depend on the ball: replay.py's, from the parity fixture.
        let expected = fixture.expected.players
        XCTAssertEqual(replay.players.map(\.label), expected.map(\.label))
        XCTAssertEqual(replay.quality.playerCount, 4)
        for (player, python) in zip(replay.players, expected) {
            XCTAssertEqual(player.samples.map { $0 == nil }, python.samples.map { $0 == nil }, player.id)
            for (a, b) in zip(player.samples, python.samples) {
                guard let a, let b else { continue }
                XCTAssertEqual(a.x, b.x, accuracy: 0.005, player.id)
                XCTAssertEqual(a.y, b.y, accuracy: 0.005, player.id)
            }
        }
    }

    /// The replay reads people at or above the player confidence and the observed ball only:
    /// interpolated positions aren't observations.
    func testRowsKeepConfidentPeopleAndObservedBall() throws {
        let fixture = try XCTUnwrap(ReplayBuilderParityTests.fixtures().first { $0.name == "replay-outdoor-webcam" })
        let timeline = DetectionTimeline(frames: fixture.frameDetections)
        let rows = ReplayBuilder.rows(timeline, statsConfig: StatsConfig())
        XCTAssertEqual(rows.map(\.time), timeline.frames.map(\.timeSeconds))
        XCTAssertGreaterThan(timeline.ballSamples.filter { $0?.source == .interpolated }.count, 0)
        XCTAssertEqual(rows.filter { $0.ball != nil }.count, timeline.trackedFrameCount)
        for (row, sample) in zip(rows, timeline.ballSamples) where row.ball != nil {
            XCTAssertEqual(row.ball, sample.map { PixelPoint(x: $0.center.x, y: $0.center.y) })
        }
        let people = timeline.frames.flatMap(\.detections).filter { $0.classID == DetectionClass.player }
        XCTAssertTrue(people.contains { $0.confidence < 0.25 })
        XCTAssertEqual(rows.flatMap(\.players), people.filter { $0.confidence >= 0.25 })
    }

    /// Bounce positions are rounded as Python's round(x, 3) rounds them (the exact decimal
    /// nearest the double), since the ball's arcs are pinned to them.
    func testPythonRound() {
        let python: [(Double, Double)] = [
            (1.0005, 1.0), (2.675, 2.675), (0.0625, 0.062), (-0.0625, -0.062), (0.1235, 0.123), (1.0015, 1.002),
            (4.1375, 4.138), (13.4105, 13.411), (6.7045, 6.705), (-1.6085, -1.609), (3, 3), (1e-320, 0),
        ]
        for (value, rounded) in python {
            XCTAssertEqual(ReplayBuilder.pythonRound(value, 3), rounded, "round(\(value), 3)")
        }
        XCTAssertEqual(ReplayBuilder.pythonRound(-0.0004, 3).sign, .minus)
    }

    /// Slot assignments are tried in itertools.permutations order: ties go to the first.
    func testPermutationsInItertoolsOrder() {
        XCTAssertEqual(ReplayPlayers.permutations([0, 1], 0), [[]])
        XCTAssertEqual(ReplayPlayers.permutations([2, 3], 1), [[2], [3]])
        XCTAssertEqual(ReplayPlayers.permutations([0, 1, 2], 2), [[0, 1], [0, 2], [1, 0], [1, 2], [2, 0], [2, 1]])
    }
}

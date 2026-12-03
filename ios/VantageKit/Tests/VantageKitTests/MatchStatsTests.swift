import CoreGraphics
import Foundation
import XCTest
@testable import VantageKit

final class MatchStatsTests: XCTestCase {
    struct Fixture: Decodable {
        let name: String
        let frames: [FrameDetections]
        let calibration: CourtCalibration
        let expected: GameStats
    }

    private var calibration: CourtCalibration {
        CourtCalibration(width: 1000, height: 1000, corners: [
            PixelPoint(x: 100, y: 900), PixelPoint(x: 900, y: 900),
            PixelPoint(x: 900, y: 100), PixelPoint(x: 100, y: 100)])
    }

    private func fixtures() throws -> [Fixture] {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        // Raw detections use camelCase; expected statistics use the desktop snake_case contract.
        return try GameStats.decoder.decode([Fixture].self, from: Data(contentsOf: folder.appending(path: "match-stats.json")))
    }

    func testMatchesPythonOnRealAndSyntheticInputs() throws {
        let cases = try fixtures()
        XCTAssertEqual(cases.count, 6)
        for fixture in cases {
            let actual = try GameStats.compute(frames: fixture.frames, calibration: fixture.calibration)
            let expected = fixture.expected
            let name = fixture.name
            XCTAssertEqual(actual.shotCount, expected.shotCount, name)
            XCTAssertEqual(actual.crossingEvents, expected.crossingEvents, name)
            XCTAssertEqual(actual.rallyCount, expected.rallyCount, name)
            XCTAssertEqual(actual.shotsPerRally, expected.shotsPerRally, name)
            XCTAssertEqual(actual.rallies, expected.rallies, name)
            XCTAssertEqual(actual.longestRally, expected.longestRally, name)
            if let speed = expected.avgBallSpeedKmh {
                XCTAssertEqual(try XCTUnwrap(actual.avgBallSpeedKmh), speed, accuracy: 0.002, name)
            } else { XCTAssertNil(actual.avgBallSpeedKmh, name) }
            XCTAssertEqual(actual.quality.observedFrames, expected.quality.observedFrames, name)
            XCTAssertEqual(actual.quality.interpolatedFrames, expected.quality.interpolatedFrames, name)
            XCTAssertEqual(actual.quality.status, expected.quality.status, name)
            XCTAssertEqual(actual.quality.validSpeedDurationS, expected.quality.validSpeedDurationS, accuracy: 1e-8, name)
            XCTAssertEqual(actual.bounceCandidateCount, expected.bounceCandidateCount, name)
            XCTAssertEqual(actual.inOutCalls.map(\.frameIndex), expected.inOutCalls.map(\.frameIndex), name)
            for (a, b) in zip(actual.inOutCalls, expected.inOutCalls) {
                XCTAssertEqual(a.call, b.call, name)
                XCTAssertEqual(a.court.x, b.court.x, accuracy: 1e-4, name)
                XCTAssertEqual(a.court.y, b.court.y, accuracy: 1e-4, name)
                XCTAssertEqual(a.fitImprovement, b.fitImprovement, accuracy: 1e-7, name)
                XCTAssertEqual(a.qualityFlags, b.qualityFlags, name)
            }
            XCTAssertEqual(actual.trackingSummary.ballTrackCount, expected.trackingSummary.ballTrackCount, name)
            XCTAssertEqual(actual.trackingSummary.longestContiguousBallObservationS,
                           expected.trackingSummary.longestContiguousBallObservationS, accuracy: 1e-8, name)
            XCTAssertEqual(actual, try GameStats.decoder.decode(GameStats.self, from: GameStats.encoder.encode(actual)))
        }
    }

    func testCourtMappingAndInvalidCorners() throws {
        let projection = try CourtProjection(calibration: calibration)
        let near = try XCTUnwrap(projection.project(CGPoint(x: 100, y: 900)))
        XCTAssertEqual(near.x, 0, accuracy: 1e-8); XCTAssertEqual(near.y, 0, accuracy: 1e-8)
        let far = try XCTUnwrap(projection.project(CGPoint(x: 900, y: 100)))
        XCTAssertEqual(far.x, 6.1, accuracy: 1e-8); XCTAssertEqual(far.y, 13.41, accuracy: 1e-8)
        var bad = calibration
        bad.corners.swapAt(1, 2)
        XCTAssertThrowsError(try CourtProjection(calibration: bad))
        bad = calibration; bad.corners[0].x = .nan
        XCTAssertThrowsError(try CourtProjection(calibration: bad))
        bad = calibration; bad.corners[0].x = -1
        XCTAssertThrowsError(try CourtProjection(calibration: bad))
        bad = calibration; bad.corners = Array(repeating: PixelPoint(x: 50, y: 50), count: 4)
        XCTAssertThrowsError(try CourtProjection(calibration: bad))
        bad = calibration; bad.corners.removeLast()
        XCTAssertThrowsError(try CourtProjection(calibration: bad))
    }

    func testNoEvidenceDoesNotInventStats() throws {
        let frames = (0..<90).map { FrameDetections(timeSeconds: Double($0)/30, width: 1000, height: 1000,
                                                   inferenceMilliseconds: 0, detections: []) }
        let stats = try GameStats.compute(frames: frames, calibration: calibration)
        XCTAssertEqual(stats.quality.status, .insufficientEvidence)
        XCTAssertEqual(stats.shotCount, 0); XCTAssertEqual(stats.rallyCount, 0)
        XCTAssertNil(stats.avgBallSpeedKmh); XCTAssertTrue(stats.inOutCalls.isEmpty)
        XCTAssertTrue(stats.motion.playerTracks.isEmpty)
        XCTAssertEqual(stats.video.durationS, 3, accuracy: 1e-8)
    }

    func testRejectsInvalidRecordsWithoutCrashingOnMalformedBoxes() throws {
        XCTAssertThrowsError(try GameStats.compute(frames: [], calibration: calibration))
        let good = FrameDetections(timeSeconds: 0, width: 1000, height: 1000, inferenceMilliseconds: 0, detections: [])
        XCTAssertThrowsError(try GameStats.compute(frames: [good, good], calibration: calibration))
        for frame in [
            FrameDetections(timeSeconds: .nan, width: 1000, height: 1000, inferenceMilliseconds: 0, detections: []),
            FrameDetections(timeSeconds: 0, width: 1920, height: 1080, inferenceMilliseconds: 0, detections: []),
            FrameDetections(timeSeconds: 0, width: 1000, height: 1000, inferenceMilliseconds: 0,
                            detections: [Detection(classID: 32, confidence: 0.9, box: [1])])
        ] { XCTAssertThrowsError(try GameStats.compute(frames: [frame], calibration: calibration)) }
    }

    func testVariableFrameTimingAndOffsetUseSourceTime() throws {
        let frames = [5.0, 5.02, 5.07, 5.09].map {
            FrameDetections(timeSeconds: $0, width: 1000, height: 1000, inferenceMilliseconds: 0, detections: [])
        }
        let stats = try GameStats.compute(frames: frames, calibration: calibration)
        XCTAssertEqual(stats.video.durationS, 0.11, accuracy: 1e-8)
        XCTAssertEqual(stats.video.fps, 4 / 0.11, accuracy: 1e-8)
    }
}

import Foundation
import XCTest
@testable import VantageKit

/// Trajectory, bounce and line-call heuristics, ported from pipeline/tests/test_ball_physics.py.
final class BallPhysicsTests: XCTestCase {
    /// 0.01 m per pixel across, 0.02 m per pixel down the frame.
    let homography = CourtHomography(matrix: [0.01, 0, 0, 0, 0.02, 0, 0, 0, 1])

    /// A frame at `index / fps` with a 4-pixel ball centred on (x, y).
    static func record(_ index: Int, x: Double = 100, y: Double = 100, fps: Double = 30,
                       trackID: Int = 1) -> FrameRecord {
        FrameRecord(index: index, time: Double(index) / fps,
                    ball: TrackedBall(detection: Detection(classID: DetectionClass.ball, confidence: 0.9,
                                                           box: [x - 2, y - 2, x + 2, y + 2]),
                                      trackID: trackID))
    }

    func trajectory(_ records: [FrameRecord], _ homography: CourtHomography? = nil) -> [TrajectorySample?] {
        BallPhysics.trajectory(records: records, homography: homography ?? self.homography, width: 640, height: 360,
                               config: StatsConfig())
    }

    func bounces(_ records: [FrameRecord], _ homography: CourtHomography? = nil) -> [Bounce] {
        let homography = homography ?? self.homography
        return BallPhysics.bounces(records: records, samples: trajectory(records, homography), homography: homography,
                                   width: 640, height: 360, config: StatsConfig())
    }

    func testShortGapInterpolatesLongGapDoesNot() throws {
        var records = (0..<30).map { FrameRecord(index: $0, time: Double($0) / 30) }
        for i in [0, 1, 4, 25] { records[i] = Self.record(i, x: 100 + Double(i)) }
        let samples = trajectory(records)
        XCTAssertEqual(samples[2]?.source, .interpolated)
        XCTAssertEqual(try XCTUnwrap(samples[2]).pixel.x, 102, accuracy: 1e-9)
        XCTAssertEqual(samples[5]?.source, .coasted)
        XCTAssertNil(samples[5]?.court)
        XCTAssertNil(samples[15])
        XCTAssertNotEqual(samples[4]?.segmentID, samples[25]?.segmentID)
    }

    func testTrackSwitchAndJumpStartNewSegments() {
        let records = [Self.record(0), Self.record(1, trackID: 2), Self.record(2, x: 600, trackID: 2)]
        XCTAssertEqual(Set(trajectory(records).compactMap { $0?.segmentID }).count, 3)
    }

    func testCoastingStopsAfterCoastSecondsAndAtTheFrameEdge() {
        // Moving right at 30 px per frame: coasting lasts 0.1 s (3 frames at 30 fps)...
        var records = (0..<12).map { FrameRecord(index: $0, time: Double($0) / 30) }
        for i in 0..<5 { records[i] = Self.record(i, x: 400 + 30 * Double(i)) }
        let samples = trajectory(records)
        XCTAssertEqual(samples.map { $0?.source }, Array(repeating: .observed, count: 5)
                       + [.coasted, .coasted, .coasted, nil, nil, nil, nil])
        XCTAssertEqual(samples[7]?.pixel.x ?? 0, 610, accuracy: 1e-9)
        XCTAssertEqual(samples[7]?.segmentID, samples[4]?.segmentID)
        // ...but never leaves the 640-pixel-wide frame.
        for i in 0..<5 { records[i] = Self.record(i, x: 500 + 30 * Double(i)) }
        XCTAssertEqual(trajectory(records).map { $0?.source }, Array(repeating: .observed, count: 5)
                       + Array(repeating: nil, count: 7))
    }

    func testBoundaryCalls() {
        // Python's in_out answers.
        let cases: [(Double, Double, Bounce.Call, [String])] = [
            (0, 0, .inBounds, ["near_boundary"]), (6.1, 13.41, .inBounds, ["near_boundary"]), (3, 4, .inBounds, []),
            (-0.01, 4, .out, ["near_boundary"]), (-1, 4, .out, []),
            (6.1 + 5e-6, 4, .inBounds, ["near_boundary"]), (6.1 + 2e-5, 4, .out, ["near_boundary"]),
            (0.05, 4, .inBounds, ["near_boundary"]), (0.2, 4, .inBounds, []),
            // Outside a corner, the distance is to the corner, not the lines' extensions.
            (-0.05, -0.05, .out, ["near_boundary"]), (-0.08, -0.08, .out, []),
            (3.05, 13.31, .inBounds, ["near_boundary"]), (3.05, 13.30, .inBounds, []),
        ]
        for (x, y, call, flags) in cases {
            let result = BallPhysics.inOut(CourtPoint(x: x, y: y), config: StatsConfig())
            XCTAssertEqual(result.call, call, "(\(x), \(y))")
            XCTAssertEqual(result.flags, flags, "(\(x), \(y))")
        }
    }

    func testSingleSupportedKinkAndPaddleSuppression() {
        var records = (0...30).map { Self.record($0, y: 200 - abs(Double($0) - 15) * 3) }
        let events = bounces(records)
        XCTAssertEqual(events.map(\.frameIndex), [15])
        XCTAssertEqual(events.first?.call, .inBounds)
        XCTAssertEqual(events.first?.qualityFlags, ["heuristic_bounce"])
        XCTAssertEqual(events.first?.court, CourtPoint(x: 1, y: 4))
        for i in records.indices {
            records[i].paddles = [Detection(classID: DetectionClass.paddle, confidence: 0.8, box: [90, 140, 110, 220])]
        }
        XCTAssertEqual(bounces(records), [])
    }

    func testStraightLineIsNotABounceAndAGapCannotCreateOne() {
        XCTAssertEqual(bounces((0...30).map { Self.record($0, y: 100 + Double($0)) }), [])
        var records = (0...30).map { Self.record($0, y: 200 - abs(Double($0) - 15) * 3) }
        for i in 10...20 { records[i].ball = nil }
        XCTAssertEqual(bounces(records), [])
    }

    func testBounceFarOutsideTheCourtIsRejected() {
        let records = (0...30).map { Self.record($0, y: 200 - abs(Double($0) - 15) * 3) }
        XCTAssertEqual(bounces(records, CourtHomography(matrix: [0.01, 0, 0, 0, 0.2, 0, 0, 0, 1])), [])
    }
}

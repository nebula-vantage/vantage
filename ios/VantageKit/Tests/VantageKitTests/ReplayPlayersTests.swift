import XCTest
@testable import VantageKit

/// Which frame each player sample shows. The replay draws sample i at i / rate seconds, as it places
/// the ball by its frames' own times, so a sample has to come from the frame at that time.
final class ReplayPlayersTests: XCTestCase {
    func testEvenlySpacedFramesKeepReplayPysFrames() throws {
        let fps = 30.0
        let times = (0..<300).map { Double($0) / fps }
        let frames = try ReplayPlayers.sampleFrames(times: times, fps: fps, rate: 10)
        XCTAssertEqual(frames.count, 100)
        // 0, 0.1, … 9.9 s as frame indices, rounded half to even, as replay.py takes them.
        XCTAssertEqual(frames.prefix(4), [0, 3, 6, 9])
        XCTAssertEqual(frames.last, 297)
    }

    func testVariableFrameRateFollowsTheFramesTimes() throws {
        // Ten seconds at 30 fps, then ten at 24 fps (iPhone's Auto FPS in low light).
        let times = (0..<300).map { Double($0) / 30 } + (0..<240).map { 10 + Double($0) / 24 }
        let fps = Double(times.count - 1) / (times[times.count - 1] - times[0])
        let frames = try ReplayPlayers.sampleFrames(times: times, fps: fps, rate: 10)
        // 15 s is frame 420 (10 s + 5 s at 24 fps). By index it would be frame 405, at 14.375 s.
        XCTAssertEqual(frames[150], 420)
        for (i, frame) in frames.enumerated() where Double(i) / 10 <= times[times.count - 1] {
            XCTAssertLessThanOrEqual(abs(times[frame] - Double(i) / 10), 1.0 / 48 + 1e-9, "sample \(i)")
        }
    }

    func testVideoWhoseFirstFrameIsNotAtZero() throws {
        let times = (0..<300).map { 0.5 + Double($0) / 30 }
        let fps = Double(times.count - 1) / (times[times.count - 1] - times[0])
        let frames = try ReplayPlayers.sampleFrames(times: times, fps: fps, rate: 10)
        // At 1 s the frame is the one at 1 s (frame 15), not frame 30 at 1.5 s; before the first
        // frame the samples hold it.
        XCTAssertEqual(frames[10], 15)
        XCTAssertEqual(frames[0], 0)
        // The samples run to the last frame's end (10.5 s): the last, at 10.4 s, is frame 297.
        XCTAssertEqual(frames.count, 105)
        XCTAssertEqual(frames.last, 297)
    }

    func testFrameRateThatIsNotFiniteStillThrows() {
        XCTAssertThrowsError(try ReplayPlayers.sampleFrames(times: [0, 0.1], fps: .nan, rate: 10))
    }
}

import Foundation
import XCTest
@testable import VantageKit

/// The sample game's 3D replay on the iPhone is the web's: `SampleReplay` ports replay.py's
/// `demo_replay`, and Fixtures/replay-sample.json is what the Python side gives for the bundled
/// sample stats (tools/coreml/make_sample_replay_fixture.py, whose test fails until the fixture is
/// regenerated after a change there). Python rounds what it writes (times to 4 places, positions
/// and velocities to 3, player positions to 2), so values are compared to that rounding.
final class SampleReplayParityTests: XCTestCase {
    private func sampleStats() throws -> GameStats {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()  // VantageKitTests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // VantageKit
            .deletingLastPathComponent()  // ios
            .appending(path: "VantageMobile/Resources/sample-game-stats.json")
        return try GameStats.decoder.decode(GameStats.self, from: Data(contentsOf: url))
    }

    private func expected() throws -> MatchReplay {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "replay-sample", withExtension: "json",
                                                  subdirectory: "Fixtures"))
        return try MatchReplay.decoder.decode(MatchReplay.self, from: Data(contentsOf: url))
    }

    func testTheSampleReplayMatchesTheWebs() throws {
        let python = try expected()
        let swift = SampleReplay.make(stats: try sampleStats())

        XCTAssertEqual(swift.version, python.version)
        XCTAssertEqual(swift.measurementType, python.measurementType)
        XCTAssertTrue(swift.synthetic)
        XCTAssertEqual(swift.court, python.court)
        XCTAssertEqual(swift.gravityMS2, python.gravityMS2)
        XCTAssertEqual(swift.video, python.video)
        XCTAssertEqual(swift.rallies, python.rallies)
        XCTAssertEqual(swift.camera, python.camera)
        XCTAssertEqual(swift.playerRateHz, python.playerRateHz)
        XCTAssertEqual(swift.quality, python.quality)

        XCTAssertEqual(swift.players.count, python.players.count)
        for (mine, theirs) in zip(swift.players, python.players) {
            XCTAssertEqual(mine.id, theirs.id)
            XCTAssertEqual(mine.side, theirs.side)
            XCTAssertEqual(mine.label, theirs.label)
            XCTAssertEqual(mine.heightM, theirs.heightM)
            XCTAssertEqual(mine.coverage, theirs.coverage)
            XCTAssertEqual(mine.distanceM, theirs.distanceM, accuracy: 0.051, mine.id)
            XCTAssertEqual(mine.samples.count, theirs.samples.count, mine.id)
            var worst = 0.0
            for (a, b) in zip(mine.samples, theirs.samples) {
                guard let a, let b else {
                    XCTAssertEqual(a == nil, b == nil)
                    continue
                }
                worst = max(worst, abs(a.x - b.x), abs(a.y - b.y))
            }
            // Both round to the centimetre; a rare exact half may round the other way.
            XCTAssertLessThanOrEqual(worst, 0.0100001, mine.id)
        }

        XCTAssertEqual(swift.ball.count, python.ball.count)
        for (mine, theirs) in zip(swift.ball, python.ball) {
            XCTAssertEqual(mine.quality, theirs.quality)
            XCTAssertEqual(mine.t0, theirs.t0, accuracy: 0.00005)
            XCTAssertEqual(mine.t1, theirs.t1, accuracy: 0.00005)
            for (a, b) in [(mine.p0, theirs.p0), (mine.v0, theirs.v0)] {
                XCTAssertEqual(a.x, b.x, accuracy: 0.0005)
                XCTAssertEqual(a.y, b.y, accuracy: 0.0005)
                XCTAssertEqual(a.z, b.z, accuracy: 0.0005)
            }
        }

        XCTAssertEqual(swift.events.count, python.events.count)
        for (mine, theirs) in zip(swift.events, python.events) {
            XCTAssertEqual(mine.type, theirs.type)
            XCTAssertEqual(mine.timeS, theirs.timeS, accuracy: 1e-9)
            XCTAssertEqual(mine.call, theirs.call)
            XCTAssertEqual(mine.nearLine, theirs.nearLine)
            XCTAssertEqual(mine.player, theirs.player)
            XCTAssertEqual(mine.courtM == nil, theirs.courtM == nil)
            if let a = mine.courtM, let b = theirs.courtM {
                XCTAssertEqual(a.x, b.x, accuracy: 0.0005)
                XCTAssertEqual(a.y, b.y, accuracy: 0.0005)
            }
        }
    }

    func testTheSampleReplayFollowsTheSampleGamesRallies() throws {
        let stats = try sampleStats()
        let timeline = ReplayTimeline(SampleReplay.make(stats: stats))
        XCTAssertEqual(timeline.starts, stats.rallies.map(\.startS))
        XCTAssertEqual(timeline.crossings, stats.crossingEvents.map(\.timeS))
        // At each of the stats' net crossings the ball is in flight on a shot that clears the net.
        let court = timeline.replay.court
        for crossing in timeline.crossings {
            XCTAssertNotNil(timeline.ball(at: crossing), "no ball at \(crossing)")
            let shot = try XCTUnwrap(timeline.pieces.first { $0.t0 <= crossing && crossing <= $0.t1 })
            let over = (court.netYM - shot.p0.y) / shot.v0.y
            XCTAssertTrue((0...(shot.t1 - shot.t0)).contains(over), "the shot at \(crossing) doesn't reach the net")
            let above = shot.position(at: shot.t0 + over, gravity: timeline.replay.gravityMS2)
            XCTAssertGreaterThan(above.z, court.netTop(atX: above.x), "the shot at \(crossing) hits the net")
        }
        let longest = try XCTUnwrap(stats.rallies.max { $0.shots < $1.shots })
        let middle = (longest.startS + longest.endS) / 2
        let shots = try XCTUnwrap(timeline.shots(at: middle))
        XCTAssertEqual(shots.rally.id, longest.id)
        XCTAssertEqual(shots.crossings, longest.crossingTimesS)
        XCTAssertEqual(shots.crossed, longest.crossingTimesS.filter { $0 <= middle }.count)
        // Four players, two a side, on or near the court throughout.
        XCTAssertEqual(timeline.replay.players.map(\.side), [.near, .near, .far, .far])
        for player in timeline.replay.players {
            for t in stride(from: 0.0, to: stats.video.durationS, by: 2.5) {
                let position = try XCTUnwrap(timeline.position(of: player, at: t))
                XCTAssertTrue((-1...7.1).contains(position.x) && (-1...14.5).contains(position.y), "\(player.id) at \(t)")
                XCTAssertEqual(position.y < timeline.replay.court.netYM, player.side == .near, "\(player.id) at \(t)")
            }
        }
    }
}

import Foundation
import XCTest
@testable import VantageKit

/// The replay screen reads everything through `ReplayTimeline`, as the web's replay.js reads its
/// replay: these pin the ball, players, captions and rally jumps to replay.js's behaviour.
final class ReplayTimelineTests: XCTestCase {
    private func replay(ball: [MatchReplay.BallPiece] = [], events: [MatchReplay.Event] = [],
                        rallies: [MatchReplay.Rally] = [], players: [MatchReplay.Player] = []) -> MatchReplay {
        let config = ReplayConfig()
        return MatchReplay(
            court: MatchReplay.Court(config: config), gravityMS2: 9.81,
            video: MatchReplay.Video(fps: 30, durationS: 60, width: 1920, height: 1080), rallies: rallies,
            synthetic: false,
            camera: MatchReplay.Camera(positionM: CourtVector(x: 3, y: -9, z: 5), forward: CourtVector(x: 0, y: 1, z: 0),
                                       up: CourtVector(x: 0, y: 0, z: 1), verticalFovDeg: 40, aspect: 16.0 / 9,
                                       focalEstimated: true, cornerErrorPx: 0),
            players: players, playerRateHz: 10, ball: ball, events: events,
            quality: MatchReplay.Quality(ballObservationsUsed: 1, ballFittedS: 0, ballApproximateS: 0,
                                         ballBridgedS: 0, ballTimeFraction: 0, playerCount: players.count,
                                         warnings: []))
    }

    private func piece(_ t0: Double, _ t1: Double, z: Double = 1, vz: Double = 0,
                       quality: MatchReplay.FlightQuality = .fitted) -> MatchReplay.BallPiece {
        MatchReplay.BallPiece(t0: t0, t1: t1, p0: CourtVector(x: 3, y: 2, z: z), v0: CourtVector(x: 0, y: 10, z: vz),
                              quality: quality)
    }

    func testTheBallFliesUnderGravityAndNeverBelowTheCourt() throws {
        // Given out of order: the timeline sorts its pieces.
        let timeline = ReplayTimeline(replay(ball: [piece(2, 3, z: 0.2), piece(0, 1, z: 1, vz: 4)]))
        let ball = try XCTUnwrap(timeline.ball(at: 0.5))
        XCTAssertEqual(ball.position.x, 3, accuracy: 1e-12)
        XCTAssertEqual(ball.position.y, 7, accuracy: 1e-12)
        XCTAssertEqual(ball.position.z, 1 + 4 * 0.5 - 0.5 * 9.81 * 0.25, accuracy: 1e-12)
        XCTAssertEqual(ball.quality, .fitted)
        XCTAssertNil(timeline.ball(at: 1.5), "no flight placed between the pieces")
        XCTAssertNil(timeline.ball(at: -0.1))
        XCTAssertNil(timeline.ball(at: .nan))
        // 0.2 m up with no upward speed, it falls through the court within the piece: clamped to it.
        XCTAssertEqual(try XCTUnwrap(timeline.ball(at: 2.9)).position.z, 0)
    }

    func testTheTrailBreaksWhereTheBallWasntPlacedAndWhereItsEstimateChanges() {
        let timeline = ReplayTimeline(replay(ball: [
            piece(0, 1), piece(1, 1.5, quality: .bridged), piece(2, 3),
        ]))
        let runs = timeline.trail(endingAt: 2.5, length: 3.5, step: 0.1)
        XCTAssertEqual(runs.map { $0.first?.estimated }, [false, true, false])
        XCTAssertEqual(runs[0].last?.position, runs[1].first?.position, "the joint is in both runs")
        XCTAssertEqual(runs[2].last?.age, 0)
        XCTAssertEqual(runs[2].last?.position, timeline.ball(at: 2.5)?.position, "the trail ends at the ball")
        XCTAssertEqual(runs[0].first?.age ?? 0, 2.5, accuracy: 1e-9)
    }

    func testPlayersMoveBetweenSamplesAndDisappearWhereUnseen() throws {
        let player = MatchReplay.Player(
            id: "near-1", side: .near, label: "Near left", heightM: 1.7, coverage: 0.5, distanceM: 1,
            samples: [CourtPoint(x: 1, y: 1), CourtPoint(x: 2, y: 3), nil, nil, CourtPoint(x: 4, y: 4)])
        let timeline = ReplayTimeline(replay(players: [player]))
        let between = try XCTUnwrap(timeline.position(of: player, at: 0.05))
        XCTAssertEqual(between.x, 1.5, accuracy: 1e-12)
        XCTAssertEqual(between.y, 2, accuracy: 1e-12)
        // Next to an unseen sample, the seen one holds.
        XCTAssertEqual(timeline.position(of: player, at: 0.15), CourtPoint(x: 2, y: 3))
        XCTAssertNil(timeline.position(of: player, at: 0.25))
        XCTAssertEqual(timeline.position(of: player, at: 0.4), CourtPoint(x: 4, y: 4))
        XCTAssertNil(timeline.position(of: player, at: 0.6), "past the last sample")
        XCTAssertNil(timeline.position(of: player, at: -1))
    }

    func testCaptionsSayWhatJustHappened() {
        let player = MatchReplay.Player(id: "far-1", side: .far, label: "Far right", heightM: 1.8, coverage: 1,
                                        distanceM: 0, samples: [])
        let timeline = ReplayTimeline(replay(
            ball: [piece(10, 14)],
            events: [.hit(at: 10.2, player: "far-1"), .netCrossing(at: 11),
                     .bounce(at: 12.5, court: CourtPoint(x: 6.15, y: 9), call: .out, nearLine: true),
                     .bounce(at: 13.9, court: CourtPoint(x: 3, y: 3), call: .inBounds, nearLine: false),
                     .hit(at: 30, player: nil)],
            rallies: [MatchReplay.Rally(id: 2, startS: 10, endS: 15, shots: 1),
                      MatchReplay.Rally(id: 3, startS: 36, endS: 50, shots: 0)], players: [player]))
        XCTAssertEqual(timeline.caption(at: 10.1, ballShown: true, playing: true), "Rally 2 · 1 shot")
        XCTAssertEqual(timeline.caption(at: 36.1, ballShown: true, playing: true), "Rally 3 · no shots tracked")
        XCTAssertEqual(timeline.caption(at: 10.5, ballShown: true, playing: true), "Possible hit · Far right")
        XCTAssertEqual(timeline.caption(at: 11.3, ballShown: true, playing: true), "Over the net")
        XCTAssertEqual(timeline.caption(at: 12.6, ballShown: true, playing: true), "Bounce · Out · close to the line")
        XCTAssertEqual(timeline.caption(at: 14, ballShown: true, playing: true), "Bounce · In")
        XCTAssertEqual(timeline.caption(at: 30.1, ballShown: false, playing: true), "Possible hit")
        XCTAssertNil(timeline.caption(at: 12.3, ballShown: true, playing: true))
        // Long after any flight, in a rally: only while playing, and only when the game has some.
        XCTAssertEqual(timeline.caption(at: 40, ballShown: false, playing: true), "Ball not tracked here")
        XCTAssertNil(timeline.caption(at: 40, ballShown: false, playing: false))
        XCTAssertNil(ReplayTimeline(replay()).caption(at: 40, ballShown: false, playing: true))
        // Between rallies the ball is out of play, not lost.
        XCTAssertNil(timeline.caption(at: 25, ballShown: false, playing: true))
        // Without rallies, anywhere.
        let unsegmented = ReplayTimeline(replay(ball: [piece(10, 14)]))
        XCTAssertEqual(unsegmented.caption(at: 25, ballShown: false, playing: true), "Ball not tracked here")
    }

    func testShotsCountTheRallysNetCrossingsSoFar() throws {
        let timeline = ReplayTimeline(replay(
            events: [.netCrossing(at: 5), .netCrossing(at: 11), .netCrossing(at: 12.5), .netCrossing(at: 30)],
            rallies: [MatchReplay.Rally(id: 1, startS: 10, endS: 15, shots: 2)]))
        let shots = try XCTUnwrap(timeline.shots(at: 12))
        XCTAssertEqual(shots.crossings, [11, 12.5])
        XCTAssertEqual(shots.crossed, 1)
        XCTAssertEqual(timeline.shots(at: 15)?.crossed, 2)
        XCTAssertNil(timeline.shots(at: 20), "between rallies")
    }

    func testRallyJumpsGoJustBeforeTheNextOrPreviousStart() {
        let rallies = [MatchReplay.Rally(id: 1, startS: 7, endS: 19, shots: 7),
                       MatchReplay.Rally(id: 2, startS: 28, endS: 35, shots: 4)]
        let timeline = ReplayTimeline(replay(rallies: rallies))
        XCTAssertEqual(timeline.jumpTarget(.next, from: 0), 6.6)
        XCTAssertEqual(timeline.jumpTarget(.next, from: 6.6), 27.6, "a start within 0.6 s counts as reached")
        XCTAssertNil(timeline.jumpTarget(.next, from: 28))
        XCTAssertEqual(timeline.jumpTarget(.previous, from: 30), 27.6, "back to the start of this rally")
        XCTAssertEqual(timeline.jumpTarget(.previous, from: 28.5), 6.6, "within 1.2 s of its start, to the one before")
        XCTAssertEqual(timeline.jumpTarget(.previous, from: 5), 0)
        XCTAssertNil(timeline.jumpTarget(.previous, from: 0))
        XCTAssertEqual(timeline.firstAction, 6.5)
    }

    func testWithoutRalliesJumpsGoToBurstsOfFlight() {
        let timeline = ReplayTimeline(replay(ball: [piece(3, 4), piece(4, 5), piece(5.2, 6), piece(9, 10)]))
        XCTAssertEqual(timeline.starts, [3, 9], "flight within 1.5 s of the last continues a burst")
        XCTAssertEqual(timeline.firstAction, 2.5)
    }

    func testTheNetSagsFromThePostsToTheCentre() {
        let court = MatchReplay.Court(config: ReplayConfig())
        XCTAssertEqual(court.netTop(atX: court.widthM / 2), 0.864, accuracy: 1e-12)
        XCTAssertEqual(court.netTop(atX: -0.3048), 0.914, accuracy: 1e-12)
        XCTAssertEqual(court.netTop(atX: court.widthM + 0.3048), 0.914, accuracy: 1e-12)
    }

    func testReplayJSONRoundTrips() throws {
        let original = replay(
            ball: [piece(0, 1), MatchReplay.BallPiece(t0: 1, t1: 2, p0: CourtVector(x: 1, y: 2, z: 3),
                                                      v0: CourtVector(x: 0, y: 0, z: 0), quality: .approximate,
                                                      observations: 4, rmsPx: 1.5)],
            events: [.hit(at: 0.5, player: nil), .netCrossing(at: 0.7),
                     .bounce(at: 1.5, court: CourtPoint(x: 1, y: 2), call: .inBounds, nearLine: false)],
            rallies: [MatchReplay.Rally(id: 1, startS: 0, endS: 2, shots: 1)])
        let data = try MatchReplay.encoder.encode(original)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"gravity_m_s2\":9.81"), text)
        XCTAssertTrue(text.contains("\"player\":null"), "a hit without a player says so, as replay.py writes it")
        XCTAssertEqual(try MatchReplay.decoder.decode(MatchReplay.self, from: data), original)
    }
}

import Foundation
import XCTest
@testable import VantageKit

/// Rebuilds the 3D replay of real on-device detections (two clips analyzed by `vantage-analyze`,
/// and a portrait game analyzed by the app) with the court corners marked on them, and requires
/// the desktop replay.py's: the camera, every player sample, the ball's flight pieces, the events
/// and the quality numbers. replay.py rounds when it writes JSON and ReplayBuilder doesn't, so each
/// number must agree to the rounding replay.py wrote (half a unit in its last place, plus 1e-9).
/// Regenerate the fixtures with tools/coreml/make_replay_fixtures.py.
final class ReplayBuilderParityTests: XCTestCase {
    static let names = ["replay-indoor-doubles", "replay-outdoor-webcam", "replay-portrait"]

    struct Fixture: Decodable {
        let name: String
        let config: ReplayConfig
        let width: Int
        let height: Int
        let fps: Double
        let corners: [[Double]]
        let frames: [Frame]
        let expected: MatchReplay

        /// [time, balls, paddles, players]; detections are [x1, y1, x2, y2, confidence].
        struct Frame: Decodable {
            let time: Double
            let detections: [Detection]

            init(from decoder: Decoder) throws {
                var row = try decoder.unkeyedContainer()
                time = try row.decode(Double.self)
                var detections: [Detection] = []
                for classID in [DetectionClass.ball, DetectionClass.paddle, DetectionClass.player] {
                    detections += try row.decode([[Double]].self).map {
                        Detection(classID: classID, confidence: $0[4], box: Array($0[0 ..< 4]))
                    }
                }
                self.detections = detections
            }
        }

        var frameDetections: [FrameDetections] {
            frames.map {
                FrameDetections(timeSeconds: $0.time, width: Double(width), height: Double(height),
                                inferenceMilliseconds: 0, detections: $0.detections)
            }
        }

        var calibration: CourtCalibration {
            CourtCalibration(width: width, height: height, corners: corners.map { PixelPoint(x: $0[0], y: $0[1]) })
        }

        /// The fixture's game as the app builds its replay: the timeline of its detections, and the
        /// stats computed from the same frames and corners.
        func replay() throws -> MatchReplay {
            let frames = frameDetections
            let stats = try GameStats.compute(frames: frames, calibration: calibration)
            return try ReplayBuilder.build(timeline: DetectionTimeline(frames: frames), calibration: calibration,
                                           stats: stats)
        }
    }

    static func fixtures() throws -> [Fixture] {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        return try names.map {
            try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: folder.appending(path: "\($0).json")))
        }
    }

    func testFixturesPresent() throws {
        let fixtures = try Self.fixtures()
        XCTAssertEqual(fixtures.map(\.name), Self.names)
        // Between them: players on both sides, fitted, approximate and bridged flight, bounces and
        // net crossings, and a portrait (rolled) camera.
        XCTAssertTrue(fixtures.contains { $0.expected.players.count == 4 })
        for quality in [MatchReplay.FlightQuality.fitted, .approximate, .bridged] {
            XCTAssertTrue(fixtures.contains { $0.expected.ball.contains { $0.quality == quality } }, "\(quality)")
        }
        XCTAssertTrue(fixtures.contains { $0.expected.events.contains { $0.type == .bounce } })
        XCTAssertTrue(fixtures.contains { $0.expected.events.contains { $0.type == .netCrossing } })
    }

    /// The Swift defaults must equal the desktop config.py values the fixtures were made with.
    func testDefaultConfigMatchesDesktop() throws {
        for fixture in try Self.fixtures() {
            XCTAssertEqual(fixture.config, ReplayConfig(), "config drift vs desktop (\(fixture.name))")
        }
    }

    func testReplayMatchesPython() throws {
        for fixture in try Self.fixtures() {
            let comparison = Comparison(try fixture.replay(), fixture.expected)
            XCTAssertTrue(comparison.mismatches.isEmpty, "\(fixture.name): \(comparison.mismatches.count) mismatches\n"
                          + comparison.mismatches.prefix(20).joined(separator: "\n"))
        }
    }

    /// The replay encodes to replay.py's keys, so a phone replay reads like a desktop one.
    func testReplayJSONHasTheDesktopKeys() throws {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        for fixture in try Self.fixtures() {
            let raw = try JSONSerialization.jsonObject(
                with: Data(contentsOf: folder.appending(path: "\(fixture.name).json"))) as? [String: Any]
            let python = try XCTUnwrap(raw?["expected"])
            let swift = try JSONSerialization.jsonObject(with: MatchReplay.encoder.encode(try fixture.replay()))
            XCTAssertEqual(StatsEngineParityTests.keyPaths(swift), StatsEngineParityTests.keyPaths(python), fixture.name)
        }
    }

    /// Field-by-field differences between the Swift replay and replay.py's JSON: text, flags and
    /// counts exactly, numbers within the rounding replay.py applied.
    struct Comparison {
        private(set) var mismatches: [String] = []

        init(_ swift: MatchReplay, _ python: MatchReplay) {
            same("version", swift.version, python.version)
            same("measurement_type", swift.measurementType, python.measurementType)
            same("court", swift.court, python.court)
            same("gravity_m_s2", swift.gravityMS2, python.gravityMS2)
            same("video", swift.video, python.video)
            same("rallies", swift.rallies, python.rallies)
            same("synthetic", swift.synthetic, python.synthetic)
            same("player_rate_hz", swift.playerRateHz, python.playerRateHz)
            compareCamera(swift.camera, python.camera)
            comparePlayers(swift.players, python.players)
            compareBall(swift.ball, python.ball)
            compareEvents(swift.events, python.events)
            let (q, r) = (swift.quality, python.quality)
            near("quality.ball_observations_used", q.ballObservationsUsed, r.ballObservationsUsed, digits: 3)
            near("quality.ball_fitted_s", q.ballFittedS, r.ballFittedS, digits: 2)
            near("quality.ball_approximate_s", q.ballApproximateS, r.ballApproximateS, digits: 2)
            near("quality.ball_bridged_s", q.ballBridgedS, r.ballBridgedS, digits: 2)
            near("quality.ball_time_fraction", q.ballTimeFraction, r.ballTimeFraction, digits: 3)
            same("quality.player_count", q.playerCount, r.playerCount)
            same("quality.warnings", q.warnings, r.warnings)
        }

        private mutating func compareCamera(_ swift: MatchReplay.Camera, _ python: MatchReplay.Camera) {
            near("camera.position_m", swift.positionM, python.positionM, digits: 3)
            near("camera.forward", swift.forward, python.forward, digits: 4)
            near("camera.up", swift.up, python.up, digits: 4)
            near("camera.vertical_fov_deg", swift.verticalFovDeg, python.verticalFovDeg, digits: 2)
            near("camera.aspect", swift.aspect, python.aspect, digits: 4)
            same("camera.focal_estimated", swift.focalEstimated, python.focalEstimated)
            near("camera.corner_error_px", swift.cornerErrorPx, python.cornerErrorPx, digits: 2)
        }

        private mutating func comparePlayers(_ swift: [MatchReplay.Player], _ python: [MatchReplay.Player]) {
            same("players.count", swift.count, python.count)
            for (a, b) in zip(swift, python) {
                let name = "players[\(b.id)]"
                same("\(name).id", a.id, b.id)
                same("\(name).side", a.side, b.side)
                same("\(name).label", a.label, b.label)
                near("players.height_m", a.heightM, b.heightM, digits: 2)
                near("players.coverage", a.coverage, b.coverage, digits: 3)
                near("players.distance_m", a.distanceM, b.distanceM, digits: 1)
                same("\(name).samples.count", a.samples.count, b.samples.count)
                same("\(name).samples nil pattern", a.samples.map { $0 == nil }, b.samples.map { $0 == nil })
                for (s, p) in zip(a.samples, b.samples) {
                    guard let s, let p else { continue }
                    near("players.samples", s.x, p.x, digits: 2)
                    near("players.samples", s.y, p.y, digits: 2)
                }
            }
        }

        private mutating func compareBall(_ swift: [MatchReplay.BallPiece], _ python: [MatchReplay.BallPiece]) {
            same("ball.count", swift.count, python.count)
            same("ball qualities", swift.map(\.quality), python.map(\.quality))
            same("ball observations", swift.map(\.observations), python.map(\.observations))
            for (a, b) in zip(swift, python) {
                near("ball.t0", a.t0, b.t0, digits: 4)
                near("ball.t1", a.t1, b.t1, digits: 4)
                near("ball.p0", a.p0, b.p0, digits: 3)
                near("ball.v0", a.v0, b.v0, digits: 3)
                same("ball[\(b.t0)].rms_px is present", a.rmsPx == nil, b.rmsPx == nil)
                if let s = a.rmsPx, let p = b.rmsPx { near("ball.rms_px", s, p, digits: 2) }
            }
        }

        private mutating func compareEvents(_ swift: [MatchReplay.Event], _ python: [MatchReplay.Event]) {
            same("events.count", swift.count, python.count)
            for (a, b) in zip(swift, python) {
                let name = "events[\(b.timeS)]"
                same("\(name).type", a.type, b.type)
                same("\(name).time_s", a.timeS, b.timeS)
                same("\(name).call", a.call, b.call)
                same("\(name).near_line", a.nearLine, b.nearLine)
                same("\(name).player", a.player, b.player)
                same("\(name).court_m is present", a.courtM == nil, b.courtM == nil)
                // Rounded to the millimetre on both sides, since the ball's arcs are pinned to it.
                if let s = a.courtM, let p = b.courtM {
                    near("events.court_m", s.x, p.x, digits: nil)
                    near("events.court_m", s.y, p.y, digits: nil)
                }
            }
        }

        private mutating func same<T: Equatable>(_ name: String, _ a: T, _ b: T) {
            if a != b { mismatches.append("\(name): swift \(a) python \(b)") }
        }

        /// Within half a unit of the `digits`-th decimal (exactly, give or take 1e-9, for nil).
        private mutating func near(_ name: String, _ a: Double, _ b: Double, digits: Int?) {
            let tolerance = digits.map { 0.5 * pow(10, -Double($0)) } ?? 0
            if !(abs(a - b) <= tolerance + 1e-9) { mismatches.append("\(name): swift \(a) python \(b)") }
        }

        private mutating func near(_ name: String, _ a: CourtVector, _ b: CourtVector, digits: Int) {
            near(name, a.x, b.x, digits: digits)
            near(name, a.y, b.y, digits: digits)
            near(name, a.z, b.z, digits: digits)
        }
    }
}

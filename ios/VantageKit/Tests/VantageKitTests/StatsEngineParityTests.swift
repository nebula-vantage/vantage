import Foundation
import XCTest
@testable import VantageKit

/// Replays real on-device detections (two full clips) with the court corners marked on them and
/// requires the desktop Python pipeline's results: OpenCV's homography, the per-frame
/// trajectory, speeds, bounces, crossings, rallies and every stats.json number.
/// Regenerate fixtures with tools/coreml/make_stats_fixtures.py.
final class StatsEngineParityTests: XCTestCase {
    struct Fixture: Decodable {
        let name: String
        let config: StatsConfig
        let width: Int
        let height: Int
        let fps: Double
        let corners: [[Double]]
        let frames: [Frame]
        let expected: Expected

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
                        Detection(classID: classID, confidence: $0[4], box: Array($0[0..<4]))
                    }
                }
                self.detections = detections
            }
        }

        struct Expected: Decodable {
            let homography: [[Double]]
            let trajectory: [Sample?]
            /// [frame index, fit improvement] of every bounce candidate, before the cooldown.
            let bounceCandidates: [[Double]]
            /// [frame index, filtered speed km/h, duration s]
            let speeds: [[Double]]
            let stats: GameStats
        }

        /// [source, segment, track, pixel x, pixel y, court x, court y]; no court is null.
        struct Sample: Decodable {
            let source: String
            let segment: Int
            let track: Int
            let pixel: PixelPoint
            let court: CourtPoint?

            init(from decoder: Decoder) throws {
                var row = try decoder.unkeyedContainer()
                source = try row.decode(String.self)
                segment = try row.decode(Int.self)
                track = try row.decode(Int.self)
                pixel = PixelPoint(x: try row.decode(Double.self), y: try row.decode(Double.self))
                let x = try row.decodeIfPresent(Double.self), y = try row.decodeIfPresent(Double.self)
                court = x.flatMap { x in y.map { CourtPoint(x: x, y: $0) } }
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
    }

    static func fixtures() throws -> [Fixture] {
        let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("stats-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        // Snake-case keys are the stats.json's; the config's camel-case Swift names pass through.
        return try files.map { try GameStats.decoder.decode(Fixture.self, from: Data(contentsOf: $0)) }
    }

    /// The pipeline's intermediate results for one fixture, as GameStats.compute builds them.
    struct Run {
        let homography: CourtHomography
        let records: [FrameRecord]
        let samples: [TrajectorySample?]
        let bounces: [Bounce]

        init(_ fixture: Fixture) throws {
            homography = try CourtHomography(calibration: fixture.calibration)
            records = StatsEngine.records(frames: fixture.frameDetections, homography: homography,
                                          config: StatsConfig())
            let width = Double(fixture.width), height = Double(fixture.height)
            samples = BallPhysics.trajectory(records: records, homography: homography, width: width, height: height,
                                             config: StatsConfig())
            bounces = BallPhysics.bounces(records: records, samples: samples, homography: homography, width: width,
                                          height: height, config: StatsConfig())
        }
    }

    func testFixturesPresent() throws {
        XCTAssertGreaterThanOrEqual(try Self.fixtures().count, 2)
    }

    /// The Swift defaults must equal the desktop config.py values the fixtures were made with.
    func testDefaultConfigMatchesDesktop() throws {
        for fixture in try Self.fixtures() {
            XCTAssertEqual(fixture.config, StatsConfig(), "config drift vs desktop (\(fixture.name))")
        }
    }

    func testHomographyMatchesOpenCV() throws {
        for fixture in try Self.fixtures() {
            let matrix = try CourtHomography(calibration: fixture.calibration).matrix
            let expected = fixture.expected.homography.flatMap { $0 }
            let scale = expected.map(abs).max()!
            let worst = zip(matrix, expected).map { abs($0 - $1) / scale }.max()!
            XCTAssertLessThanOrEqual(worst, 1e-9, "\(fixture.name): homography differs from cv2 by \(worst)")
        }
    }

    func testTrajectoryMatchesPython() throws {
        for fixture in try Self.fixtures() {
            let run = try Run(fixture)
            XCTAssertEqual(run.samples.count, fixture.expected.trajectory.count, fixture.name)
            var mismatches: [String] = []
            for (index, (swift, python)) in zip(run.samples, fixture.expected.trajectory).enumerated() {
                switch (swift, python) {
                case (nil, nil): continue
                case let (swift?, python?):
                    let sourceCode = String(swift.source.rawValue.prefix(1))
                    if (sourceCode, swift.segmentID, swift.trackID) != (python.source, python.segment, python.track) {
                        mismatches.append("frame \(index): swift \(swift) python \(python)")
                    } else if !close(swift.pixel, python.pixel, 1e-6) || !close(swift.court, python.court, 1e-6) {
                        mismatches.append("frame \(index): swift \(swift.pixel) \(String(describing: swift.court)) "
                                          + "python \(python.pixel) \(String(describing: python.court))")
                    }
                default:
                    mismatches.append("frame \(index): swift \(String(describing: swift)) "
                                      + "python \(String(describing: python))")
                }
            }
            XCTAssertTrue(mismatches.isEmpty, "\(fixture.name): \(mismatches.count) mismatches\n"
                          + mismatches.prefix(10).joined(separator: "\n"))
        }
    }

    func testBounceCandidatesMatchPython() throws {
        for fixture in try Self.fixtures() {
            let run = try Run(fixture)
            var everyCandidate = StatsConfig()
            everyCandidate.bounceCooldownSeconds = 0
            let candidates = BallPhysics.bounces(records: run.records, samples: run.samples,
                                                 homography: run.homography, width: Double(fixture.width),
                                                 height: Double(fixture.height), config: everyCandidate)
            let expected = fixture.expected.bounceCandidates
            XCTAssertEqual(candidates.map(\.frameIndex), expected.map { Int($0[0]) }, fixture.name)
            for (swift, python) in zip(candidates, expected) {
                XCTAssertEqual(swift.fitImprovement, python[1], accuracy: 1e-6, "\(fixture.name) frame \(swift.frameIndex)")
            }
        }
    }

    func testBouncesMatchPython() throws {
        for fixture in try Self.fixtures() {
            let run = try Run(fixture)
            let expected = fixture.expected.stats.inOutCalls
            XCTAssertEqual(run.bounces.map(\.frameIndex), expected.map(\.frameIndex), fixture.name)
            for (swift, python) in zip(run.bounces, expected) {
                XCTAssertEqual(swift.timeS, python.timeS, fixture.name)
                XCTAssertEqual(swift.pixel, python.pixel, fixture.name)
                XCTAssertEqual(swift.call, python.call, "\(fixture.name) frame \(python.frameIndex)")
                XCTAssertEqual(swift.qualityFlags, python.qualityFlags, "\(fixture.name) frame \(python.frameIndex)")
                XCTAssertTrue(close(swift.court, python.court, 1e-6), "\(fixture.name): \(swift.court) \(python.court)")
                XCTAssertEqual(swift.fitImprovement, python.fitImprovement, accuracy: 1e-6, fixture.name)
            }
        }
    }

    func testSpeedSeriesMatchesPython() throws {
        for fixture in try Self.fixtures() {
            let run = try Run(fixture)
            let (speeds, durations) = StatsEngine.speedSeries(run.samples, config: StatsConfig())
            let measured = speeds.indices.filter { speeds[$0] != nil }
            XCTAssertEqual(measured, fixture.expected.speeds.map { Int($0[0]) }, fixture.name)
            XCTAssertEqual(durations.indices.filter { durations[$0] != 0 }, measured, fixture.name)
            for row in fixture.expected.speeds where speeds.indices.contains(Int(row[0])) {
                let index = Int(row[0])
                XCTAssertEqual(speeds[index] ?? .nan, row[1], accuracy: 1e-6, "\(fixture.name) frame \(index)")
                XCTAssertEqual(durations[index], row[2], "\(fixture.name) frame \(index)")
            }
        }
    }

    func testCrossingsAndRalliesMatchPython() throws {
        for fixture in try Self.fixtures() {
            let run = try Run(fixture)
            let (speeds, _) = StatsEngine.speedSeries(run.samples, config: StatsConfig())
            let crossings = StatsEngine.crossingEvents(run.samples, config: StatsConfig())
            XCTAssertEqual(crossings, fixture.expected.stats.crossingEvents, fixture.name)
            let rallies = StatsEngine.segmentRallies(records: run.records, samples: run.samples, crossings: crossings,
                                                     speeds: speeds, config: StatsConfig())
            XCTAssertEqual(rallies, fixture.expected.stats.rallies.map {
                RallySpan(id: $0.id, startS: $0.startS, endS: $0.endS, crossingTimesS: $0.crossingTimesS)
            }, fixture.name)
        }
    }

    func testStatsMatchPython() throws {
        for fixture in try Self.fixtures() {
            let stats = try GameStats.compute(frames: fixture.frameDetections, calibration: fixture.calibration)
            let differences = Self.differences(stats, fixture.expected.stats, tolerance: 1e-6)
            XCTAssertTrue(differences.isEmpty, "\(fixture.name):\n" + differences.joined(separator: "\n"))
            XCTAssertEqual(stats.video.fps, fixture.fps, "\(fixture.name): fps estimate")
        }
    }

    /// stats.json written on the phone has the desktop's keys (a null value may be left out).
    func testStatsJSONHasTheDesktopKeys() throws {
        for fixture in try Self.fixtures() {
            let folder = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
            let raw = try JSONSerialization.jsonObject(
                with: Data(contentsOf: folder.appending(path: "\(fixture.name).json"))) as? [String: Any]
            let python = try XCTUnwrap((raw?["expected"] as? [String: Any])?["stats"] as? [String: Any])
            let stats = try GameStats.compute(frames: fixture.frameDetections, calibration: fixture.calibration)
            let swift = try XCTUnwrap(JSONSerialization.jsonObject(with: GameStats.encoder.encode(stats))
                                      as? [String: Any])
            XCTAssertEqual(Self.keyPaths(swift), Self.keyPaths(python), fixture.name)
            let decoded = try GameStats.decoder.decode(GameStats.self, from: GameStats.encoder.encode(stats))
            XCTAssertEqual(decoded, stats, "\(fixture.name): stats.json round trip")
        }
    }

    // MARK: - Comparison helpers

    private func close(_ a: PixelPoint, _ b: PixelPoint, _ tolerance: Double) -> Bool {
        abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
    }

    private func close(_ a: CourtPoint?, _ b: CourtPoint?, _ tolerance: Double) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case let (a?, b?): return abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
        default: return false
        }
    }

    /// Every key path in a JSON object, through arrays; keys with null values are left out.
    static func keyPaths(_ value: Any, prefix: String = "") -> Set<String> {
        if let object = value as? [String: Any] {
            return object.reduce(into: Set<String>()) { paths, entry in
                guard !(entry.value is NSNull) else { return }
                let path = prefix + "." + entry.key
                paths.insert(path)
                paths.formUnion(keyPaths(entry.value, prefix: path))
            }
        }
        if let array = value as? [Any] {
            return array.reduce(into: Set<String>()) { $0.formUnion(keyPaths($1, prefix: prefix + "[]")) }
        }
        return []
    }

    /// Field-by-field differences: counts, flags, frame indices and text exactly, measurements
    /// within `tolerance`.
    static func differences(_ swift: GameStats, _ python: GameStats, tolerance: Double) -> [String] {
        var out: [String] = []
        func same<T: Equatable>(_ name: String, _ a: T, _ b: T) {
            if a != b { out.append("\(name): swift \(a) python \(b)") }
        }
        func near(_ name: String, _ a: Double?, _ b: Double?) {
            switch (a, b) {
            case (nil, nil): return
            case let (a?, b?) where abs(a - b) <= tolerance: return
            default: out.append("\(name): swift \(String(describing: a)) python \(String(describing: b))")
            }
        }
        same("schema_version", swift.schemaVersion, python.schemaVersion)
        same("video.width", swift.video.width, python.video.width)
        same("video.height", swift.video.height, python.video.height)
        near("video.fps", swift.video.fps, python.video.fps)
        same("video.frame_count", swift.video.frameCount, python.video.frameCount)
        near("video.duration_s", swift.video.durationS, python.video.durationS)
        same("rally_count", swift.rallyCount, python.rallyCount)
        same("shot_count", swift.shotCount, python.shotCount)
        same("crossing_events", swift.crossingEvents, python.crossingEvents)
        same("shots_per_rally", swift.shotsPerRally, python.shotsPerRally)
        same("longest_rally", swift.longestRally, python.longestRally)
        near("avg_ball_speed_kmh", swift.avgBallSpeedKmh, python.avgBallSpeedKmh)
        same("bounce_candidate_count", swift.bounceCandidateCount, python.bounceCandidateCount)
        same("in_out_calls.count", swift.inOutCalls.count, python.inOutCalls.count)
        for (i, (a, b)) in zip(swift.inOutCalls, python.inOutCalls).enumerated() {
            let name = "in_out_calls[\(i)]"
            same("\(name).frame_index", a.frameIndex, b.frameIndex)
            same("\(name).time_s", a.timeS, b.timeS)
            same("\(name).pixel", a.pixel, b.pixel)
            near("\(name).court.x", a.court.x, b.court.x)
            near("\(name).court.y", a.court.y, b.court.y)
            same("\(name).call", a.call, b.call)
            near("\(name).fit_improvement", a.fitImprovement, b.fitImprovement)
            same("\(name).quality_flags", a.qualityFlags, b.qualityFlags)
        }
        same("rallies.count", swift.rallies.count, python.rallies.count)
        for (i, (a, b)) in zip(swift.rallies, python.rallies).enumerated() {
            let name = "rallies[\(i)]"
            same("\(name).id", a.id, b.id)
            same("\(name).start_s", a.startS, b.startS)
            same("\(name).end_s", a.endS, b.endS)
            same("\(name).crossing_times_s", a.crossingTimesS, b.crossingTimesS)
            same("\(name).shots", a.shots, b.shots)
            near("\(name).duration_s", a.durationS, b.durationS)
            near("\(name).ball_observation_coverage", a.ballObservationCoverage, b.ballObservationCoverage)
            same("\(name).quality_flags", a.qualityFlags, b.qualityFlags)
        }
        let (t, u) = (swift.trackingSummary, python.trackingSummary)
        near("tracking_summary.player_detection_coverage", t.playerDetectionCoverage, u.playerDetectionCoverage)
        same("tracking_summary.frames_with_players", t.framesWithPlayers, u.framesWithPlayers)
        same("tracking_summary.max_simultaneous_player_detections", t.maxSimultaneousPlayerDetections,
             u.maxSimultaneousPlayerDetections)
        same("tracking_summary.player_track_count", t.playerTrackCount, u.playerTrackCount)
        same("tracking_summary.player_tracks", t.playerTracks, u.playerTracks)
        same("tracking_summary.ball_track_count", t.ballTrackCount, u.ballTrackCount)
        near("tracking_summary.longest_contiguous_ball_observation_s", t.longestContiguousBallObservationS,
             u.longestContiguousBallObservationS)
        let (q, r) = (swift.quality, python.quality)
        same("quality.status", q.status, r.status)
        near("quality.ball_detection_coverage", q.ballDetectionCoverage, r.ballDetectionCoverage)
        same("quality.observed_frames", q.observedFrames, r.observedFrames)
        same("quality.interpolated_frames", q.interpolatedFrames, r.interpolatedFrames)
        same("quality.coasted_frames", q.coastedFrames, r.coastedFrames)
        near("quality.interpolation_fraction", q.interpolationFraction, r.interpolationFraction)
        near("quality.valid_speed_duration_s", q.validSpeedDurationS, r.validSpeedDurationS)
        near("quality.valid_speed_coverage", q.validSpeedCoverage, r.validSpeedCoverage)
        same("quality.measurement_type", q.measurementType, r.measurementType)
        same("quality.warnings", q.warnings, r.warnings)
        same("motion", swift.motion, python.motion)
        return out
    }
}

import XCTest
@testable import VantageKit

/// The saved playback track must open as the same overlay the detections give: the same frames at
/// the same times, the same boxes to draw (to Float32 precision), the same tracked and gap-filled
/// ball, and the same frame lookups and trails. Checked on the real on-device runs of the stats
/// fixtures.
final class PlaybackTrackTests: XCTestCase {
    private func timelines() throws -> [(name: String, frames: [FrameDetections], timeline: DetectionTimeline)] {
        try StatsEngineParityTests.fixtures().map { fixture in
            (fixture.name, fixture.frameDetections, DetectionTimeline(frames: fixture.frameDetections))
        }
    }

    func testSavedTrackOpensAsTheSameOverlay() throws {
        for (name, frames, timeline) in try timelines() {
            let data = try XCTUnwrap(PlaybackTrack.encode(timeline), name)
            let saved = try PlaybackTrack.decode(data)
            XCTAssertEqual(saved.frames.map(\.timeSeconds), timeline.frames.map(\.timeSeconds), name)
            XCTAssertEqual(saved.frameInterval, timeline.frameInterval, name)
            XCTAssertEqual(saved.trackedFrameCount, timeline.trackedFrameCount, name)
            XCTAssertEqual(saved.trackCount, timeline.trackCount, name)
            XCTAssertGreaterThan(timeline.trackedFrameCount, 0, "\(name): the fixture should have a tracked ball")

            for index in timeline.frames.indices {
                let original = timeline.frames[index], loaded = saved.frames[index]
                XCTAssertEqual(loaded.width, original.width)
                XCTAssertEqual(loaded.height, original.height)
                // Everything the video draws: players and paddles, then the tracked ball.
                var drawn = original.detections.filter { $0.classID != DetectionClass.ball }
                let sample = timeline.ballSamples[index], loadedSample = saved.ballSamples[index]
                if let sample, sample.source == .observed {
                    drawn.append(try XCTUnwrap(original.balls.first { $0.center == sample.center }))
                }
                XCTAssertEqual(loaded.detections.count, drawn.count, "\(name) frame \(index)")
                for (a, b) in zip(loaded.detections, drawn) {
                    XCTAssertEqual(a.classID, b.classID)
                    XCTAssertEqual(a.confidence, b.confidence, accuracy: 1e-6)
                    for (x, y) in zip(a.box, b.box) { XCTAssertEqual(x, y, accuracy: 1e-3) }
                }

                XCTAssertEqual(loadedSample == nil, sample == nil, "\(name) frame \(index)")
                guard let sample, let loadedSample else { continue }
                XCTAssertEqual(loadedSample.frameIndex, sample.frameIndex)
                XCTAssertEqual(loadedSample.time, sample.time)
                XCTAssertEqual(loadedSample.trackID, sample.trackID)
                XCTAssertEqual(loadedSample.source, sample.source)
                XCTAssertEqual(loadedSample.center.x, sample.center.x, accuracy: 1e-3)
                XCTAssertEqual(loadedSample.center.y, sample.center.y, accuracy: 1e-3)
                XCTAssertEqual(loadedSample.confidence == nil, sample.confidence == nil)
                if loadedSample.source == .observed {
                    // The overlay sizes the ball's ring from its box, found by its centre.
                    XCTAssertNotNil(loaded.balls.first { $0.center == loadedSample.center })
                }
            }

            // Lookups by time, on frames, between them and past the ends, and the trails.
            let times = timeline.frames.map(\.timeSeconds)
            var probes = [times[0] - 1, times[times.count - 1] + 1]
            for (a, b) in zip(times, times.dropFirst()) { probes += [a, a + (b - a) * 0.3, a + (b - a) * 0.8] }
            for time in probes {
                XCTAssertEqual(saved.frameIndex(at: time), timeline.frameIndex(at: time), "\(name) at \(time)")
            }
            for index in stride(from: 0, to: times.count, by: 7) {
                let a = saved.ballTrail(endingAt: index, window: 0.5), b = timeline.ballTrail(endingAt: index, window: 0.5)
                XCTAssertEqual(a.map(\.source), b.map(\.source))
                XCTAssertEqual(a.map(\.recency), b.map(\.recency))
            }

            // A fraction of what detections.jsonl takes for the same frames.
            let encoder = JSONEncoder()
            let jsonl = try frames.reduce(0) { $0 + (try encoder.encode($1)).count + 1 }
            XCTAssertLessThan(data.count * 3, jsonl, "\(name): \(data.count) bytes against \(jsonl) in JSONL")
        }
    }

    /// The tracks the parity fixtures give, saved: the tracker's on their raw ball candidates, and
    /// the stats fixtures' whole frames (players and paddles too).
    private func fixtureTracks() throws -> Data {
        var bytes = Data()
        for fixture in try BallTrackerParityTests.fixtures() {
            let frames = fixture.frames.map { frame in
                FrameDetections(timeSeconds: frame.t, width: fixture.width, height: fixture.height,
                                inferenceMilliseconds: 0, detections: frame.candidates.map {
                                    Detection(classID: DetectionClass.ball, confidence: $0[4], box: Array($0[0..<4]))
                                })
            }
            bytes.append(try XCTUnwrap(PlaybackTrack.encode(DetectionTimeline(frames: frames)), fixture.name))
        }
        for fixture in try StatsEngineParityTests.fixtures() {
            bytes.append(try XCTUnwrap(PlaybackTrack.encode(DetectionTimeline(frames: fixture.frameDetections)),
                                       fixture.name))
        }
        return bytes
    }

    /// Saved tracks are rebuilt only when their version or the tracker's settings change, so a
    /// change to the tracker's code, its gap filling, the boxes kept or the layout has to bump
    /// `PlaybackTrack.version`. This fails until it does, naming the checksum to add for it.
    func testSavedTracksChangeOnlyWithTheirVersion() throws {
        XCTAssertEqual(PlaybackTrack.fixtureChecksums.keys.max(), PlaybackTrack.version,
                       "Each PlaybackTrack.version needs its fixture checksum, the newest being the current version.")
        let checksum = PlaybackTrack.checksum(try fixtureTracks())
        XCTAssertEqual(checksum, PlaybackTrack.fixtureChecksums[PlaybackTrack.version], """
            What a saved playback track holds has changed (the ball tracker, its gap filling, the boxes \
            kept or the layout), so tracks saved before would no longer match the stats. Bump \
            PlaybackTrack.version and add its checksum to fixtureChecksums: 0x\(String(checksum, radix: 16)).
            """)
    }

    func testStaleOrDamagedTracksDontOpen() throws {
        let timeline = try XCTUnwrap(timelines().first).timeline
        let data = try XCTUnwrap(PlaybackTrack.encode(timeline))

        var tuned = BallTrackerConfig()
        tuned.interpolateGapSeconds = 0.25
        XCTAssertThrowsError(try PlaybackTrack.decode(data, config: tuned)) {
            XCTAssertEqual($0 as? PlaybackTrack.Failure, .stale)
        }
        var otherVersion = data
        otherVersion[otherVersion.startIndex + 4] &+= 1
        XCTAssertThrowsError(try PlaybackTrack.decode(otherVersion)) { XCTAssertEqual($0 as? PlaybackTrack.Failure, .stale) }
        XCTAssertThrowsError(try PlaybackTrack.decode(Data("{\"frames\": []}".utf8))) {
            XCTAssertEqual($0 as? PlaybackTrack.Failure, .stale)
        }
        XCTAssertThrowsError(try PlaybackTrack.decode(data.dropLast(5))) {
            XCTAssertEqual($0 as? PlaybackTrack.Failure, .damaged)
        }
        XCTAssertThrowsError(try PlaybackTrack.decode(data + Data([0]))) {
            XCTAssertEqual($0 as? PlaybackTrack.Failure, .damaged)
        }
        // A frame count the data can't hold.
        var huge = data
        huge.replaceSubrange((huge.startIndex + 14)..<(huge.startIndex + 18), with: [0xFF, 0xFF, 0xFF, 0x7F])
        XCTAssertThrowsError(try PlaybackTrack.decode(huge)) { XCTAssertEqual($0 as? PlaybackTrack.Failure, .damaged) }
        // Frames out of time order: the second frame's time set before the first's.
        var shuffled = data
        let firstTime = shuffled.startIndex + 34
        let secondTime = firstTime + 8 + 2 + 1 + frameBallBytes(timeline, 0) + timeline.frames[0].detections
            .filter { $0.classID != DetectionClass.ball }.count * 21 + (isObserved(timeline, 0) ? 21 : 0)
        shuffled.replaceSubrange(secondTime..<(secondTime + 8), with: withUnsafeBytes(of: (-1.0).bitPattern.littleEndian) { Data($0) })
        XCTAssertThrowsError(try PlaybackTrack.decode(shuffled)) {
            XCTAssertEqual($0 as? PlaybackTrack.Failure, .damaged)
        }
    }

    private func isObserved(_ timeline: DetectionTimeline, _ index: Int) -> Bool {
        timeline.ballSamples[index]?.source == .observed
    }

    /// Bytes of a frame's ball record after its kind byte.
    private func frameBallBytes(_ timeline: DetectionTimeline, _ index: Int) -> Int {
        switch timeline.ballSamples[index]?.source {
        case nil: 0
        case .observed: 4 + 2
        case .interpolated: 4 + 16
        }
    }

    func testOpeningBuildsTheTrackOnceThenReadsIt() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let frames = try XCTUnwrap(timelines().first).frames
        let detections = folder.appending(path: "detections.jsonl"), saved = folder.appending(path: PlaybackTrack.fileName)
        let encoder = JSONEncoder()
        try frames.map { String(decoding: try encoder.encode($0), as: UTF8.self) }.joined(separator: "\n")
            .write(to: detections, atomically: true, encoding: .utf8)

        // A game analyzed before playback tracks existed: built from its detections, then saved.
        XCTAssertNil(PlaybackTrack.load(saved))
        let first = try PlaybackTrack.timeline(detections: detections, saved: saved)
        XCTAssertEqual(first.frames.count, frames.count)
        XCTAssertNotNil(PlaybackTrack.load(saved))

        // From then on the saved track is enough on its own.
        try FileManager.default.removeItem(at: detections)
        let second = try PlaybackTrack.timeline(detections: detections, saved: saved)
        XCTAssertEqual(second.trackedFrameCount, first.trackedFrameCount)
        XCTAssertEqual(second.frames.map(\.timeSeconds), first.frames.map(\.timeSeconds))

        // A damaged one is rebuilt from the detections, or fails without them.
        try Data([1, 2, 3]).write(to: saved)
        XCTAssertThrowsError(try PlaybackTrack.timeline(detections: detections, saved: saved))
    }

    /// The analyzer builds the track frame by frame from its own tracking; that must save exactly
    /// what building it from the detections afterwards would, and track the same ball on each frame.
    func testTrackBuiltDuringAnalysisMatchesTheDetections() throws {
        var runs: [(String, [FrameDetections])] = try timelines().map { ($0.name, $0.frames) }
        for fixture in try BallTrackerParityTests.fixtures() {
            runs.append((fixture.name, fixture.frames.map { frame in
                FrameDetections(timeSeconds: frame.t, width: fixture.width, height: fixture.height,
                                inferenceMilliseconds: 0, detections: frame.candidates.map {
                                    Detection(classID: DetectionClass.ball, confidence: $0[4], box: Array($0[0..<4]))
                                })
            }))
        }
        for (name, frames) in runs {
            var builder = PlaybackTrackBuilder()
            let selected = frames.map { builder.add($0) }
            XCTAssertEqual(selected, BallTrajectory.track(frames), name)
            let built = try XCTUnwrap(builder.timeline(), name)
            XCTAssertEqual(PlaybackTrack.encode(built), PlaybackTrack.encode(DetectionTimeline(frames: frames)), name)

            // Tracking alone, as the Mac tool asks for, keeps no frames.
            var trackingOnly = PlaybackTrackBuilder(keepsFrames: false)
            XCTAssertEqual(frames.map { trackingOnly.add($0) }, selected, name)
            XCTAssertNil(trackingOnly.timeline())
        }
    }

    func testFramesOutOfTimeOrderAreLeftToTheDetections() throws {
        let frames = try XCTUnwrap(timelines().first).frames
        var builder = PlaybackTrackBuilder()
        for frame in frames.prefix(10) { builder.add(frame) }
        builder.add(frames[3])
        XCTAssertNil(builder.timeline())
        XCTAssertNil(PlaybackTrackBuilder().timeline())
    }

    func testKeepingDetectionsLeavesTheBallAlone() throws {
        let timeline = try XCTUnwrap(timelines().first).timeline
        let withoutPlayers = timeline.keepingDetections { $0.classID != DetectionClass.player }
        XCTAssertEqual(withoutPlayers.ballSamples, timeline.ballSamples)
        XCTAssertEqual(withoutPlayers.trackedFrameCount, timeline.trackedFrameCount)
        XCTAssertFalse(withoutPlayers.frames.contains { $0.detections.contains { $0.classID == DetectionClass.player } })
        XCTAssertTrue(timeline.frames.contains { $0.detections.contains { $0.classID == DetectionClass.player } })
    }
}

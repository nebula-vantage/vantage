import CoreGraphics
import Foundation

/// What a game's video draws, saved once (`playback.bin`, beside detections.jsonl) so opening the
/// game doesn't decode every detection and track the ball again: each frame's time, the boxes the
/// video draws (players, paddles and the tracked ball) and the ball's tracked and gap-filled
/// positions, in a few hundred kilobytes rather than detections.jsonl's megabyte or more.
///
/// It's a cache of what `DetectionTimeline` derives from the detections, so it never decides
/// anything itself: a file that's missing (games analyzed before it existed), damaged, of another
/// format version or made with other `BallTrackerConfig` values doesn't load, and the caller
/// rebuilds it from detections.jsonl. Raw ball candidates and detector timings aren't kept; debug
/// playback and the stats still read detections.jsonl.
///
/// Layout, little-endian: a header (`magic`, `version`, the tracker fingerprint, the frame count
/// and size), then per frame its time (Float64), detection count (UInt16), ball kind (UInt8: 0
/// none, 1 tracked, 2 gap-filled) with the track ID (Int32) and, for a tracked ball, the index of
/// its detection (UInt16) or, gap-filled, its centre (2 × Float64); then each detection's class
/// (UInt8), confidence and box (Float32).
public enum PlaybackTrack {
    public static let fileName = "playback.bin"
    static let magic: UInt32 = 0x4B52_5456  // "VTRK"
    static let version: UInt16 = 1
    /// What the parity fixtures' tracks hash to with each version (PlaybackTrackTests): add one
    /// for each new version, never edit one. A saved track is only rebuilt when its version or the
    /// tracker's settings change, so anything else that changes what a track holds (the ball
    /// tracker or its gap filling, the boxes kept, the layout) must come with a new version, or
    /// games would keep showing old tracks beside stats measured with the new code. That test fails
    /// until it does.
    static let fixtureChecksums: [UInt16: UInt64] = [1: 0xe159_c94a_331a_256e]

    public enum Failure: Error, Equatable {
        /// Not a playback track, a newer or older format, or made with other tracker settings.
        case stale
        case damaged
    }

    /// The overlay data of `timeline`, or nil when it can't be kept in this form (frames of
    /// different sizes, or too many detections in one frame); the timeline itself still works.
    public static func encode(_ timeline: DetectionTimeline, config: BallTrackerConfig = .init()) -> Data? {
        let frames = timeline.frames
        let width = frames.first?.width ?? 0, height = frames.first?.height ?? 0
        guard frames.allSatisfy({ $0.width == width && $0.height == height }),
              frames.count <= Int(UInt32.max) else { return nil }
        var writer = Writer()
        writer.append(magic)
        writer.append(version)
        writer.append(fingerprint(of: config))
        writer.append(UInt32(frames.count))
        writer.append(width)
        writer.append(height)
        /// A frame's ball record: none, the tracked ball (its box is the frame's detection at
        /// `index`), or a gap-filled position.
        enum Ball {
            case none
            case tracked(trackID: Int, index: Int)
            case filled(trackID: Int, center: CGPoint)
        }
        for (index, frame) in frames.enumerated() {
            var kept = frame.detections.filter { $0.classID == DetectionClass.player || $0.classID == DetectionClass.paddle }
            let ball: Ball
            switch timeline.ballSamples[index] {
            case nil:
                ball = .none
            case let sample? where sample.source == .observed:
                // The tracked ball's own box, for the size of its ring.
                guard let box = frame.balls.first(where: { $0.center == sample.center }) else { return nil }
                ball = .tracked(trackID: sample.trackID, index: kept.count)
                kept.append(box)
            case let sample?:
                ball = .filled(trackID: sample.trackID, center: sample.center)
            }
            guard kept.count <= Int(UInt16.max), kept.allSatisfy({ (0...255).contains($0.classID) && $0.box.count == 4 })
            else { return nil }
            writer.append(frame.timeSeconds)
            writer.append(UInt16(kept.count))
            switch ball {
            case .none:
                writer.append(UInt8(0))
            case let .tracked(trackID, index):
                writer.append(UInt8(1))
                writer.append(Int32(clamping: trackID))
                writer.append(UInt16(index))
            case let .filled(trackID, center):
                writer.append(UInt8(2))
                writer.append(Int32(clamping: trackID))
                writer.append(Double(center.x))
                writer.append(Double(center.y))
            }
            for detection in kept {
                writer.append(UInt8(detection.classID))
                writer.append(Float(detection.confidence))
                for value in detection.box { writer.append(Float(value)) }
            }
        }
        return writer.data
    }

    /// The timeline saved in `data`. Its frames hold only what the video draws; boxes and
    /// confidences come back at Float32 precision (a ten-thousandth of a pixel on a 1080p frame).
    public static func decode(_ data: Data, config: BallTrackerConfig = .init()) throws -> DetectionTimeline {
        try data.withUnsafeBytes { try decode($0, config: config) }
    }

    private static func decode(_ bytes: UnsafeRawBufferPointer, config: BallTrackerConfig) throws -> DetectionTimeline {
        var reader = Reader(bytes: bytes)
        guard try reader.read(UInt32.self) == magic, try reader.read(UInt16.self) == version,
              try reader.read(UInt64.self) == fingerprint(of: config) else { throw Failure.stale }
        let count = Int(try reader.read(UInt32.self))
        let width = try reader.read(Double.self), height = try reader.read(Double.self)
        // Each frame takes at least 11 bytes: don't reserve room for a count the data can't hold.
        guard count <= reader.remaining / 11 else { throw Failure.damaged }
        var frames: [FrameDetections] = []
        var samples: [BallSample?] = []
        frames.reserveCapacity(count)
        samples.reserveCapacity(count)
        var previous = -Double.infinity
        for index in 0..<count {
            let time = try reader.read(Double.self)
            // In time order, as the timeline looks frames up by time.
            guard time.isFinite, time >= previous else { throw Failure.damaged }
            previous = time
            let detectionCount = Int(try reader.read(UInt16.self))
            let kind = try reader.read(UInt8.self)
            var trackID = 0, ballIndex: Int?, center: CGPoint?
            switch kind {
            case 0: break
            case 1:
                trackID = Int(try reader.read(Int32.self))
                ballIndex = Int(try reader.read(UInt16.self))
            case 2:
                trackID = Int(try reader.read(Int32.self))
                center = CGPoint(x: try reader.read(Double.self), y: try reader.read(Double.self))
            default:
                throw Failure.damaged
            }
            var detections: [Detection] = []
            detections.reserveCapacity(detectionCount)
            for _ in 0..<detectionCount {
                let classID = Int(try reader.read(UInt8.self))
                let confidence = Double(try reader.read(Float.self))
                let box = [Double(try reader.read(Float.self)), Double(try reader.read(Float.self)),
                           Double(try reader.read(Float.self)), Double(try reader.read(Float.self))]
                detections.append(Detection(classID: classID, confidence: confidence, box: box))
            }
            if let ballIndex {
                guard detections.indices.contains(ballIndex), detections[ballIndex].classID == DetectionClass.ball
                else { throw Failure.damaged }
                let ball = detections[ballIndex]
                samples.append(BallSample(frameIndex: index, time: time, center: ball.center, trackID: trackID,
                                          source: .observed, confidence: ball.confidence))
            } else if let center {
                samples.append(BallSample(frameIndex: index, time: time, center: center, trackID: trackID,
                                          source: .interpolated, confidence: nil))
            } else {
                samples.append(nil)
            }
            frames.append(FrameDetections(timeSeconds: time, width: width, height: height, inferenceMilliseconds: 0,
                                          detections: detections))
        }
        guard reader.remaining == 0 else { throw Failure.damaged }
        return DetectionTimeline(frames: frames, ballSamples: samples)
    }

    /// Saves `timeline` to `url` atomically. Returns false (and writes nothing) when `encode` can't
    /// keep it; throws when it can't be written.
    @discardableResult
    public static func save(_ timeline: DetectionTimeline, to url: URL, config: BallTrackerConfig = .init()) throws -> Bool {
        guard let data = encode(timeline, config: config) else { return false }
        try data.write(to: url, options: .atomic)
        return true
    }

    /// A run's timeline for playback: the one saved at `saved` when it can be used, otherwise built
    /// from the run's `detections` (detections.jsonl) and saved at `saved` for next time, which
    /// failing to do only means building it again then. Call off the main thread.
    public static func timeline(detections: URL, saved: URL, config: BallTrackerConfig = .init()) throws -> DetectionTimeline {
        if let timeline = load(saved, config: config) { return timeline }
        let timeline = try DetectionTimeline(contentsOf: detections, config: config)
        _ = try? save(timeline, to: saved, config: config)
        return timeline
    }

    /// The saved timeline at `url`, or nil when there's none that can be used.
    public static func load(_ url: URL, config: BallTrackerConfig = .init()) -> DetectionTimeline? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return try? decode(data, config: config)
    }

    /// Names the tracker settings a track was made with: any change to `BallTrackerConfig` (a
    /// tuned value, a new setting) makes saved tracks stale. FNV-1a over the settings' JSON.
    static func fingerprint(of config: BallTrackerConfig) -> UInt64 {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return checksum((try? encoder.encode(config)) ?? Data())
    }

    /// FNV-1a, 64 bits.
    static func checksum(_ bytes: Data) -> UInt64 {
        bytes.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    private struct Writer {
        var data = Data()

        mutating func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        mutating func append(_ value: Double) { append(value.bitPattern) }
        mutating func append(_ value: Float) { append(value.bitPattern) }
    }

    /// Reads the file's values in order straight from its bytes: a few hundred thousand of them
    /// for a long game, so no copy or range check of a `Data` per value.
    private struct Reader {
        let bytes: UnsafeRawBufferPointer
        var offset = 0

        var remaining: Int { bytes.count - offset }

        mutating func read<T: FixedWidthInteger>(_ type: T.Type) throws -> T {
            let size = MemoryLayout<T>.size
            guard remaining >= size else { throw Failure.damaged }
            let value = bytes.loadUnaligned(fromByteOffset: offset, as: T.self)
            offset += size
            return T(littleEndian: value)
        }
        mutating func read(_ type: Double.Type) throws -> Double { Double(bitPattern: try read(UInt64.self)) }
        mutating func read(_ type: Float.Type) throws -> Float { Float(bitPattern: try read(UInt32.self)) }
    }
}

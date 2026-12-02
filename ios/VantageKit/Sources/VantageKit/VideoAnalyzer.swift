import AVFoundation
import CoreImage
import CoreML
import Foundation

public struct AnalysisResult: Sendable {
    public let frames: Int
    /// Frames with at least one raw ball candidate.
    public let ballFrames: Int
    /// Frames where the ball tracker selected a measured ball.
    public let trackedBallFrames: Int
    public let averageMilliseconds: Double
    public let width: Double
    public let height: Double
    public let durationSeconds: Double
}

public actor VideoAnalyzer {
    public init() {}

    /// What the app shows when a video's frames can't be read (a damaged or partial file). Said
    /// for people, as the app shows it as is: "No frames decoded." told them nothing to do.
    static let damaged = "This video's frames can't be read. It may be damaged or incomplete; choose another video."

    /// Maps a track's preferredTransform (defined in top-left/y-down coordinates) to the
    /// equivalent image orientation. Applying the transform directly to a CIImage (y-up)
    /// rotates portrait video 180° from what AVPlayer displays.
    public static func orientation(for transform: CGAffineTransform) -> CGImagePropertyOrientation {
        switch Int((atan2(transform.b, transform.a) * 180 / .pi).rounded()) {
        case 90: return .right
        case -90: return .left
        case 180, -180: return .down
        default: return .up
        }
    }

    /// Writes one `FrameDetections` JSON line per decoded frame to `destination` and, given
    /// `playbackDestination`, the game's playback track there once every frame is in, from this
    /// analysis's own ball tracking (`PlaybackTrackBuilder`), so it needn't be made again from the
    /// detections. Both files are removed if analysis fails or is cancelled. A track that can't be
    /// saved (frames out of time order, a full disk) is left out: opening the game makes it then.
    public func analyze(video: URL, model: URL, destination: URL, playbackDestination: URL? = nil,
                        computeUnits: MLComputeUnits = Detector.defaultComputeUnits,
                        progress: @Sendable (Double) async -> Void) async throws -> AnalysisResult {
        let detector = try Detector(url: model, computeUnits: computeUnits)
        let asset = AVURLAsset(url: video)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw AnalysisError.message("This file has no video in it. Choose another video.")
        }
        let orientation = VideoAnalyzer.orientation(for: try await track.load(.preferredTransform))
        let duration = try await asset.load(.duration).seconds
        let reader = try AVAssetReader(asset: asset)
        // BGRA, decoded by VideoToolbox as before: a YUV frame converted by Core Image instead
        // would change the pixels the model sees, and with them the detections.
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        // Frames are only read, so the decoder's own buffer will do: no copy of each frame.
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw AnalysisError.message("This video's format can't be analyzed. Choose another video.") }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? AnalysisError.message(Self.damaged) }
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let file = try FileHandle(forWritingTo: destination)
        defer { try? file.close(); reader.cancelReading() }
        var frames = 0, ballFrames = 0, trackedBallFrames = 0
        // Tracks the ball for `trackedBallFrames` and keeps what the playback track needs.
        var playback = PlaybackTrackBuilder(keepsFrames: playbackDestination != nil)
        var totalMilliseconds = 0.0
        var size = CGSize.zero
        let encoder = JSONEncoder()
        do {
            while let sample = output.copyNextSampleBuffer() {
                try Task.checkCancellation()
                guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                guard time.isFinite else { throw AnalysisError.message(Self.damaged) }
                let record: FrameDetections = try autoreleasepool {
                    let image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
                    let start = CFAbsoluteTimeGetCurrent()
                    let detections = try detector.detect(image)
                    return FrameDetections(timeSeconds: time, width: image.extent.width, height: image.extent.height,
                        inferenceMilliseconds: (CFAbsoluteTimeGetCurrent()-start)*1000, detections: detections)
                }
                size = CGSize(width: record.width, height: record.height)
                try file.write(contentsOf: encoder.encode(record))
                try file.write(contentsOf: Data([10]))
                frames += 1
                ballFrames += record.balls.isEmpty ? 0 : 1
                // Non-increasing timestamps only skip tracking for that frame.
                trackedBallFrames += playback.add(record) == nil ? 0 : 1
                totalMilliseconds += record.inferenceMilliseconds
                if frames.isMultiple(of: 10) { await progress(duration > 0 ? min(1, max(0, time/duration)) : 0) }
            }
            guard reader.status == .completed else { throw reader.error ?? AnalysisError.message(Self.damaged) }
            guard frames > 0 else { throw AnalysisError.message(Self.damaged) }
            if let playbackDestination, let timeline = playback.timeline() {
                try Task.checkCancellation()
                _ = try? PlaybackTrack.save(timeline, to: playbackDestination)
            }
            await progress(1)
            return AnalysisResult(frames: frames, ballFrames: ballFrames, trackedBallFrames: trackedBallFrames,
                                  averageMilliseconds: totalMilliseconds/Double(frames),
                                  width: size.width, height: size.height, durationSeconds: duration)
        } catch {
            // Never present a truncated run as a completed export.
            try? FileManager.default.removeItem(at: destination)
            if let playbackDestination { try? FileManager.default.removeItem(at: playbackDestination) }
            throw error
        }
    }
}

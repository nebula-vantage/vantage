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

// Internal injection seam keeps checkpoint/decoder integration tests independent of GPU/models.
protocol FrameDetecting { func detect(_ image: CIImage) throws -> [Detection] }
extension Detector: FrameDetecting {}

public actor VideoAnalyzer {
  private let makeDetector: @Sendable (URL, MLComputeUnits) throws -> any FrameDetecting

  public init() { makeDetector = { try Detector(url: $0, computeUnits: $1) } }

  init(makeDetector: @escaping @Sendable (URL, MLComputeUnits) throws -> any FrameDetecting) {
    self.makeDetector = makeDetector
  }

  /// Capture transforms use top-left/y-down coordinates; CIImage uses y-up.
  public static func orientation(for transform: CGAffineTransform) -> CGImagePropertyOrientation {
    switch Int((atan2(transform.b, transform.a) * 180 / .pi).rounded()) {
    case 90: return .right
    case -90: return .left
    case 180, -180: return .down
    default: return .up
    }
  }

  private static func startReader(
    asset: AVURLAsset, track: AVAssetTrack, duration: Double, resumeTime: Double?
  ) async throws -> (AVAssetReader, AVAssetReaderTrackOutput, CGImagePropertyOrientation) {
    let reader = try AVAssetReader(asset: asset)
    let orientation = Self.orientation(for: try await track.load(.preferredTransform))
    // Keep main's BGRA decoder output so the model sees the same pixel values.
    let output = AVAssetReaderTrackOutput(
      track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    output.alwaysCopiesSampleData = false
    guard reader.canAdd(output) else { throw AnalysisError.message("Unsupported video format.") }
    reader.add(output)
    if let resumeTime {
      let start = CMTime(seconds: resumeTime, preferredTimescale: 600_000)
      reader.timeRange = CMTimeRange(
        start: start,
        duration: CMTimeSubtract(CMTime(seconds: duration, preferredTimescale: 600_000), start))
    }
    guard reader.startReading() else { throw reader.error ?? AnalysisError.message("Cannot decode video.") }
    return (reader, output, orientation)
  }

  /// Complete JSONL is published only at EOF. With resume enabled, cancellation leaves a
  /// recoverable journal; committed frames are replayed through the tracker, not the model.
  /// Default fresh analyses keep the old cancellation contract (no partial output retained).
  public func analyze(
    video: URL, model: URL, destination: URL, playbackDestination: URL? = nil,
    resume: Bool = false, computeUnits: MLComputeUnits = Detector.defaultComputeUnits,
    progress: @Sendable (Double) async -> Void
  ) async throws -> AnalysisResult {
    let identity = try DetectionJournal.Identity.inspect(
      video: video, model: model, analyzer: "playback-v1-(computeUnits.rawValue)")
    let journal = try DetectionJournal(destination: destination, identity: identity, resume: resume)
    var completed = false
    defer {
      try? journal.close()
      if !resume && !completed { journal.discard() }
    }
    let asset = AVURLAsset(url: video)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
      throw AnalysisError.message("No video track found.")
    }
    let duration = try await asset.load(.duration).seconds
    guard duration.isFinite, duration > 0 else {
      throw AnalysisError.message("Invalid video duration.")
    }
    var playback = PlaybackTrackBuilder(keepsFrames: playbackDestination != nil)
    var frames = 0
    var ballFrames = 0
    var trackedBallFrames = 0
    var totalMilliseconds = 0.0
    var size = CGSize.zero
    func accumulate(_ record: FrameDetections) {
      let selected = playback.add(record)
      frames += 1
      ballFrames += record.balls.isEmpty ? 0 : 1
      trackedBallFrames += selected == nil ? 0 : 1
      totalMilliseconds += record.inferenceMilliseconds
      size = CGSize(width: record.width, height: record.height)
    }
    for record in journal.records {
      try Task.checkCancellation()
      accumulate(record)
    }
    await progress(journal.records.last.map { min(1, $0.timeSeconds / duration) } ?? 0)
    func result() -> AnalysisResult {
      AnalysisResult(
        frames: frames, ballFrames: ballFrames, trackedBallFrames: trackedBallFrames,
        averageMilliseconds: frames > 0 ? totalMilliseconds / Double(frames) : 0,
        width: size.width, height: size.height, durationSeconds: duration)
    }
    func savePlayback() throws {
      if let playbackDestination, let timeline = playback.timeline() {
        try Task.checkCancellation()
        _ = try? PlaybackTrack.save(timeline, to: playbackDestination)
      }
    }
    if journal.reusedCompletedOutput {
      try Task.checkCancellation()
      guard frames > 0 else {
        throw AnalysisError.message(
          "The saved analysis contains no decoded frames. Restart analysis to retry.")
      }
      try savePlayback()
      await progress(1)
      completed = true
      return result()
    }
    let (reader, output, orientation) = try await Self.startReader(
      asset: asset, track: track, duration: duration, resumeTime: journal.records.last?.timeSeconds)
    defer { reader.cancelReading() }
    do {
      let detector = try makeDetector(model, computeUnits)
      var lastTime = journal.records.last?.timeSeconds ?? -Double.infinity
      while let sample = output.copyNextSampleBuffer() {
        try Task.checkCancellation()
        guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
        let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
        guard time.isFinite, time >= 0 else { throw AnalysisError.message("Invalid video timestamp.") }
        // A seek can decode the already-committed boundary frame. Never append it twice.
        guard time > lastTime else { continue }
        let record: FrameDetections = try autoreleasepool {
          let image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
          let start = CFAbsoluteTimeGetCurrent()
          let detections = try detector.detect(image)
          return FrameDetections(
            timeSeconds: time, width: image.extent.width, height: image.extent.height,
            inferenceMilliseconds: (CFAbsoluteTimeGetCurrent() - start) * 1000,
            detections: detections)
        }
        try journal.append(record)
        accumulate(record)
        lastTime = time
        if frames.isMultiple(of: 10) { await progress(min(1, max(0, time / duration))) }
      }
      try Task.checkCancellation()
      guard reader.status == .completed else {
        throw reader.error ?? AnalysisError.message("Video decoding stopped.")
      }
      guard frames > 0 else { throw AnalysisError.message("The video contains no decodable frames.") }
      try journal.finish()
      try savePlayback()
      await progress(1)
      completed = true
      return result()
    } catch {
      if !resume { journal.discard() }
      throw error
    }
  }
}

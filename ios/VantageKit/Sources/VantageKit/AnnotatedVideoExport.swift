import AVFoundation
import CoreImage
import Foundation

/// Burns saved detections into a new movie. The source and its annotations are read-only.
public enum AnnotatedVideoExport {
  public struct Options: Sendable, Equatable {
    public var players = true
    public var paddles = true
    public var ball = true
    public var includesAudio = true
    public init() {}
    public var hasOverlays: Bool { players || paddles || ball }
  }

  /// Exports in the asset's presentation timeline, like video analysis and replay. The Core Image
  /// composition applies the track's preferred transform before overlay drawing. It may resample
  /// variable-frame-rate video for export; the original file is not changed.
  public static func write(
    video: URL, detections: URL, to output: URL, options: Options = .init(),
    progress: @escaping @Sendable (Double) async -> Void
  ) async throws {
    guard output.isFileURL, !FileManager.default.fileExists(atPath: output.path),
      output.standardizedFileURL != video.standardizedFileURL
    else {
      throw AnalysisError.message("Choose a new destination for the exported video.")
    }
    guard options.hasOverlays else {
      throw AnalysisError.message("Choose at least one overlay to export.")
    }
    let asset = AVURLAsset(url: video)
    let assetDuration = try await asset.load(.duration)
    guard assetDuration.seconds.isFinite, assetDuration.seconds > 0,
      let assetVideo = try await asset.loadTracks(withMediaType: .video).first
    else {
      throw AnalysisError.message("This clip has no readable video track.")
    }
    // Video-only composition strips audio rather than leaving a muted but recoverable track.
    let input: AVAsset
    if options.includesAudio {
      input = asset
    } else {
      let silent = AVMutableComposition()
      guard
        let track = silent.addMutableTrack(
          withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
      else {
        throw AnalysisError.message("Couldn't prepare a video-only export.")
      }
      let range = try await assetVideo.load(.timeRange)
      try track.insertTimeRange(range, of: assetVideo, at: range.start)
      track.preferredTransform = try await assetVideo.load(.preferredTransform)
      input = silent
    }
    try Task.checkCancellation()
    let frames = try DetectionTimeline.load(detections)
    guard !frames.isEmpty,
      frames.allSatisfy({ frame in
        frame.timeSeconds.isFinite && frame.timeSeconds >= 0
          && frame.width.isFinite && frame.width > 0 && frame.height.isFinite && frame.height > 0
          && frame.detections.allSatisfy { $0.box.count == 4 && $0.box.allSatisfy(\.isFinite) }
      })
    else {
      throw AnalysisError.message(
        "Saved overlays are missing or invalid. Share the original video instead.")
    }
    let timeline = DetectionTimeline(frames: frames)
    let composition = try await AVVideoComposition.videoComposition(
      with: input,
      applyingCIFiltersWithHandler: { request in
        autoreleasepool {
          let image = request.sourceImage
          do {
            request.finish(
              with: try annotated(
                image, at: request.compositionTime.seconds,
                timeline: timeline, options: options), context: nil)
          } catch { request.finish(with: error) }
        }
      })
    guard
      let export = AVAssetExportSession(
        asset: input, presetName: AVAssetExportPresetHighestQuality),
      export.supportedFileTypes.contains(.mp4)
    else {
      throw AnalysisError.message(
        "An annotated MP4 isn't supported for this clip. Share the original video instead.")
    }
    export.videoComposition = composition
    export.shouldOptimizeForNetworkUse = true
    export.metadata = []
    let progressTask = Task {
      for await state in export.states(updateInterval: 0.2) {
        guard !Task.isCancelled else { break }
        if case .exporting(let value) = state { await progress(value.fractionCompleted) }
      }
    }
    defer { progressTask.cancel() }
    try Task.checkCancellation()
    do {
      try await export.export(to: output, as: .mp4)
      try Task.checkCancellation()
    } catch {
      try? FileManager.default.removeItem(at: output)
      throw error
    }
    progressTask.cancel()
    await progress(1)
  }

  static func annotated(
    _ image: CIImage, at time: Double, timeline: DetectionTimeline,
    options: Options
  ) throws -> CIImage {
    guard let index = timeline.frameIndex(at: time) else { return image }
    let frame = timeline.frames[index]
    let ball = options.ball ? timeline.ballSamples[index] : nil
    let boxes = frame.detections.filter {
      ($0.classID == DetectionClass.player && options.players)
        || ($0.classID == DetectionClass.paddle && options.paddles)
    }
    guard ball != nil || !boxes.isEmpty else { return image }
    let extent = image.extent
    guard !extent.isEmpty, !extent.isInfinite, extent.width.isFinite, extent.height.isFinite else {
      return image
    }
    // Only the transparent paint layer is lowered in resolution. The source isn't scaled.
    let cap = min(1, 1280 / max(extent.width, extent.height))
    let w = max(1, Int((extent.width * cap).rounded()))
    let h = max(1, Int((extent.height * cap).rounded()))
    let bounds = CGRect(x: 0, y: 0, width: w, height: h)
    guard
      let context = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else {
      throw AnalysisError.message("Not enough memory to render the video overlays.")
    }
    context.clear(bounds)
    let fitted = AVMakeRect(
      aspectRatio: CGSize(width: frame.width, height: frame.height), insideRect: bounds)
    let sx = fitted.width / frame.width
    let sy = fitted.height / frame.height
    func point(_ p: CGPoint) -> CGPoint {
      CGPoint(x: fitted.minX + p.x * sx, y: fitted.maxY - p.y * sy)
    }
    let line = max(1.5, CGFloat(max(w, h)) / 420)
    let yellow = CGColor(red: 1, green: 0.9, blue: 0.1, alpha: 1)
    let orange = CGColor(red: 1, green: 0.55, blue: 0.2, alpha: 1)
    context.setLineWidth(line)
    context.setLineCap(.round)
    for detection in boxes {
      let box = detection.rect
      let origin = point(CGPoint(x: box.minX, y: box.maxY))
      context.setStrokeColor(
        detection.classID == DetectionClass.player
          ? CGColor(red: 0.25, green: 1, blue: 0.35, alpha: 0.9)
          : CGColor(red: 0, green: 0.9, blue: 1, alpha: 0.9))
      context.stroke(
        CGRect(origin: origin, size: CGSize(width: box.width * sx, height: box.height * sy)))
    }
    if let ball {
      let trail = timeline.ballTrail(endingAt: index, window: 0.5)
      for (a, b) in zip(trail, trail.dropFirst()) {
        let estimated = a.source == .interpolated || b.source == .interpolated
        context.setStrokeColor(estimated ? orange : yellow)
        context.setAlpha(0.2 + 0.65 * b.recency)
        context.setLineDash(phase: 0, lengths: estimated ? [line * 2, line * 2] : [])
        context.move(to: point(a.center))
        context.addLine(to: point(b.center))
        context.strokePath()
      }
      let estimated = ball.source == .interpolated
      context.setAlpha(1)
      context.setStrokeColor(estimated ? orange : yellow)
      context.setLineDash(phase: 0, lengths: estimated ? [line * 2, line * 2] : [])
      let p = point(ball.center)
      let radius = line * 3.2
      context.strokeEllipse(
        in: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
    }
    guard let paint = context.makeImage() else {
      throw AnalysisError.message("Couldn't render a video overlay frame.")
    }
    let overlay = CIImage(cgImage: paint)
      .transformed(
        by: CGAffineTransform(scaleX: extent.width / CGFloat(w), y: extent.height / CGFloat(h))
      )
      .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
    return overlay.composited(over: image).cropped(to: extent)
  }
}

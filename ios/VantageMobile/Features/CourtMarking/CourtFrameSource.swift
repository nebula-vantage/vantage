import AVFoundation

/// Requests a display-oriented frame and its actual presentation time, not just the slider time.
struct CourtFrameSource {
    struct Clip {
        let start: Double
        let end: Double
        let step: Double
    }

    struct Frame {
        let image: CGImage
        let time: Double
        var size: CGSize { CGSize(width: image.width, height: image.height) }
    }

    let url: URL

    func clip() async throws -> Clip {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let range = try await track.load(.timeRange)
        let rate = Double(try await track.load(.nominalFrameRate))
        let step = rate.isFinite && rate > 0 ? 1 / rate : 1 / 30
        let start = range.start.seconds, end = range.end.seconds
        guard start.isFinite, end.isFinite, end > start else { throw CocoaError(.fileReadCorruptFile) }
        return Clip(start: start, end: max(start, end - step), step: step)
    }

    func frame(at seconds: Double) async throws -> Frame {
        let generator = makeGenerator()
        let time = CMTime(seconds: seconds, preferredTimescale: 600_000)
        // Ask for the actual frame containing the requested time first; tolerate nearby samples
        // on variable-frame-rate or edited videos whose timelines have short gaps.
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let result: (image: CGImage, actualTime: CMTime)
        do { result = try await generator.image(at: time) }
        catch {
            try Task.checkCancellation()
            let tolerance = CMTime(seconds: 0.15, preferredTimescale: 600)
            generator.requestedTimeToleranceBefore = tolerance
            generator.requestedTimeToleranceAfter = tolerance
            result = try await generator.image(at: time)
        }
        try Task.checkCancellation()
        return Frame(image: result.image, time: result.actualTime.seconds.isFinite ? result.actualTime.seconds : seconds)
    }

    func thumbnails(in clip: Clip, count: Int) async -> [CGImage?] {
        let generator = makeGenerator()
        generator.maximumSize = CGSize(width: 180, height: 120)
        let tolerance = CMTime(seconds: min(1.5, (clip.end - clip.start) / 12), preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var images: [CGImage?] = []
        for i in 0..<count {
            guard !Task.isCancelled else { return [] }
            let seconds = clip.start + (clip.end - clip.start) * (Double(i) + 0.5) / Double(count)
            images.append(try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image)
        }
        return images
    }

    private func makeGenerator() -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        return generator
    }
}

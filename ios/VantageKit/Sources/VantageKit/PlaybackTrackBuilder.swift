import Foundation

/// Builds a game's playback track while its frames are analyzed, from the analysis's own ball
/// tracking, so it needn't be made again from detections.jsonl afterwards. The analyzer adds each
/// frame as it's detected; this tracks its ball exactly as `BallTrajectory.track` does over the
/// same frames, and keeps only what the video draws (players, paddles and the tracked ball's box),
/// not every ball candidate, so a long game holds less than its detections.
public struct PlaybackTrackBuilder {
    private let config: BallTrackerConfig
    /// Without a track to save, only the tracking is wanted, and no frames are kept.
    private let keepsFrames: Bool
    private var tracker: BallTracker?
    private var frames: [FrameDetections] = []
    private var tracked: [TrackedBall?] = []
    /// The frames came in time order, as the timeline needs them; a video whose timestamps don't
    /// only rise is left to `DetectionTimeline`, which sorts them, by way of detections.jsonl.
    private var inOrder = true

    public init(config: BallTrackerConfig = .init(), keepsFrames: Bool = true) {
        self.config = config
        self.keepsFrames = keepsFrames
    }

    /// Adds the next analyzed frame and returns its tracked ball, or nil when there's none.
    @discardableResult
    public mutating func add(_ frame: FrameDetections) -> TrackedBall? {
        if tracker == nil { tracker = BallTracker(width: frame.width, height: frame.height, config: config) }
        if let last = frames.last, !(frame.timeSeconds > last.timeSeconds) { inOrder = false }
        // A timestamp that doesn't rise only costs that frame its ball, as in `BallTrajectory.track`.
        let ball = (try? tracker?.select(frame.balls, at: frame.timeSeconds)) ?? nil
        guard keepsFrames else { return ball }
        var drawn = frame.detections.filter { $0.classID == DetectionClass.player || $0.classID == DetectionClass.paddle }
        if let ball { drawn.append(ball.detection) }
        frames.append(FrameDetections(timeSeconds: frame.timeSeconds, width: frame.width, height: frame.height,
                                      inferenceMilliseconds: 0, detections: drawn))
        tracked.append(ball)
        return ball
    }

    /// The playback track of the frames added so far, with the tracked ball's gap-filled positions;
    /// nil without frames (or when none were kept), or when their times weren't in order.
    public func timeline() -> DetectionTimeline? {
        guard keepsFrames, inOrder, !frames.isEmpty else { return nil }
        return DetectionTimeline(frames: frames,
                                 ballSamples: BallTrajectory.samples(frames: frames, tracked: tracked, config: config))
    }
}

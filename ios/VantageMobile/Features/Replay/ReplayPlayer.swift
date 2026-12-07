import Observation
import QuartzCore
import VantageKit

/// The replay's clock: where it is, whether it's playing and how fast, ticking once a display frame
/// while it plays. Each tick moves the 3D stage to the moment, so the picture and the controls never
/// disagree; paused, nothing ticks, and the stage is redrawn only when something changes.
@MainActor @Observable
final class ReplayPlayer {
    static let speeds: [Double] = [0.25, 0.5, 1, 2]

    let timeline: ReplayTimeline
    /// Seconds into the game.
    private(set) var time: Double
    private(set) var playing = false
    private(set) var speed: Double = 1

    /// Draws each moment; set by the stage view once its scene is up.
    @ObservationIgnored var stage: ReplayStage? {
        didSet { stage?.show(time: time, playing: playing) }
    }
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var lastTimestamp: CFTimeInterval?

    init(timeline: ReplayTimeline, startAt: Double? = nil) {
        self.timeline = timeline
        time = min(max(0, startAt ?? timeline.firstAction), timeline.duration)
    }

    var duration: Double { timeline.duration }
    var atEnd: Bool { time >= duration - 1e-6 }

    func togglePlay() {
        if playing {
            playing = false
        } else {
            // Playing from the end starts over.
            if atEnd { seek(to: timeline.firstAction) }
            playing = true
        }
        lastTimestamp = nil
        link?.isPaused = !playing
        redraw()
    }

    func pause() {
        playing = false
        link?.isPaused = true
        redraw()
    }

    func seek(to target: Double) {
        guard target.isFinite else { return }
        time = min(max(0, target), duration)
        redraw()
    }

    func setSpeed(_ value: Double) {
        speed = value
        lastTimestamp = nil
    }

    func jump(_ direction: ReplayTimeline.JumpDirection) {
        guard let target = timeline.jumpTarget(direction, from: time) else { return }
        seek(to: target)
    }

    /// Ready to tick while the screen is up; stop when it goes.
    func start() {
        guard link == nil else { return }
        let link = CADisplayLink(target: DisplayLinkProxy(self), selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.isPaused = !playing
        link.add(to: .main, forMode: .common)
        self.link = link
        lastTimestamp = nil
        redraw()
    }

    func stop() {
        link?.invalidate()
        link = nil
        playing = false
    }

    fileprivate func tick(_ link: CADisplayLink) {
        let now = link.targetTimestamp
        defer { lastTimestamp = now }
        guard playing else {
            link.isPaused = true
            return
        }
        // A long stall (the app in the background) shouldn't leap ahead.
        let elapsed = min(max(0, now - (lastTimestamp ?? now)), 0.1)
        time = min(duration, time + elapsed * speed)
        if atEnd {
            playing = false
            link.isPaused = true
        }
        stage?.show(time: time, playing: playing)
    }

    /// Draws the moment again, after something but the clock changed (a toggle).
    func redraw() {
        stage?.show(time: time, playing: playing)
    }
}

/// CADisplayLink holds its target strongly; this breaks the cycle with the player.
private final class DisplayLinkProxy {
    weak var player: ReplayPlayer?

    init(_ player: ReplayPlayer) { self.player = player }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let player else {
            link.invalidate()
            return
        }
        player.tick(link)
    }
}

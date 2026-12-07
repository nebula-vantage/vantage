#if DEBUG
import Foundation

/// A scripted walk through the sample game's replay for demo recordings (`-replayDemo`, debug
/// builds only): the longest rally through every camera view, with a stretch in slow motion and a
/// turn around the court by hand, then a skip ahead to a later rally. Each step is what a tap would
/// do, so the controls show it as they would. It fits rally 3 (44-66 s), so the slow motion and the
/// turn happen while the ball is in play.
@MainActor
enum ReplayDemoTour {
    static func run(session: ReplaySession, choose: @escaping (ReplayView3D) -> Void,
                    turn: @escaping (Double) -> Void) async {
        let player = session.player
        func wait(_ seconds: Double) async -> Bool {
            try? await Task.sleep(for: .seconds(seconds))
            return !Task.isCancelled
        }
        // Rally 3, 14 shots, from just before its serve.
        player.seek(to: 43.4)
        guard await wait(1.2) else { return }
        player.togglePlay()
        guard await wait(4.5) else { return }
        choose(.overhead)
        guard await wait(4.5) else { return }
        choose(.sideline)
        guard await wait(1) else { return }
        // Slow motion from the side, to watch the ball clear the net.
        player.setSpeed(0.5)
        guard await wait(5) else { return }
        player.setSpeed(1)
        choose(.original)
        guard await wait(4) else { return }
        // A slow turn around the court, as a drag would.
        turn(70)
        guard await wait(5) else { return }
        choose(.angled)
        guard await wait(2) else { return }
        // On past the short rally 4 to rally 5, as two taps of Next rally.
        player.jump(.next)
        guard await wait(0.5) else { return }
        player.jump(.next)
        guard await wait(8) else { return }
        player.pause()
    }
}
#endif

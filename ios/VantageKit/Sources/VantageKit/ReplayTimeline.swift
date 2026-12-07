import Foundation

/// A `MatchReplay` ready to play: the ball, players and events at any moment, as the web's
/// replay.js reads them (`ballAt`, `playerAt`, `captionAt`, the rally jumps), so the iPhone's 3D
/// replay shows the same thing at the same time. UI-free; the app draws it.
public struct ReplayTimeline: Sendable {
    public let replay: MatchReplay
    /// The video's length, at least a tenth of a second.
    public let duration: Double
    /// Flight pieces in time order.
    public let pieces: [MatchReplay.BallPiece]
    /// Events in time order (ties keep their order).
    public let events: [MatchReplay.Event]
    /// Where the previous and next jumps land: rally starts, or bursts of ball flight when the
    /// analysis found no rallies (replay.js `exchanges`).
    public let starts: [Double]
    /// Net crossings, in time order.
    public let crossings: [Double]

    /// How long an event's caption stays up (replay.js CAPTION_S).
    public static let captionSeconds = 1.2

    public init(_ replay: MatchReplay) {
        self.replay = replay
        duration = max(0.1, replay.video.durationS.isFinite ? replay.video.durationS : 0)
        pieces = replay.ball.enumerated()
            .sorted { ($0.element.t0, $0.offset) < ($1.element.t0, $1.offset) }
            .map(\.element)
        events = replay.events.enumerated()
            .sorted { ($0.element.timeS, $0.offset) < ($1.element.timeS, $1.offset) }
            .map(\.element)
        crossings = events.filter { $0.type == .netCrossing }.map(\.timeS)
        if !replay.rallies.isEmpty {
            starts = replay.rallies.map(\.startS)
        } else {
            var starts: [Double] = []
            var end = -Double.infinity
            for piece in pieces {
                if piece.t0 - end > 1.5 { starts.append(piece.t0) }
                end = max(end, piece.t1)
            }
            self.starts = starts
        }
    }

    // MARK: - Ball

    public struct BallState: Sendable, Equatable {
        public let position: CourtVector
        public let quality: MatchReplay.FlightQuality
    }

    /// The ball at `t`, never below the court; nil where no flight was placed.
    public func ball(at t: Double) -> BallState? {
        guard t.isFinite else { return nil }
        var low = 0, high = pieces.count - 1, found = -1
        while low <= high {
            let mid = (low + high) / 2
            if pieces[mid].t0 <= t {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        // Neighbouring pieces share their boundary, so check the one before as well.
        for index in [found, found - 1] where index >= 0 {
            let piece = pieces[index]
            if t >= piece.t0 && t <= piece.t1 {
                var position = piece.position(at: t, gravity: replay.gravityMS2)
                position.z = max(0, position.z)
                return BallState(position: position, quality: piece.quality)
            }
        }
        return nil
    }

    public struct TrailPoint: Sendable, Equatable {
        public let position: CourtVector
        /// Seconds before the end of the trail.
        public let age: Double
        public let estimated: Bool
    }

    /// The ball's path over the `length` seconds up to `t`, every `step`, ending exactly at `t`: in
    /// runs that break where no flight was placed and where its estimate changes kind (the joint is
    /// in both), as replay.js draws its trail.
    public func trail(endingAt t: Double, length: Double, step: Double = 1.0 / 60) -> [[TrailPoint]] {
        guard t.isFinite, length > 0, step > 0 else { return [] }
        let start = max(0, t - length)
        let count = Int(((t - start) / step).rounded(.down))
        var times = (0...max(0, count)).map { start + Double($0) * step }
        if let last = times.last, t - last > step * 0.01 { times.append(t) }
        var runs: [[TrailPoint]] = []
        var run: [TrailPoint] = []
        for time in times {
            guard let ball = ball(at: time) else {
                if run.count > 1 { runs.append(run) }
                run = []
                continue
            }
            let point = TrailPoint(position: ball.position, age: t - time, estimated: ball.quality.isEstimated)
            if let last = run.last, last.estimated != point.estimated {
                if run.count > 1 { runs.append(run) }
                run = [TrailPoint(position: last.position, age: last.age, estimated: point.estimated)]
            }
            run.append(point)
        }
        if run.count > 1 { runs.append(run) }
        return runs
    }

    // MARK: - Players

    /// Where `player` stands at `t`, between the two nearest samples; nil where unseen.
    public func position(of player: MatchReplay.Player, at t: Double) -> CourtPoint? {
        let index = t * replay.playerRateHz
        guard index.isFinite, index >= 0 else { return nil }
        let i = Int(index.rounded(.down))
        let a = i < player.samples.count ? player.samples[i] : nil
        let b = i + 1 < player.samples.count ? player.samples[i + 1] : nil
        if let a, let b {
            let f = index - Double(i)
            return CourtPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
        }
        return a ?? b
    }

    // MARK: - Rallies, shots and events

    /// The rally under way at `t`.
    public func rally(at t: Double) -> MatchReplay.Rally? {
        replay.rallies.first { t >= $0.startS && t <= $0.endS }
    }

    /// Where a rally's shots are at a moment: its net crossings, and how many the ball has made.
    public struct ShotProgress: Sendable, Equatable {
        public let rally: MatchReplay.Rally
        /// The rally's net crossings, in time order.
        public let crossings: [Double]
        /// Crossings at or before the moment.
        public let crossed: Int
    }

    public func shots(at t: Double) -> ShotProgress? {
        guard let rally = rally(at: t) else { return nil }
        let inRally = crossings.filter { $0 >= rally.startS && $0 <= rally.endS }
        return ShotProgress(rally: rally, crossings: inRally, crossed: inRally.filter { $0 <= t }.count)
    }

    /// Bounces in the `within` seconds up to `t`, newest last.
    public func bounces(before t: Double, within: Double) -> [MatchReplay.Event] {
        events.filter { $0.type == .bounce && $0.courtM != nil && $0.timeS <= t && $0.timeS > t - within }
    }

    /// The latest event of `kind` in the `within` seconds up to `t`.
    public func latest(_ kind: MatchReplay.Event.Kind, before t: Double, within: Double) -> MatchReplay.Event? {
        events.last { $0.type == kind && $0.timeS <= t && t - $0.timeS <= within }
    }

    /// What's happening at `t`, in a few words (replay.js `captionAt`): the latest bounce, net
    /// crossing or hit for a moment after it, a rally's start, or, while playing, that the ball
    /// isn't tracked here. Unlike the web, that last one is kept to rallies when the game has any:
    /// between them the ball is out of play, not lost. Nil when there's nothing to say.
    public func caption(at t: Double, ballShown: Bool, playing: Bool) -> String? {
        if let recent = events.last(where: { $0.timeS <= t && t - $0.timeS <= Self.captionSeconds }) {
            switch recent.type {
            case .bounce:
                return "Bounce · \(recent.call == .out ? "Out" : "In")\(recent.nearLine == true ? " · close to the line" : "")"
            case .netCrossing:
                return "Over the net"
            case .hit:
                if let who = replay.players.first(where: { $0.id == recent.player }) { return "Possible hit · \(who.label)" }
                return "Possible hit"
            }
        }
        if let rally = rally(at: t), t - rally.startS < Self.captionSeconds {
            // The trained model can find a rally by sound with no crossing of the net tracked in it.
            let shots = rally.shots == 0 ? "no shots tracked" : "\(rally.shots) shot\(rally.shots == 1 ? "" : "s")"
            return "Rally \(rally.id) · \(shots)"
        }
        if !ballShown, playing, replay.rallies.isEmpty || rally(at: t) != nil,
           !pieces.contains(where: { $0.t0 > t - 2 && $0.t0 < t + 2 }) {
            return pieces.isEmpty ? nil : "Ball not tracked here"
        }
        return nil
    }

    public enum JumpDirection: Sendable { case previous, next }

    /// Where ‹ or › goes from `t` (replay.js `jumpTarget`): just before the previous or next start,
    /// else back to the beginning; nil when there's nowhere to go, as after the last rally starts.
    public func jumpTarget(_ direction: JumpDirection, from t: Double) -> Double? {
        switch direction {
        case .next:
            if let start = starts.first(where: { $0 > t + 0.6 }) { return max(0, start - 0.4) }
            return nil
        case .previous:
            if let start = starts.last(where: { $0 < t - 1.2 }) { return max(0, start - 0.4) }
            return t > 0 ? 0 : nil
        }
    }

    /// Where playback starts: half a second before the first rally, or the first flight (replay.js
    /// `firstAction`).
    public var firstAction: Double {
        let first = replay.rallies.first?.startS ?? pieces.first?.t0 ?? 0
        return max(0, first - 0.5)
    }
}

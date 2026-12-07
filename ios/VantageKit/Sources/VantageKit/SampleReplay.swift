import Foundation

/// The sample game's 3D replay: deterministic, clearly synthetic play that follows the sample
/// game's rallies, a port of replay.py's `demo_replay`, which the web's sample game shows. Four
/// players ease between keyframes (serving, then up to the kitchen line, the hitter to each
/// contact and the receiver to where the ball lands), and the ball flies ballistic arcs from each
/// contact through the net crossing to the stats' landing spots, or to generated ones. The parity
/// test compares it with the Python output (Fixtures/replay-sample.json).
public enum SampleReplay {
    public static let warning = "Synthetic sample: generated play that follows the sample game's rallies."
    /// Every generated shot passes at least this far above the net's top (replay.py
    /// DEMO_NET_CLEARANCE_M).
    static let netClearanceM = 0.15

    public static func make(stats: GameStats, config: ReplayConfig = ReplayConfig()) -> MatchReplay {
        var play = Play(stats: stats, config: config)
        for rally in stats.rallies { play.add(rally) }
        let duration = stats.video.durationS
        // numpy.arrange(0, duration, 1 / rate): i × step, ceil(duration / step) of them.
        let step = 1 / config.sampleRateHz
        let count = duration > 0 ? Int((duration / step).rounded(.up)) : 0
        let players = play.players(at: (0..<count).map { Double($0) * step })
        let ids = players.map(\.id)
        let events = play.events.enumerated()
            .sorted { ($0.element.event.timeS, $0.offset) < ($1.element.event.timeS, $1.offset) }
            .map { entry -> MatchReplay.Event in
                var event = entry.element.event
                if let slot = entry.element.slot { event.player = ids[slot] }
                return event
            }
        let shared = MatchReplay.shared(stats: stats, config: config)
        let flight = pythonSum(play.pieces.map { $0.t1 - $0.t0 })
        let width = config.courtWidthM
        return MatchReplay(
            court: shared.court, gravityMS2: config.gravityMS2, video: shared.video, rallies: shared.rallies,
            synthetic: true,
            camera: MatchReplay.Camera(
                positionM: CourtVector(x: width / 2, y: -9.5, z: 4.8),
                forward: unit(CourtVector(x: 0, y: 18, z: -4.8)), up: unit(CourtVector(x: 0, y: 4.8, z: 18)),
                verticalFovDeg: 38, aspect: rounded(16.0 / 9, 4), focalEstimated: false, cornerErrorPx: 0),
            players: players, playerRateHz: config.sampleRateHz, ball: play.pieces, events: events,
            quality: MatchReplay.Quality(
                ballObservationsUsed: 0, ballFittedS: 0, ballApproximateS: 0, ballBridgedS: 0,
                ballTimeFraction: duration > 0 ? rounded(flight / duration, 3) : 0, playerCount: 4,
                warnings: [warning]))
    }

    /// The generated play as it's built, rally by rally: each slot's keyframes, the ball's flight
    /// and the events, a hit's with the hitter's slot (named once the players are).
    private struct Play {
        let width: Double, length: Double, net: Double, gravity: Double
        let court: MatchReplay.Court
        let calls: [(time: Double, court: CourtPoint)]
        /// Where each slot waits at the kitchen line and serves or returns from. Slots 0-1 are the
        /// near team (y < net), 2-3 the far team.
        let ready: [(Double, Double)]
        let base: [(Double, Double)]
        var keys: [[Key]]
        var pieces: [MatchReplay.BallPiece] = []
        var events: [(event: MatchReplay.Event, slot: Int?)] = []

        init(stats: GameStats, config: ReplayConfig) {
            width = config.courtWidthM
            length = config.courtLengthM
            net = length / 2
            gravity = config.gravityMS2
            court = MatchReplay.Court(config: config)
            let kitchen = config.kitchenDepthM
            ready = [(1.6, net - kitchen - 0.4), (4.5, net - kitchen - 0.4), (4.5, net + kitchen + 0.4),
                     (1.6, net + kitchen + 0.4)]
            base = [(1.6, -0.3), (4.5, 0.4), (4.5, length + 0.3), (1.6, length - 0.4)]
            keys = base.map { [Key(t: 0, x: $0.0, y: $0.1)] }
            calls = stats.inOutCalls.map { ($0.timeS, $0.court) }
        }

        mutating func add(_ rally: Rally) {
            let crossings = rally.crossingTimesS
            guard !crossings.isEmpty else { return }
            for s in 0..<4 {
                keys[s].append(Key(t: max(0, rally.startS - 2), x: base[s].0, y: base[s].1))
                keys[s].append(Key(t: rally.startS, x: base[s].0, y: base[s].1))
            }
            let farFirst = rally.id.isMultiple(of: 2)
            for k in crossings.indices {
                // The hitter's side alternates every shot.
                addShot(k, of: crossings, in: rally, far: farFirst == k.isMultiple(of: 2))
            }
            for s in 0..<4 { keys[s].append(Key(t: rally.endS + 1.5, x: ready[s].0, y: ready[s].1)) }
        }

        private mutating func addShot(_ k: Int, of crossings: [Double], in rally: Rally, far: Bool) {
            let crossing = crossings[k]
            let hitter = (far ? 2 : 0) + pythonModulo(rally.id + k, 2)
            let hitTime = max(rally.startS + 0.2, crossing - 0.5)
            var (hx, hy) = keyframed(keys[hitter], at: [hitTime])[0]
            if k == 0 { (hx, hy) = base[hitter] }
            keys[hitter].append(Key(t: hitTime, x: hx, y: hy))
            keys[hitter].append(Key(t: min(hitTime + 1, rally.endS), x: ready[hitter].0, y: ready[hitter].1))
            var contact = CourtVector(x: hx + 0.35, y: hy + (far ? -0.4 : 0.4), z: 0.85)
            let bounceTime = crossing + 0.45
            var landing: CourtVector
            if let call = calls.first(where: { crossing <= $0.time && $0.time <= crossing + 1.5 }) {
                landing = CourtVector(x: call.court.x, y: call.court.y, z: 0)
            } else {
                let depth = k > 1 ? 1.2 + 0.8 * Double(pythonModulo(rally.id * 7 + k * 3, 5)) / 4 : 5.0
                let lateral = 1.0 + 4.0 * Double(pythonModulo(rally.id * 5 + k * 11, 7)) / 6
                landing = CourtVector(x: lateral, y: far ? net - depth : net + depth, z: 0)
            }
            if (landing.y > net) == far {
                // A recorded call on the hitter's own half: mirror it onto the receivers'.
                landing.y = 2 * net - landing.y
            }
            // A low contact can't always reach a deep landing over the net in the time given.
            contact.z = clearingHeight(contact, landing, span: bounceTime - hitTime)
            pieces.append(ballistic(hitTime, bounceTime, contact, landing))
            events.append((.netCrossing(at: crossing), nil))
            let inside = 0 <= landing.x && landing.x <= width && 0 <= landing.y && landing.y <= length
            events.append((.bounce(at: bounceTime, court: CourtPoint(x: landing.x, y: landing.y),
                                   call: inside ? .inBounds : .out, nearLine: false), nil))
            events.append((.hit(at: hitTime, player: nil), hitter))
            if k + 1 < crossings.count {
                let receiverSide = far ? 0 : 2
                // Slots 0-1 stand left-right; slots 2-3 right-left (see `ready`).
                let right = landing.x > width / 2
                let receiver = receiverSide + ((receiverSide == 0 ? right : !right) ? 1 : 0)
                let nextHit = max(bounceTime + 0.3, crossings[k + 1] - 0.5)
                let rx = min(max(landing.x, 0.3), width - 0.3)
                var ry = landing.y + (receiverSide == 0 ? -0.9 : 0.9)
                ry = receiverSide == 0 ? min(ry, net - 0.5) : max(ry, net + 0.5)
                keys[receiver].append(Key(t: nextHit, x: rx - 0.35, y: ry))
                let after = CourtVector(x: rx, y: ry + (receiverSide == 0 ? 0.4 : -0.4), z: 0.85)
                pieces.append(ballistic(bounceTime, nextHit, landing, after))
            } else {
                // The last ball skips away past the receivers.
                let drift = CourtVector(x: 0, y: far ? -3 : 3, z: 0)
                let tailEnd = min(rally.endS, bounceTime + 0.6)
                if tailEnd > bounceTime {
                    let roll = landing + drift * (tailEnd - bounceTime) + CourtVector(x: 0, y: 0, z: 0.05)
                    pieces.append(ballistic(bounceTime, tailEnd, landing, roll))
                }
            }
        }

        /// replay.py `_clearing_height`: the contact height at which a shot clears the net by
        /// `netClearanceM`. The flight between fixed ends over a fixed time is ballistic: where it
        /// crosses the net, its height is the contact's and the landing's weighted by how far along
        /// it is, plus gravity's lift above that straight line. So the contact is raised just
        /// enough, never lowered.
        private func clearingHeight(_ contact: CourtVector, _ landing: CourtVector, span: Double) -> Double {
            let across = landing.y - contact.y
            let share = across != 0 ? (net - contact.y) / across : -1  // Of the flight, at the net.
            guard share > 0 && share < 1 else { return contact.z }
            let tau = share * span
            let x = contact.x + (landing.x - contact.x) * share
            let lift = gravity * tau * (span - tau) / 2
            let need = (court.netTop(atX: x) + netClearanceM - landing.z * share - lift) / (1 - share)
            return max(contact.z, need)
        }

        /// replay.py `_ballistic`: the flight from `start` at `t0` to `end` at `t1`, in numpy's order
        /// of operations.
        private func ballistic(_ t0: Double, _ t1: Double, _ start: CourtVector, _ end: CourtVector)
            -> MatchReplay.BallPiece {
            let span = t1 - t0
            let drop = 0.5 * -gravity * span * span
            let velocity = CourtVector(x: ((end.x - start.x) - 0.5 * 0 * span * span) / span,
                                       y: ((end.y - start.y) - 0.5 * 0 * span * span) / span,
                                       z: ((end.z - start.z) - drop) / span)
            return MatchReplay.BallPiece(t0: t0, t1: t1, p0: start, v0: velocity, quality: .synthetic)
        }

        /// The four players at `times`, with a little idle sway so standing players don't look
        /// frozen, rounded to the centimetre as replay.py writes them (their distance is measured
        /// from the rounded positions, as there).
        func players(at times: [Double]) -> [MatchReplay.Player] {
            let labels = ["Near left", "Near right", "Far right", "Far left"]
            let ids = ["near-1", "near-2", "far-1", "far-2"]
            let heights = [1.72, 1.66, 1.78, 1.69]
            return (0..<4).map { s in
                let path = keyframed(keys[s], at: times)
                let samples = zip(path, times).map { point, t in
                    CourtPoint(x: rounded(point.0 + 0.06 * sin(1.3 * t + Double(s)), 2),
                               y: rounded(point.1 + 0.05 * cos(1.7 * t + Double(s)), 2))
                }
                let steps = zip(samples.dropFirst(), samples).map { b, a in
                    let dx = b.x - a.x, dy = b.y - a.y
                    return (dx * dx + dy * dy).squareRoot()
                }
                return MatchReplay.Player(
                    id: ids[s], side: s < 2 ? .near : .far, label: labels[s], heightM: heights[s], coverage: 1,
                    distanceM: rounded(numpySum(steps), 1), samples: samples)
            }
        }
    }

    /// A player's position at a moment: (time, x, y).
    struct Key: Comparable {
        let t: Double, x: Double, y: Double
        /// As Python sorts (time, x, y) tuples.
        static func < (a: Key, b: Key) -> Bool { (a.t, a.x, a.y) < (b.t, b.x, b.y) }
    }

    /// replay.py `_keyframed`: ease between keyframes (in time order, `times` ascending), holding
    /// the first and last positions.
    static func keyframed(_ unsorted: [Key], at times: [Double]) -> [(Double, Double)] {
        let keys = unsorted.sorted()
        var out: [(Double, Double)] = []
        out.reserveCapacity(times.count)
        var k = 0
        for t in times {
            while k + 1 < keys.count && keys[k + 1].t <= t { k += 1 }
            if k + 1 >= keys.count || t <= keys[0].t {
                let ref = t <= keys[0].t ? keys[0] : keys[keys.count - 1]
                out.append((ref.x, ref.y))
                continue
            }
            let a = keys[k], b = keys[k + 1]
            let s = b.t > a.t ? smooth((t - a.t) / (b.t - a.t)) : 1
            out.append((a.x + (b.x - a.x) * s, a.y + (b.y - a.y) * s))
        }
        return out
    }

    /// Smoothstep, clamped to [0, 1].
    static func smooth(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    /// Python's `%`, whose result takes the divisor's sign.
    private static func pythonModulo(_ a: Int, _ b: Int) -> Int { ((a % b) + b) % b }

    /// numpy's `round(value, digits)`: half to even on the scaled value (Python's own `round` on a
    /// plain float differs only at the rare exact halves).
    static func rounded(_ value: Double, _ digits: Int) -> Double {
        let scale = pow(10, Double(digits))
        return (value * scale).rounded(.toNearestOrEven) / scale
    }

    private static func unit(_ v: CourtVector) -> CourtVector {
        let length = v.length
        return CourtVector(x: rounded(v.x / length, 4), y: rounded(v.y / length, 4), z: rounded(v.z / length, 4))
    }
}

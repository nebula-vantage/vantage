import Foundation

/// The replay's players (replay.py `_player_slots` through `_players`): up to `playersPerSide`
/// court slots on each half of the court, filled frame by frame with where people's feet project
/// onto the court, then cleaned of flickers and smoothed.
///
/// A slot is a court position, not an identity. replay.py prefers to keep a slot on the ByteTrack
/// identity it followed; the phone has no player tracker, so a slot follows whoever is closest to
/// where it was, within a sprint's reach. Each foot position carries its own court-plane variance
/// (a box's bottom jitters by a few percent of its height, and a far player's depth on a low camera
/// moves metres per pixel), which weights it in a Rauch-Tung-Striebel smoother that also bridges
/// short gaps.
enum ReplayPlayers {
    /// A person on one side of the net in one frame.
    struct Candidate {
        /// Where the feet (the box's bottom middle) project onto the court, metres.
        let x: Double
        let y: Double
        let confidence: Double
        /// The box's top edge, image pixels: what the height estimate measures to.
        let top: Double
        /// Court-plane variances of the foot position along x and y, m².
        let varianceX: Double
        let varianceY: Double
    }

    /// Every slot's foot positions and their variances, per frame (NaN where the slot is empty),
    /// and the heights its boxes implied.
    struct Slots {
        var x: [[Double]]
        var y: [[Double]]
        var varianceX: [[Double]]
        var varianceY: [[Double]]
        var heights: [[Double]]

        init(slots: Int, frames: Int) {
            let empty = [[Double]](repeating: [Double](repeating: .nan, count: frames), count: slots)
            (x, y, varianceX, varianceY) = (empty, empty, empty, empty)
            heights = Array(repeating: [], count: slots)
        }
    }

    /// The frame each player sample shows: sample `i` is drawn at `i / rate` seconds, as the ball and
    /// the events are placed by their frames' own times. replay.py's frames are evenly spaced from 0
    /// (its tracks are), so it takes frame `round(i · fps / rate)` (np.arange(0, count / fps, 1 / rate),
    /// rounded half to even and kept inside the video); so does this wherever that holds, which keeps
    /// parity. A phone's video can be uneven (iPhone's low-light Auto FPS drops 30 fps to 24, frames get
    /// dropped, the first frame isn't at 0), and there the frame index drifts from the time by seconds:
    /// each sample then takes the frame nearest its time. Throws when `fps` gives no usable sampling.
    static func sampleFrames(times: [Double], fps: Double, rate: Double) throws -> [Int] {
        let count = times.count
        let step = 1 / rate
        let evenlySpaced = times.indices.allSatisfy { abs(times[$0] - Double($0) / fps) <= 0.5 / fps }
        if evenlySpaced || count == 0 || !fps.isFinite {
            let sampleCount = (Double(count) / fps / step).rounded(.up)
            guard sampleCount.isFinite, sampleCount < Double(Int32.max) else {
                throw ReplayUnavailable.reconstructionFailed
            }
            return (0..<max(0, Int(sampleCount))).map { i -> Int in
                let frame = (Double(i) * step * fps).rounded(.toNearestOrEven)
                return frame < Double(count - 1) ? Int(frame) : count - 1
            }
        }
        // Up to the last frame's end, as the even case covers count / fps seconds.
        let end = times[count - 1] + 1 / fps
        let sampleCount = (end / step).rounded(.up)
        guard sampleCount.isFinite, sampleCount < Double(Int32.max) else {
            throw ReplayUnavailable.reconstructionFailed
        }
        var frame = 0
        return (0..<max(0, Int(sampleCount))).map { i -> Int in
            let time = Double(i) * step
            while frame + 1 < count, abs(times[frame + 1] - time) <= abs(times[frame] - time) { frame += 1 }
            return frame
        }
    }

    /// The players of `rows` (frames in time order, `fps` of them a second) and the rate their
    /// positions are sampled at. Throws when `fps` gives no usable sampling (replay.py fails there too).
    static func players(rows: [ReplayRow], camera: ReplayCamera, fps: Double,
                        config: ReplayConfig) throws -> (players: [MatchReplay.Player], rateHz: Double) {
        let slots = follow(rows: rows, camera: camera, fps: fps, config: config)
        let count = rows.count
        let rate = min(config.sampleRateHz, fps)
        let sampleFrames = try sampleFrames(times: rows.map(\.time), fps: fps, rate: rate)
        let perSide = config.playersPerSide
        let low = config.playerHeightRangeM.first ?? 0, high = config.playerHeightRangeM.last ?? .infinity
        var players: [(player: MatchReplay.Player, medianX: Double)] = []
        for slot in slots.x.indices {
            let track = cleanTrack(x: slots.x[slot], y: slots.y[slot], varianceX: slots.varianceX[slot],
                                   varianceY: slots.varianceY[slot], fps: fps, config: config)
            let seen = track.x.filter { !$0.isNaN }
            let coverage = count > 0 ? Double(seen.count) / Double(count) : 0
            if coverage < config.playerMinCoverage { continue }
            let side: MatchReplay.Player.Side = slot < perSide ? .near : .far
            let height = slots.heights[slot].isEmpty ? 1.7 : numpyMedian(slots.heights[slot])
            let samples = sampleFrames.map { frame in
                track.x[frame].isNaN ? nil : CourtPoint(x: track.x[frame], y: track.y[frame])
            }
            let player = MatchReplay.Player(
                id: "\(side.rawValue)-\(slot % perSide + 1)", side: side, label: "", heightM: min(high, max(low, height)),
                coverage: coverage, distanceM: distance(track, limit: config.playerMaxSpeedMS / fps), samples: samples)
            players.append((player, numpyMedian(seen)))
        }
        return (labeled(players), rate)
    }

    /// Names the slots as the camera sees them: two on a side are its left and right (x = 0 is the
    /// near-left corner), one alone is that side's player.
    private static func labeled(_ players: [(player: MatchReplay.Player, medianX: Double)]) -> [MatchReplay.Player] {
        var named = players.map(\.player)
        for side in [MatchReplay.Player.Side.near, .far] {
            let group = players.indices.filter { players[$0].player.side == side }
                .sorted { (players[$0].medianX, $0) < (players[$1].medianX, $1) }
            let title = side == .near ? "Near" : "Far"
            for (rank, index) in group.enumerated() {
                named[index].label = group.count == 2 ? "\(title) \(rank == 0 ? "left" : "right")" : "\(title) player"
            }
        }
        return named
    }

    /// How far a cleaned track moved: the frame-to-frame steps no faster than `limit` metres a
    /// frame, summed as numpy sums them (steps into or out of a gap count nothing).
    private static func distance(_ track: (x: [Double], y: [Double]), limit: Double) -> Double {
        var steps = [Double](repeating: 0, count: max(track.x.count - 1, 0))
        for i in steps.indices {
            let dx = track.x[i + 1] - track.x[i], dy = track.y[i + 1] - track.y[i]
            let step = (dx * dx + dy * dy).squareRoot()
            steps[i] = step <= limit ? step : 0
        }
        return numpySum(steps)
    }

    // MARK: - Following people frame by frame (`_player_slots`)

    /// Where a slot last had someone.
    private struct Last {
        let frame: Int
        let x: Double
        let y: Double
    }

    /// replay.py `_player_slots`: follows up to `playersPerSide` people on each half of the court.
    static func follow(rows: [ReplayRow], camera: ReplayCamera, fps: Double, config: ReplayConfig) -> Slots {
        let perSide = config.playersPerSide
        var slots = Slots(slots: 2 * perSide, frames: rows.count)
        var last = [Last?](repeating: nil, count: 2 * perSide)
        for (frame, row) in rows.enumerated() {
            let sides = candidates(row, camera: camera, config: config)
            for side in 0..<2 {
                let sideSlots = Array(side * perSide ..< (side + 1) * perSide)
                let best = assignment(sides[side], to: sideSlots, frame: frame, last: last, fps: fps, config: config)
                for (slot, pick) in best {
                    slots.x[slot][frame] = pick.x
                    slots.y[slot][frame] = pick.y
                    slots.varianceX[slot][frame] = pick.varianceX
                    slots.varianceY[slot][frame] = pick.varianceY
                    last[slot] = Last(frame: frame, x: pick.x, y: pick.y)
                    if let height = camera.height(above: CourtPoint(x: pick.x, y: pick.y), imageRow: pick.top) {
                        slots.heights[slot].append(height)
                    }
                }
            }
        }
        return slots
    }

    /// The frame's people standing on or near the court, near side (before the net) first, in
    /// detection order.
    private static func candidates(_ row: ReplayRow, camera: ReplayCamera, config: ReplayConfig) -> [[Candidate]] {
        var sides: [[Candidate]] = [[], []]
        let net = config.courtLengthM / 2
        for player in row.players {
            let box = player.box
            let foot = PixelPoint(x: (box[0] + box[2]) / 2, y: box[3])
            guard let ground = camera.toCourt.project(foot) else { continue }
            let x = ground.x, y = ground.y
            guard -config.playerSideMarginM <= x, x <= config.courtWidthM + config.playerSideMarginM,
                  -config.playerEndMarginM <= y, y <= config.courtLengthM + config.playerEndMarginM else { continue }
            let variance = groundVariance(camera.toCourt.matrix, foot, boxHeight: box[3] - box[1], config: config)
            sides[y < net ? 0 : 1].append(Candidate(x: x, y: y, confidence: player.confidence, top: box[1],
                                                    varianceX: variance.x, varianceY: variance.y))
        }
        return sides
    }

    /// The cheapest way to give a side's slots its best-placed people: an empty slot costs 1, a
    /// followed one 0.5 plus its jump over what a sprint covers since, and a person left out 2;
    /// a jump faster than a sprint leaves that slot empty unless it lost its person long ago. Ties
    /// go to the first assignment in `itertools.permutations` order.
    private static func assignment(_ found: [Candidate], to sideSlots: [Int], frame: Int, last: [Last?], fps: Double,
                                   config: ReplayConfig) -> [(slot: Int, pick: Candidate)] {
        // replay.py ranks people by how far outside the court they stand, less a continuity bonus
        // for the track ID a slot follows, then by confidence. Without track IDs, Python's
        // `None in followed` holds for everyone once any slot on the side is filled, so all get the
        // bonus: it reorders nobody, but its rounding can tie near-equal distances.
        let bonus = sideSlots.contains { last[$0] != nil } ? config.playerContinuityBonusM : 0
        let ranked = found.enumerated().map { entry in
            (key: outsideDistance(entry.element, config: config) - bonus, confidence: -entry.element.confidence,
             index: entry.offset)
        }.sorted { ($0.key, $0.confidence, $0.index) < ($1.key, $1.confidence, $1.index) }
        let picks = ranked.prefix(sideSlots.count).map { found[$0.index] }
        var best: [(slot: Int, pick: Candidate)] = []
        var bestCost = Double.infinity
        for order in permutations(sideSlots, picks.count) {
            var cost = 0.0
            var chosen: [(slot: Int, pick: Candidate)] = []
            for (slot, pick) in zip(order, picks) {
                if let previous = last[slot] {
                    let elapsed = Double(frame - previous.frame) / fps
                    let jump = pythonDist(CourtPoint(x: previous.x, y: previous.y), CourtPoint(x: pick.x, y: pick.y))
                    let limit = config.playerMaxSpeedMS * elapsed + config.playerJumpSlackM
                    if jump > limit && elapsed < config.playerReacquireS {
                        continue  // Too fast to be the same person: leave this slot empty.
                    }
                    cost += 0.5 + jump / max(limit, 1e-6)
                } else {
                    cost += 1.0
                }
                chosen.append((slot, pick))
            }
            cost += 2.0 * Double(picks.count - chosen.count)
            if cost < bestCost {
                (best, bestCost) = (chosen, cost)
            }
        }
        return best
    }

    /// replay.py `_outside_distance`: how far outside the court someone stands; behind a baseline
    /// counts half, since players serve from there.
    private static func outsideDistance(_ candidate: Candidate, config: ReplayConfig) -> Double {
        let side = max(max(0.0, -candidate.x), candidate.x - config.courtWidthM)
        let end = max(max(0.0, -candidate.y), candidate.y - config.courtLengthM)
        return side + 0.5 * end
    }

    /// `itertools.permutations(items, count)`, in its order: lexicographic by position in `items`.
    static func permutations(_ items: [Int], _ count: Int) -> [[Int]] {
        guard count > 0 else { return [[]] }
        var result: [[Int]] = []
        for (index, item) in items.enumerated() {
            var rest = items
            rest.remove(at: index)
            for tail in permutations(rest, count - 1) { result.append([item] + tail) }
        }
        return result
    }

    /// replay.py `_ground_variance`: the court-plane variance of a foot position, the pixel jitter
    /// of a box's bottom (`playerFootJitterHeights` of its height) through the homography's local
    /// Jacobian at `pixel`.
    static func groundVariance(_ h: [Double], _ pixel: PixelPoint, boxHeight: Double,
                               config: ReplayConfig) -> (x: Double, y: Double) {
        let px = h[0] * pixel.x + h[1] * pixel.y + h[2] * 1.0
        let py = h[3] * pixel.x + h[4] * pixel.y + h[5] * 1.0
        let pw = h[6] * pixel.x + h[7] * pixel.y + h[8] * 1.0
        let x = px / pw, y = py / pw
        let j00 = (h[0] - x * h[6]) / pw, j01 = (h[1] - x * h[7]) / pw
        let j10 = (h[3] - y * h[6]) / pw, j11 = (h[4] - y * h[7]) / pw
        let sigma = config.playerFootJitterHeights * max(boxHeight, 1.0)
        return ((j00 * j00 + j01 * j01) * sigma * sigma, (j10 * j10 + j11 * j11) * sigma * sigma)
    }
}

// MARK: - Cleaning and smoothing a slot's track (`_runs`, `_clean_track`, `_smooth_axis`)

extension ReplayPlayers {
    /// replay.py `_clean_track`: drops a slot's flickers (runs shorter than `playerMinFragmentS`),
    /// then smooths each stretch of runs whose gaps are at most `playerGapFillS`, filling the gaps.
    static func cleanTrack(x: [Double], y: [Double], varianceX: [Double], varianceY: [Double], fps: Double,
                           config: ReplayConfig) -> (x: [Double], y: [Double]) {
        var x = x, y = y
        for run in runs(x.map { !$0.isNaN }) where Double(run.count) / fps < config.playerMinFragmentS {
            for i in run {
                x[i] = .nan
                y[i] = .nan
            }
        }
        // Join runs separated by short gaps into stretches the smoother may bridge.
        var stretches: [Range<Int>] = []
        for run in runs(x.map { !$0.isNaN }) {
            if let previous = stretches.last,
               Double(run.lowerBound - previous.upperBound) / fps <= config.playerGapFillS {
                stretches[stretches.count - 1] = previous.lowerBound ..< run.upperBound
            } else {
                stretches.append(run)
            }
        }
        var out = (x: [Double](repeating: .nan, count: x.count), y: [Double](repeating: .nan, count: y.count))
        for stretch in stretches {
            let smoothX = smoothAxis(Array(x[stretch]), Array(varianceX[stretch]), dt: 1 / fps, config: config)
            let smoothY = smoothAxis(Array(y[stretch]), Array(varianceY[stretch]), dt: 1 / fps, config: config)
            out.x.replaceSubrange(stretch, with: smoothX)
            out.y.replaceSubrange(stretch, with: smoothY)
        }
        return out
    }

    /// replay.py `_runs`: the ranges of consecutive true values.
    static func runs(_ valid: [Bool]) -> [Range<Int>] {
        var runs: [Range<Int>] = []
        var start: Int?
        for (index, isValid) in valid.enumerated() {
            if isValid, start == nil { start = index }
            if !isValid, let first = start {
                runs.append(first ..< index)
                start = nil
            }
        }
        if let first = start { runs.append(first ..< valid.count) }
        return runs
    }

    /// One frame's state along an axis: position, velocity and their covariance [[a, b], [b, c]].
    private struct State {
        var p: Double, v: Double, a: Double, b: Double, c: Double
        static let unset = State(p: .nan, v: .nan, a: .nan, b: .nan, c: .nan)
    }

    /// replay.py `_smooth_axis`: a constant-velocity Rauch-Tung-Striebel smoother along one axis of
    /// a stretch, `z` its measurements (NaN for none) and `r` their variances, `dt` seconds apart.
    /// Each position is weighted by its own perspective noise, since measurement variances differ
    /// by orders of magnitude. A measurement further than `playerGateSigmas` from the prediction is
    /// ignored, unless such misses persist for `playerGateResetS`.
    static func smoothAxis(_ z: [Double], _ r: [Double], dt: Double, config: ReplayConfig) -> [Double] {
        let q = pow(config.playerAccelMS2, 2)
        let gate = pow(config.playerGateSigmas, 2)
        let reset = max(1, saturatingInt((config.playerGateResetS / dt).rounded(.toNearestOrEven)))
        let n = z.count
        // A stretch starts with a measurement; without one there is nothing to smooth.
        guard let first = z.firstIndex(where: { !$0.isNaN }) else { return z }
        var state = State(p: z[first], v: 0, a: r[first], b: 0, c: 4)
        var filtered = [State](repeating: .unset, count: n), predicted = filtered
        var rejected = 0
        for i in first ..< n {
            if i > first {
                state.p += state.v * dt  // constant velocity
                let (a, b, c) = (state.a, state.b, state.c)
                state.a = a + 2 * dt * b + dt * dt * c + q * pow(dt, 3) / 3
                state.b = b + dt * c + q * dt * dt / 2
                state.c = c + q * dt
            }
            predicted[i] = state
            if !z[i].isNaN {
                let s = state.a + r[i], innovation = z[i] - state.p
                if innovation * innovation <= gate * s || rejected >= reset {
                    let k0 = state.a / s, k1 = state.b / s
                    state.p += k0 * innovation
                    state.v += k1 * innovation
                    (state.a, state.b, state.c) = ((1 - k0) * state.a, (1 - k0) * state.b, state.c - k1 * state.b)
                    rejected = 0
                } else {
                    rejected += 1
                }
            }
            filtered[i] = state
        }
        var out = [Double](repeating: .nan, count: n)
        var (sp, sv) = (filtered[n - 1].p, filtered[n - 1].v)
        out[n - 1] = sp
        for i in stride(from: n - 2, through: first, by: -1) {
            let f = filtered[i], next = predicted[i + 1]
            // Gain C = P_i Fᵀ P⁻¹_{i+1|i} for the 2×2 state covariance.
            let (ma, mb, mc, md) = (f.a + dt * f.b, f.b, f.b + dt * f.c, f.c)  // P_i Fᵀ
            let det = next.a * next.c - next.b * next.b
            if det <= 0 {
                out[i] = f.p
                (sp, sv) = (f.p, f.v)
                continue
            }
            let (ia, ib, ic) = (next.c / det, -next.b / det, next.a / det)
            let (g00, g01) = (ma * ia + mb * ib, ma * ib + mb * ic)
            let (g10, g11) = (mc * ia + md * ib, mc * ib + md * ic)
            let (dp, dv) = (sp - next.p, sv - next.v)
            (sp, sv) = (f.p + g00 * dp + g01 * dv, f.v + g10 * dp + g11 * dv)
            out[i] = sp
        }
        return out
    }
}

/// `int(value)` of a whole-number double that may be beyond Int's range (Python's ints have no
/// limit): clamped, so an absurd frame rate can't trap.
func saturatingInt(_ value: Double) -> Int {
    if value.isNaN { return 0 }
    return value >= 0x1p62 ? 1 << 62 : value <= -0x1p62 ? -(1 << 62) : Int(value)
}

import Foundation

/// The replay's ball (replay.py `_fit_flight` through `_ball`): gravity-only flight arcs fitted to
/// the tracked ball's image positions, and ballistic bridges across short gaps between them.
///
/// The ball is airborne, so one camera's view of it is a ray per observation, and its height comes
/// from the curvature of its path: with X(τ) = p0 + v0·τ + ½gτ², each observation's ray is two
/// constraints linear in (p0, v0). An arc grows while its newest observations keep fitting and
/// ends where several in a row stop fitting (a hit or a bounce). Long arcs are placed by gravity
/// alone; short ones lean on a typical rally height and are approximate. A bounce candidate at an
/// arc's end, or across a short unobserved stretch, pins it to the court: a ball flying straight
/// at the camera barely changes its image curvature with depth, and a nearby landing spot is often
/// what fixes how far away the arc was.
enum ReplayBallFlight {
    /// What every fit needs.
    struct Context {
        let camera: ReplayCamera
        let config: ReplayConfig
        /// The frame's diagonal, pixels: residual tolerances are fractions of it.
        let diagonal: Double
        /// Bounce candidates in time order, which can pin an arc's end to the court.
        let bounces: [ReplayBounce]
        /// Every observation's time, in order.
        let observed: [Double]

        /// Gravity's only component, along z.
        var gravityZ: Double { -config.gravityMS2 }
    }

    /// A bounce an arc's free flight reaches, `t` seconds after the arc's first observation.
    struct Anchor {
        let t: Double
        let point: CourtVector
    }

    /// A fitted arc: position and velocity at the first observation, and each observation's
    /// distance from the arc in the image, pixels.
    struct Fit {
        let p0: CourtVector
        let v0: CourtVector
        let residuals: [Double]
    }

    /// replay.py `_ball`: the flight pieces of the rows' ball observations in time order (arcs
    /// and the bridges between them), and the share of the observations the arcs used. Throws for
    /// a frame rate that isn't finite, as replay.py fails there.
    static func ball(rows: [ReplayRow], camera: ReplayCamera, fps: Double, config: ReplayConfig,
                     bounces: [ReplayBounce]) throws -> (pieces: [MatchReplay.BallPiece], used: Double) {
        var times: [Double] = [], u: [Double] = [], v: [Double] = []
        for row in rows {
            guard let ball = row.ball else { continue }
            times.append(row.time)
            u.append(ball.x)
            v.append(ball.y)
        }
        guard !times.isEmpty else { return ([], 0) }
        let context = Context(camera: camera, config: config,
                              diagonal: pythonHypot(Double(camera.width), Double(camera.height)), bounces: bounces,
                              observed: times)
        let arcs = try flightArcs(times: times, u: u, v: v, fps: fps, context: context)
        let pieces = (arcs + bridges(arcs, context: context)).enumerated()
            .sorted { ($0.element.t0, $0.offset) < ($1.element.t0, $1.offset) }
            .map(\.element)
        let used = arcs.reduce(0) { $0 + ($1.observations ?? 0) }
        return (pieces, Double(min(used, times.count)) / Double(times.count))
    }

    /// replay.py `_flight_arcs`: splits the observations into gravity-only arcs where several in a
    /// row (`ballBreakRunS`) stop fitting, and at losses longer than `ballMaxGapS`. Neighbouring
    /// arcs share their boundary observation: it is the contact point.
    static func flightArcs(times: [Double], u: [Double], v: [Double], fps: Double,
                           context: Context) throws -> [MatchReplay.BallPiece] {
        let config = context.config
        let tolerance = config.ballPointToleranceDiagonals * context.diagonal
        let minimum = max(1, config.ballMinObservations)
        // Python's math.ceil and round raise for infinity and NaN.
        let breakFrames = (config.ballBreakRunS * fps).rounded(.up), stepFrames = (fps / 30).rounded(.toNearestOrEven)
        guard breakFrames.isFinite, stepFrames.isFinite else { throw ReplayUnavailable.reconstructionFailed }
        let breakRun = max(2, saturatingInt(breakFrames))
        let step = max(1, saturatingInt(stepFrames))  // Grow high-frame-rate arcs a few frames at a time.
        var bounds = [0]
        for i in times.indices.dropFirst() where times[i] - times[i - 1] > config.ballMaxGapS { bounds.append(i) }
        bounds.append(times.count)
        var arcs: [MatchReplay.BallPiece] = []
        for (start, stop) in zip(bounds, bounds.dropFirst()) {
            var i = start
            while stop - i >= minimum {
                var end = i + minimum
                var accepted: (end: Int, residuals: [Double])?
                while let fit = Self.fit(times[i ..< end], u[i ..< end], v[i ..< end], context: context,
                                         priorSigma: config.ballHeightPriorSigmaM) {
                    if end - i > minimum && fit.residuals.suffix(breakRun).allSatisfy({ $0 > tolerance }) { break }
                    accepted = (end, fit.residuals)
                    if end == stop { break }
                    end = min(stop, end + step)
                }
                guard let accepted else {
                    i += 1
                    continue
                }
                var last = accepted.residuals.lastIndex { $0 <= tolerance }.map { i + $0 } ?? accepted.end - 1
                last = max(last, i + minimum - 1)
                if let arc = Self.arc(times[i ... last], u[i ... last], v[i ... last], context: context) { arcs.append(arc) }
                i = last > i ? last : i + 1
                if stop - i < minimum { break }
            }
        }
        return arcs
    }

    /// replay.py `_arc`: fits one arc, pinned to any bounce candidate it reaches and otherwise
    /// free, and falls back to a strong height prior; nil when no fit is plausible. Trusted
    /// (`fitted`) arcs are long, need no strong prior and fit closely; others are `approximate`.
    static func arc(_ times: ArraySlice<Double>, _ u: ArraySlice<Double>, _ v: ArraySlice<Double>,
                    context: Context) -> MatchReplay.BallPiece? {
        let config = context.config
        let first = times[times.startIndex], last = times[times.endIndex - 1]
        let span = last - first
        let anchors = Self.anchors(first: first, last: last, context: context)
        let longEnough = times.count >= config.ballFitMinObservations && span >= config.ballFitMinSpanS
        for (priorSigma, strong) in [(config.ballHeightPriorSigmaM, false), (config.ballFallbackSigmaM, true)] {
            for use in anchors.isEmpty ? [[]] : [anchors, []] {
                guard let fit = Self.fit(times, u, v, context: context, priorSigma: priorSigma, anchors: use, strong: strong)
                else { continue }
                let rms = numpyMean(fit.residuals.map { $0 * $0 }).squareRoot()
                let trusted = longEnough && !strong && rms <= config.ballFittedRMSDiagonals * context.diagonal
                if rms <= config.ballPointToleranceDiagonals * context.diagonal,
                   plausible(p0: fit.p0, v0: fit.v0, span: span, config: config, estimated: !trusted) {
                    return MatchReplay.BallPiece(t0: first, t1: last, p0: fit.p0, v0: fit.v0,
                                                 quality: trusted ? .fitted : .approximate, observations: times.count,
                                                 rmsPx: rms)
                }
            }
        }
        return nil
    }

    /// replay.py `_anchors`: the bounce candidates an arc from `first` to `last` reaches: at its
    /// ends, or within `bounceAnchorReachS` of them with nothing observed in between that could be
    /// another hit. A bounce mid-arc would break free flight, and a distant one isn't this arc's.
    static func anchors(first t0: Double, last t1: Double, context: Context) -> [Anchor] {
        let config = context.config
        let near = config.ballBreakRunS + 1e-9, reach = config.bounceAnchorReachS
        var anchors: [Anchor] = []
        for bounce in context.bounces {
            let tb = bounce.time
            if (t0 + near < tb && tb < t1 - near) || !(t0 - reach <= tb && tb <= t1 + reach) { continue }
            let end = tb < t0 ? t0 : t1
            let (low, high) = end < tb ? (end, tb) : (tb, end)
            let unseen = searchSorted(context.observed, [high - near])[0]
                - searchSorted(context.observed, [low + near], right: true)[0]
            if unseen <= 0 {
                anchors.append(Anchor(t: tb - t0, point: CourtVector(x: bounce.court.x, y: bounce.court.y, z: 0)))
            }
        }
        return anchors
    }

    /// replay.py `_plausible`: whether the flight from `p0` with `v0` stays, over `span` seconds,
    /// above the court (within `ballGroundToleranceM`), below any lob, slower than any drive
    /// (`estimated` flight must be slower still) and near the court.
    static func plausible(p0: CourtVector, v0: CourtVector, span: Double, config: ReplayConfig, estimated: Bool) -> Bool {
        let gravityZ = -config.gravityMS2, margin = config.ballCourtMarginM
        let topSpeed = estimated ? config.ballEstimatedMaxSpeedMS : config.ballMaxSpeedMS
        // np.linspace(0, max(span, 0), 9): i · (stop / 8), ending exactly at stop.
        let stop = max(span, 0.0), step = stop / 8
        for i in 0 ..< 9 {
            let tick = i == 8 ? stop : Double(i) * step
            let point = position(p0: p0, v0: v0, tau: tick, gravityZ: gravityZ)
            let velocity = (x: v0.x + tick * 0, y: v0.y + tick * 0, z: v0.z + tick * gravityZ)
            let speed = (velocity.x * velocity.x + velocity.y * velocity.y + velocity.z * velocity.z).squareRoot()
            guard point.x.isFinite, point.y.isFinite, point.z.isFinite,
                  point.z >= -config.ballGroundToleranceM, point.z <= config.ballMaxHeightM, speed <= topSpeed,
                  point.x >= -margin, point.x <= config.courtWidthM + margin,
                  point.y >= -margin, point.y <= config.courtLengthM + margin else { return false }
        }
        return true
    }

    /// replay.py `_flight_position`: p0 + v0·τ + ½gτ², with gravity along z only.
    static func position(p0: CourtVector, v0: CourtVector, tau: Double, gravityZ: Double) -> CourtVector {
        CourtVector(x: p0.x + tau * v0.x + 0.5 * (tau * tau * 0),
                    y: p0.y + tau * v0.y + 0.5 * (tau * tau * 0),
                    z: p0.z + tau * v0.z + 0.5 * (tau * tau * gravityZ))
    }

    /// replay.py `_ballistic`: the gravity-only flight from `start` at `t0` to `end` at `t1`.
    static func ballistic(_ t0: Double, _ t1: Double, from start: CourtVector, to end: CourtVector,
                          gravityZ: Double) -> MatchReplay.BallPiece {
        let span = t1 - t0
        let velocity = CourtVector(x: (end.x - start.x - 0.5 * 0 * span * span) / span,
                                   y: (end.y - start.y - 0.5 * 0 * span * span) / span,
                                   z: (end.z - start.z - 0.5 * gravityZ * span * span) / span)
        return MatchReplay.BallPiece(t0: t0, t1: t1, p0: start, v0: velocity, quality: .bridged)
    }

    /// replay.py `_bridges`: ballistic flight across gaps of up to `bridgeMaxGapS` between
    /// consecutive arcs, landing on the first bounce candidate inside the gap when there is one;
    /// kept only when every leg is plausible.
    static func bridges(_ arcs: [MatchReplay.BallPiece], context: Context) -> [MatchReplay.BallPiece] {
        let gravityZ = context.gravityZ
        var pieces: [MatchReplay.BallPiece] = []
        for (a, b) in zip(arcs, arcs.dropFirst()) {
            let gap = b.t0 - a.t1
            if gap <= 1e-6 || gap > context.config.bridgeMaxGapS { continue }
            var waypoints = [(t: a.t1, point: position(p0: a.p0, v0: a.v0, tau: a.t1 - a.t0, gravityZ: gravityZ))]
            if let inside = context.bounces.first(where: { a.t1 < $0.time && $0.time < b.t0 }) {
                waypoints.append((inside.time, CourtVector(x: inside.court.x, y: inside.court.y, z: 0)))
            }
            waypoints.append((b.t0, b.p0))
            let candidate = zip(waypoints, waypoints.dropFirst()).map { from, to in
                ballistic(from.t, to.t, from: from.point, to: to.point, gravityZ: gravityZ)
            }
            if candidate.allSatisfy({
                plausible(p0: $0.p0, v0: $0.v0, span: $0.t1 - $0.t0, config: context.config, estimated: true)
            }) {
                pieces += candidate
            }
        }
        return pieces
    }
}

// MARK: - Fitting one arc (`_fit_flight`)

extension ReplayBallFlight {
    /// replay.py `_fit_flight`: the least-squares gravity-only arc through pixel observations.
    ///
    /// Each observation puts the 3D position on the camera ray through its pixel: with
    /// X(τ) = p0 + v0·τ + ½gτ², u·(P₂·X) = P₀·X and v·(P₂·X) = P₁·X are linear in θ = (p0, v0).
    /// Rows are divided by the current depth estimate so residuals read as pixels, with Huber
    /// weights (`ballPointToleranceDiagonals`) against outliers, over four reweighted solves. A
    /// prior holds the arc near `ballHeightPriorM` mid-flight (`strong`: at every observation), and
    /// anchors pin it to bounce candidates. Nil when a solve isn't finite or puts the ball behind
    /// the camera.
    static func fit(_ times: ArraySlice<Double>, _ u: ArraySlice<Double>, _ v: ArraySlice<Double>, context: Context,
                    priorSigma: Double, anchors: [Anchor] = [], strong: Bool = false) -> Fit? {
        let p = context.camera.projection, config = context.config, gravityZ = context.gravityZ
        let n = times.count, start = times.startIndex
        let tau = times.map { $0 - times[start] }
        let us = Array(u), vs = Array(v)
        // Two rows per observation: [a, τ·a] with a = u·P₂ − P₀ (then v·P₂ − P₁), and the
        // right-hand side −(u·P₂₃ − P₀₃) − ½τ²·(a·g).
        var rows = [[Double]](), rhs = [Double]()
        rows.reserveCapacity(2 * n)
        rhs.reserveCapacity(2 * n)
        for (r, values) in [(0, us), (1, vs)] {
            for (i, value) in values.enumerated() {
                let a = (0 ..< 3).map { value * p[8 + $0] - p[r * 4 + $0] }
                rows.append(a + a.map { tau[i] * $0 })
                rhs.append(-(value * p[11] - p[r * 4 + 3]) - 0.5 * tau[i] * tau[i] * (a[2] * gravityZ))
            }
        }
        let prior = priorRows(tau: tau, priorSigma: priorSigma, anchors: anchors, strong: strong, context: context)
        let sigma = config.ballPixelSigmaDiagonals * context.diagonal
        let tolerance = config.ballPointToleranceDiagonals * context.diagonal
        var weights = [Double](repeating: 1 / (context.camera.typicalDepth * sigma), count: n)
        var result: Fit?
        for _ in 0 ..< 4 {
            var system = [[Double]](), target = [[Double]]()
            system.reserveCapacity(rows.count + prior.rows.count)
            target.reserveCapacity(rows.count + prior.rows.count)
            for (k, row) in rows.enumerated() {
                let w = weights[k % n]
                system.append(row.map { $0 * w })
                target.append([rhs[k] * w])
            }
            system += prior.rows
            target += prior.targets.map { [$0] }
            let theta = LeastSquares.solve(system, target).map { $0[0] }
            guard theta.allSatisfy(\.isFinite) else { return nil }
            let p0 = CourtVector(x: theta[0], y: theta[1], z: theta[2])
            let v0 = CourtVector(x: theta[3], y: theta[4], z: theta[5])
            var residuals = [Double](repeating: 0, count: n)
            for i in 0 ..< n {
                let point = position(p0: p0, v0: v0, tau: tau[i], gravityZ: gravityZ)
                let h = (0 ..< 3).map { r in
                    point.x * p[r * 4] + point.y * p[r * 4 + 1] + point.z * p[r * 4 + 2] + p[r * 4 + 3]
                }
                let depth = h[2]
                if depth <= 1e-6 { return nil }
                residuals[i] = hypot(h[0] / depth - us[i], h[1] / depth - vs[i])
                // np.minimum(1, tolerance / np.maximum(residual, 1e-9)), NaN propagating as in numpy.
                let ratio = tolerance / (residuals[i].isNaN ? .nan : max(residuals[i], 1e-9))
                let robust = ratio.isNaN ? .nan : min(1.0, ratio)
                weights[i] = robust / (depth * sigma)
            }
            result = Fit(p0: p0, v0: v0, residuals: residuals)
        }
        return result
    }

    /// The prior's rows, already divided by their standard deviations: the height near
    /// `ballHeightPriorM` at mid-flight (or, `strong`, at every observation), and each anchor's
    /// position on the court.
    private static func priorRows(tau: [Double], priorSigma: Double, anchors: [Anchor], strong: Bool,
                                  context: Context) -> (rows: [[Double]], targets: [Double]) {
        let config = context.config, gravityZ = context.gravityZ
        var rows: [[Double]] = [], targets: [Double] = []
        // z(τ) = p0z + v0z·τ + ½g_zτ² should be near the typical rally height.
        for t in strong ? tau : [tau[tau.count - 1] / 2] {
            rows.append([0, 0, 1, 0, 0, t].map { $0 / priorSigma })
            targets.append((config.ballHeightPriorM - 0.5 * gravityZ * t * t) / priorSigma)
        }
        let anchorSigma = config.bounceAnchorSigmaM
        for anchor in anchors {
            let t = anchor.t
            for (axis, coordinate, gravity) in [(0, anchor.point.x, 0.0), (1, anchor.point.y, 0.0),
                                                (2, anchor.point.z, gravityZ)] {
                var row = [Double](repeating: 0, count: 6)
                (row[axis], row[axis + 3]) = (1, t)
                rows.append(row.map { $0 / anchorSigma })
                targets.append((coordinate - 0.5 * gravity * t * t) / anchorSigma)
            }
        }
        return (rows, targets)
    }
}

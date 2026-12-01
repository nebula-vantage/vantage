import Foundation

/// One analyzed frame as the statistics see it (the desktop's `records.FrameRecord`).
struct FrameRecord: Sendable {
    let index: Int
    let time: Double
    /// People standing near the court. The phone has no player tracker, so no identities.
    var players: [Detection] = []
    var ball: TrackedBall?
    var paddles: [Detection] = []
}

/// A ball position for one frame (the desktop's `records.TrajectorySample`).
struct TrajectorySample: Sendable, Hashable {
    enum Source: String, Sendable { case observed, interpolated, coasted }
    let frameIndex: Int
    let time: Double
    var pixel: PixelPoint
    /// Nil when the point can't be projected, and for coasted samples.
    var court: CourtPoint?
    let source: Source
    /// Uninterrupted stretch of the trajectory; a discontinuity starts the next one.
    let segmentID: Int
    let trackID: Int
}

extension Detection {
    /// The box centre, computed as the desktop's `Detection.center` does.
    var pixelCenter: PixelPoint { PixelPoint(x: (box[0] + box[2]) / 2, y: (box[1] + box[3]) / 2) }
}

/// Conservative 2-D trajectory heuristics, not a reconstruction of 3-D flight. Port of the
/// desktop's ball_physics.py.
enum BallPhysics {
    /// `build_trajectory`: observed balls, linear interpolation across short continuous gaps,
    /// a local polynomial fit within each uninterrupted segment, and display-only coasting
    /// after a segment's end.
    static func trajectory(records: [FrameRecord], homography: CourtHomography, width: Double, height: Double,
                           config: StatsConfig) -> [TrajectorySample?] {
        var samples = [TrajectorySample?](repeating: nil, count: records.count)
        let diagonal = pythonHypot(width, height)
        var segment = 0
        var previous: (record: FrameRecord, ball: TrackedBall)?
        for record in records {
            guard let ball = record.ball else { continue }
            if let last = previous,
               continuous(last.record, last.ball, record, ball, diagonal: diagonal, config: config.tracker) {
                let a = last.ball.detection.pixelCenter, b = ball.detection.pixelCenter
                for i in last.record.index + 1 ..< record.index {
                    let alpha = (records[i].time - last.record.time) / (record.time - last.record.time)
                    let pixel = PixelPoint(x: a.x + alpha * (b.x - a.x), y: a.y + alpha * (b.y - a.y))
                    samples[i] = TrajectorySample(frameIndex: i, time: records[i].time, pixel: pixel,
                                                  court: homography.project(pixel), source: .interpolated,
                                                  segmentID: segment, trackID: ball.trackID)
                }
            } else if previous != nil {
                segment += 1
            }
            let pixel = ball.detection.pixelCenter
            samples[record.index] = TrajectorySample(frameIndex: record.index, time: record.time, pixel: pixel,
                                                     court: homography.project(pixel), source: .observed,
                                                     segmentID: segment, trackID: ball.trackID)
            previous = (record, ball)
        }

        // Fit local polynomials independently within each uninterrupted segment.
        for group in segments(samples) {
            let times = group.map { samples[$0]!.time }
            let pixels = group.map { [samples[$0]!.pixel.x, samples[$0]!.pixel.y] }  // before any smoothing
            let halfWindow = config.smoothWindowSeconds / 2
            for index in group {
                let time = samples[index]!.time
                let bounds = searchSorted(times, [time - halfWindow, time + halfWindow])
                let (lo, hi) = (bounds[0], bounds[1])
                guard hi - lo > config.smoothDegree else { continue }
                let coefficients = LeastSquares.polyfit(times[lo..<hi].map { $0 - time }, Array(pixels[lo..<hi]),
                                                        degree: config.smoothDegree)
                let pixel = PixelPoint(x: coefficients[0][0], y: coefficients[0][1])
                samples[index]!.pixel = pixel
                samples[index]!.court = homography.project(pixel)
            }
            // Extrapolation is display-only and may not bridge a discontinuity.
            guard group.count >= 2, let a = samples[group[group.count - 2]], let b = samples[group[group.count - 1]]
            else { continue }
            let dt = b.time - a.time
            guard dt > 0 else { continue }
            let velocity = (x: (b.pixel.x - a.pixel.x) / dt, y: (b.pixel.y - a.pixel.y) / dt)
            for i in b.frameIndex + 1 ..< records.count {
                let elapsed = records[i].time - b.time
                if elapsed > config.coastSeconds || samples[i] != nil { break }
                let p = PixelPoint(x: b.pixel.x + velocity.x * elapsed, y: b.pixel.y + velocity.y * elapsed)
                guard 0 <= p.x && p.x < width && 0 <= p.y && p.y < height else { break }
                samples[i] = TrajectorySample(frameIndex: i, time: records[i].time, pixel: p, court: nil,
                                              source: .coasted, segmentID: b.segmentID, trackID: b.trackID)
            }
        }
        return samples
    }

    /// `_continuous`: the same track, a short positive gap, and a plausible image-plane jump.
    private static func continuous(_ a: FrameRecord, _ aBall: TrackedBall, _ b: FrameRecord, _ bBall: TrackedBall,
                                   diagonal: Double, config: BallTrackerConfig) -> Bool {
        let dt = b.time - a.time
        guard dt > 0, dt <= config.interpolateGapSeconds, aBall.trackID == bBall.trackID else { return false }
        let limit = diagonal * (config.motionSlackDiagonals + config.maxMotionDiagonalsPerSecond * dt)
        return pythonDist(aBall.detection.pixelCenter, bBall.detection.pixelCenter) <= limit
    }

    /// Frame indices of the samples in each segment, segments in order of first appearance.
    private static func segments(_ samples: [TrajectorySample?],
                                 where include: (TrajectorySample) -> Bool = { _ in true }) -> [[Int]] {
        var groups: [[Int]] = []
        var position: [Int: Int] = [:]
        for case let sample? in samples where include(sample) {
            if let at = position[sample.segmentID] {
                groups[at].append(sample.frameIndex)
            } else {
                position[sample.segmentID] = groups.count
                groups.append([sample.frameIndex])
            }
        }
        return groups
    }

    /// `in_out`: IN on or inside the outer lines (within `boundaryEpsilonM`), and
    /// "near_boundary" within `lineToleranceM` of the finite boundary.
    static func inOut(_ point: CourtPoint, config: StatsConfig) -> (call: Bounce.Call, flags: [String]) {
        let x = point.x, y = point.y
        let w = config.courtWidthM, length = config.courtLengthM, epsilon = config.boundaryEpsilonM
        let inside = -epsilon <= x && x <= w + epsilon && -epsilon <= y && y <= length + epsilon
        // Distance to the finite boundary, not its infinite extension.
        let nearest = (x: min(max(x, 0), w), y: min(max(y, 0), length))
        let distance = inside ? min(x, w - x, y, length - y) : pythonHypot(x - nearest.x, y - nearest.y)
        return (inside ? .inBounds : .out, distance <= config.lineToleranceM ? ["near_boundary"] : [])
    }

    /// `detect_bounces`: a kink in the raw image-y motion (descent then ascent) that a hinge fits
    /// much better than one line, away from paddles and not far outside the court; the strongest
    /// candidate wins within each cooldown.
    static func bounces(records: [FrameRecord], samples: [TrajectorySample?], homography: CourtHomography,
                        width: Double, height: Double, config: StatsConfig) -> [Bounce] {
        var candidates: [Bounce] = []
        let halfWindow = config.bounceFitHalfWindowSeconds
        let minVelocity = config.bounceMinVerticalVelocityHeightsPerSecond
        let radius = config.bouncePaddleRadiusDiagonals * pythonHypot(width, height)
        let margin = config.bounceMaxOutsideCourtM
        for group in segments(samples, where: { $0.source == .observed }) {
            let times = group.map { samples[$0]!.time }
            // Use raw observations for fitting; smoothing must not erase the kink.
            let heights = group.map { records[$0].ball!.detection.pixelCenter.y / height }
            for index in group {
                let time = samples[index]!.time
                let lo = searchSorted(times, [time - halfWindow])[0]
                let hi = searchSorted(times, [time + halfWindow], right: true)[0]
                let offsets = times[lo..<hi].map { $0 - time }
                guard min(offsets.filter { $0 <= 0 }.count, offsets.filter { $0 >= 0 }.count)
                        >= config.bounceMinSideObservations else { continue }
                let values = heights[lo..<hi].map { [$0] }
                // A continuous hinge fit: common contact height, distinct velocities.
                let hinge = offsets.map { [1.0, min($0, 0), max($0, 0)] }
                let fit = LeastSquares.solve(hinge, values).map { $0[0] }
                guard fit[1] >= minVelocity && fit[2] <= -minVelocity else { continue }
                let line = offsets.map { [1.0, $0] }
                let lineFit = LeastSquares.solve(line, values).map { $0[0] }
                let singleError = meanSquaredResidual(line, lineFit, values)
                guard singleError.squareRoot() >= config.bounceMinSingleRMSEHeight else { continue }
                let splitError = meanSquaredResidual(hinge, fit, values)
                let improvement = 1 - splitError / singleError
                guard improvement >= config.bounceMinFitImprovement else { continue }
                let frame = records[index]
                let contact = frame.ball!.detection.pixelCenter
                if frame.paddles.contains(where: { pythonDist(contact, $0.pixelCenter) <= radius }) { continue }
                // Airborne turns near the projective horizon can map tens of metres beyond the
                // court. Don't label those as supported floor contacts.
                guard let court = homography.project(contact),
                      -margin <= court.x && court.x <= config.courtWidthM + margin
                      && -margin <= court.y && court.y <= config.courtLengthM + margin else { continue }
                let (call, flags) = inOut(court, config: config)
                candidates.append(Bounce(frameIndex: index, timeS: time, pixel: contact, court: court, call: call,
                                         fitImprovement: improvement, qualityFlags: ["heuristic_bounce"] + flags))
            }
        }
        // Keep the strongest candidate within each cooldown neighbourhood (a stable sort, as in Python).
        let strongestFirst = candidates.enumerated().sorted {
            $0.element.fitImprovement != $1.element.fitImprovement
                ? $0.element.fitImprovement > $1.element.fitImprovement : $0.offset < $1.offset
        }.map(\.element)
        var accepted: [Bounce] = []
        for candidate in strongestFirst
        where accepted.allSatisfy({ abs(candidate.timeS - $0.timeS) >= config.bounceCooldownSeconds }) {
            accepted.append(candidate)
        }
        return accepted.enumerated().sorted {
            $0.element.timeS != $1.element.timeS ? $0.element.timeS < $1.element.timeS : $0.offset < $1.offset
        }.map(\.element)
    }

    /// `np.mean((design @ coefficients - values) ** 2)`.
    private static func meanSquaredResidual(_ design: [[Double]], _ coefficients: [Double],
                                            _ values: [[Double]]) -> Double {
        numpyMean(zip(design, values).map { row, value in
            var fitted = 0.0
            for (x, c) in zip(row, coefficients) { fitted += x * c }
            let residual = fitted - value[0]
            return residual * residual
        })
    }
}

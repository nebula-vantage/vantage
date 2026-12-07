import Foundation

/// Builds the video columns of the trained rally model's 100 ms feature grid.
/// Unlike desktop tracks, iOS detections have no person IDs: consecutive in-court feet
/// are matched by nearest one-to-one distance for the two motion windows.
enum TrainedRallyVideo {
    static let step = 0.1

    static func columns(records: [FrameRecord], samples: [TrajectorySample?], speeds: [Double?],
                        crossings: [CrossingEvent], homography: CourtHomography, config: StatsConfig,
                        fps: Double, cells n: Int) throws -> [String: [Double]] {
        guard n > 0 else { return [:] }
        struct Cells {
            var sum: [Double]
            var count: [Double]
            init(_ n: Int) {
                sum = [Double](repeating: 0, count: n)
                count = sum
            }
            mutating func add(_ value: Double, _ i: Int) {
                // The training pipeline stores raw signals as float32 before binning.
                sum[i] += Double(Float(value))
                count[i] += 1
            }
        }
        var ball = Cells(n), confidence = Cells(n), speed = Cells(n), y = Cells(n), ySquared = Cells(n)
        var inside = Cells(n), far = Cells(n), motion = Cells(n), nearDepth = Cells(n), farDepth = Cells(n)
        var previous: [CourtPoint] = []
        for (i, record) in records.enumerated() {
            if i.isMultiple(of: 512) { try Task.checkCancellation() }
            let k = bin(record.time, n)
            ball.add(record.ball == nil ? 0 : 1, k)
            confidence.add(record.ball?.detection.confidence ?? 0, k)
            if let s = speeds[i], s.isFinite { speed.add(s, k) }
            if let sample = samples[i], sample.source == .observed, let court = sample.court, court.y.isFinite {
                y.add(court.y, k)
                // In NumPy, the stored float32 y is widened before it is squared.
                let depth = Double(Float(court.y))
                ySquared.sum[k] += depth * depth
            }
            let feet = record.players.compactMap { player -> CourtPoint? in
                let box = player.box
                let pixel = PixelPoint(x: (box[0] + box[2]) / 2, y: box[3])
                guard let p = homography.project(pixel), p.x >= -1, p.x <= config.courtWidthM + 1,
                      p.y >= -1, p.y <= config.courtLengthM + 1 else { return nil }
                return p
            }
            let center = config.courtLengthM / 2
            let nearFeet = feet.filter { $0.y <= center }
            let farFeet = feet.filter { $0.y > center }
            inside.add(Double(feet.count), k)
            far.add(Double(farFeet.count), k)
            if !nearFeet.isEmpty {
                nearDepth.add(nearFeet.reduce(0) { $0 + $1.y } / Double(nearFeet.count), k)
            }
            if !farFeet.isEmpty {
                farDepth.add(farFeet.reduce(0) { $0 + config.courtLengthM - $1.y } / Double(farFeet.count), k)
            }
            motion.add(matchedDistance(previous, feet) * fps, k)
            previous = feet
        }

        func means(_ cells: Cells, _ width: Int, missing: Double = 0) -> [Double] {
            let sum = centeredSum(cells.sum, seconds: width), count = centeredSum(cells.count, seconds: width)
            return zip(sum, count).map { $1 > 0 ? $0 / $1 : missing }
        }
        var result: [String: [Double]] = [:]
        for w in [1, 2, 4, 8, 16] { result["ball_c\(w)"] = means(ball, w) }
        result["ballconf_c2"] = means(confidence, 2)
        for w in [2, 4] {
            result["speed_c\(w)"] = means(speed, w)
            let sum = centeredSum(y.sum, seconds: w), squares = centeredSum(ySquared.sum, seconds: w)
            let count = centeredSum(y.count, seconds: w)
            result["ballystd_c\(w)"] = count.indices.map { i in
                let c = count[i]
                guard c >= 3 else { return 0 }
                let mean = sum[i] / c
                return sqrt(max(0, squares[i] / c - mean * mean))
            }
        }
        result["players_in_c2"] = means(inside, 2)
        result["players_far_c2"] = means(far, 2)
        for w in [1, 4] { result["motion_c\(w)"] = means(motion, w) }
        for w in [2, 8] {
            result["near_depth_c\(w)"] = means(nearDepth, w, missing: -1)
            result["far_depth_c\(w)"] = means(farDepth, w, missing: -1)
        }
        result.merge(crossingColumns(crossings, cells: n)) { _, new in new }
        result["ball_c2m8"] = zip(means(ball, 2), means(ball, 8)).map { $0 - $1 }
        result["motion_c1m4"] = zip(means(motion, 1), means(motion, 4)).map { $0 - $1 }
        if let y2 = result["ballystd_c2"], let y4 = result["ballystd_c4"] {
            result["ballystd_c2m4"] = zip(y2, y4).map { $0 - $1 }
        }
        return result
    }

    /// The court-crossing counts and the seconds since and until the nearest crossing, per cell.
    private static func crossingColumns(_ crossings: [CrossingEvent], cells n: Int) -> [String: [Double]] {
        var result: [String: [Double]] = [:]
        let times = crossings.map(\.timeS)
        var counts = [Double](repeating: 0, count: n)
        for time in times where time >= 0 && time < Double(n) * step {
            let i = Int((time / step).rounded(.down))
            if counts.indices.contains(i) { counts[i] += 1 }
        }
        for w in [4, 8] { result["cross_c\(w)"] = centeredSum(counts, seconds: w) }
        var since = [Double](repeating: 10, count: n), until = since
        var next = 0
        for i in 0..<n {
            let t = (Double(i) + 0.5) * step
            while next < times.count && times[next] <= t { next += 1 }
            if next > 0 { since[i] = min(10, t - times[next - 1]) }
            if next < times.count { until[i] = min(10, times[next] - t) }
        }
        result["cross_since"] = since
        result["cross_until"] = until
        return result
    }

    private static func bin(_ time: Double, _ n: Int) -> Int {
        Int(min(Double(n - 1), max(0, (time / step).rounded(.down))))
    }

    private static func centeredSum(_ values: [Double], seconds: Int) -> [Double] {
        var prefix = [0.0]
        prefix.reserveCapacity(values.count + 1)
        for value in values { prefix.append(prefix[prefix.count - 1] + value) }
        let half = seconds * 5
        return values.indices.map { prefix[min(values.count, $0 + half)] - prefix[max(0, $0 - half)] }
    }

    private static func matchedDistance(_ previous: [CourtPoint], _ current: [CourtPoint]) -> Double {
        var pairs: [(from: Int, to: Int, distance: Double)] = []
        for (i, a) in previous.enumerated() {
            for (j, b) in current.enumerated() {
                let d = hypot(a.x - b.x, a.y - b.y)
                if d < 1 { pairs.append((i, j, d)) }
            }
        }
        var usedFrom = Set<Int>(), usedTo = Set<Int>(), total = 0.0
        for pair in pairs.sorted(by: { $0.distance < $1.distance }) {
            guard !usedFrom.contains(pair.from), !usedTo.contains(pair.to) else { continue }
            usedFrom.insert(pair.from)
            usedTo.insert(pair.to)
            total += pair.distance
        }
        return total
    }
}

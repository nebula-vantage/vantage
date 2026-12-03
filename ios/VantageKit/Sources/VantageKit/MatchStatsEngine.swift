import CoreGraphics
import Foundation

/// Small pivoted solver used for normalized court mapping and local trajectory fits.
private func solve(_ matrix: [[Double]], _ values: [Double]) -> [Double]? {
    let n = values.count
    var a = zip(matrix, values).map { $0 + [$1] }
    for col in 0..<n {
        let pivot = (col..<n).max { abs(a[$0][col]) < abs(a[$1][col]) }!
        guard abs(a[pivot][col]) > 1e-12 else { return nil }
        a.swapAt(col, pivot)
        let scale = a[col][col]
        for j in col...n { a[col][j] /= scale }
        for row in 0..<n where row != col {
            let factor = a[row][col]
            for j in col...n { a[row][j] -= factor * a[col][j] }
        }
    }
    let result = a.map { $0[n] }
    return result.allSatisfy(\.isFinite) ? result : nil
}

private func fit(_ rows: [[Double]], _ values: [Double]) -> [Double]? {
    guard let n = rows.first?.count, rows.count >= n else { return nil }
    var matrix = Array(repeating: Array(repeating: 0.0, count: n), count: n)
    var rhs = Array(repeating: 0.0, count: n)
    for (row, value) in zip(rows, values) {
        for i in 0..<n {
            rhs[i] += row[i] * value
            for j in 0..<n { matrix[i][j] += row[i] * row[j] }
        }
    }
    return solve(matrix, rhs)
}

public struct CourtProjection: Sendable {
    private let h: [Double]
    private let width: Double
    private let height: Double

    public init(calibration: CourtCalibration) throws {
        let width = Double(calibration.width), height = Double(calibration.height)
        self.width = width; self.height = height
        let points = calibration.corners
        guard width > 0, height > 0, points.count == 4,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.x >= 0 && $0.x < width && $0.y >= 0 && $0.y < height }) else {
            throw AnalysisError.message("Mark four court corners inside the video.")
        }
        var crosses: [Double] = []
        var area = 0.0
        for i in 0..<4 {
            let a = points[i], b = points[(i + 1) % 4], c = points[(i + 2) % 4]
            crosses.append((b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x))
            area += a.x * b.y - b.x * a.y
        }
        guard (crosses.allSatisfy { $0 > 0 } || crosses.allSatisfy { $0 < 0 }),
              abs(area) / 2 >= width * height * 0.005 else {
            throw AnalysisError.message("Corners must form a non-crossing court with a visible area. Undo and try again.")
        }
        let court = CourtDimensions.pickleball
        let targets = [(0.0, 0.0), (court.widthM, 0.0), (court.widthM, court.lengthM), (0.0, court.lengthM)]
        var rows: [[Double]] = [], values: [Double] = []
        for (point, target) in zip(points, targets) {
            let x = point.x / width, y = point.y / height, u = target.0, v = target.1
            rows.append([x, y, 1, 0, 0, 0, -u*x, -u*y]); values.append(u)
            rows.append([0, 0, 0, x, y, 1, -v*x, -v*y]); values.append(v)
        }
        guard let result = solve(rows, values) else { throw AnalysisError.message("Court calibration is singular. Mark the corners again.") }
        h = result
    }

    public func project(_ point: CGPoint) -> CourtPoint? {
        let x = point.x / width, y = point.y / height
        let denominator = h[6]*x + h[7]*y + 1
        guard denominator.isFinite, abs(denominator) > 1e-9 else { return nil }
        let u = (h[0]*x + h[1]*y + h[2]) / denominator
        let v = (h[3]*x + h[4]*y + h[5]) / denominator
        return u.isFinite && v.isFinite ? CourtPoint(x: u, y: v) : nil
    }
}

private struct MatchSample {
    var pixel: CGPoint
    var court: CourtPoint?
    let observed: Bool
    let segment: Int
    let track: Int
}

extension GameStats {
    /// Reference: pipeline/vantage/{ball_physics,stats}.py. No learned statistics model is
    /// required. Only observed support counts toward shots, speeds, and bounce fits.
    /// Display-only coasting and player motion are deliberately not computed here.
    public static func compute(frames: [FrameDetections], calibration: CourtCalibration) throws -> GameStats {
        guard !frames.isEmpty else { throw AnalysisError.message("No saved detections to analyze.") }
        for (i, frame) in frames.enumerated() {
            guard frame.timeSeconds.isFinite, frame.timeSeconds >= 0,
                  frame.width == Double(calibration.width), frame.height == Double(calibration.height),
                  i == 0 || frame.timeSeconds > frames[i - 1].timeSeconds,
                  frame.detections.allSatisfy({ $0.box.count == 4 && $0.box.allSatisfy(\.isFinite) && $0.confidence.isFinite }) else {
                throw AnalysisError.message("Saved detections have invalid timestamps, boxes, or video dimensions.")
            }
        }
        let projection = try CourtProjection(calibration: calibration)
        let tracked = BallTrajectory.track(frames)
        let raw = BallTrajectory.samples(frames: frames, tracked: tracked)
        let times = frames.map(\.timeSeconds)
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }.sorted()
        let interval = gaps.isEmpty ? 1.0 / 30 : gaps[gaps.count / 2]
        let duration = times.last! - times.first! + interval
        let fps = Double(frames.count) / duration
        var samples = [MatchSample?](repeating: nil, count: frames.count)
        var segment = -1, previous: Int?
        let config = BallTrackerConfig()
        let diagonal = hypot(frames[0].width, frames[0].height)
        for i in frames.indices {
            guard let ball = raw[i], ball.source == .observed else { continue }
            if let p = previous, let a = raw[p] {
                let dt = times[i] - times[p]
                let continuous = dt <= config.interpolateGapSeconds && a.trackID == ball.trackID
                    && hypot(a.center.x - ball.center.x, a.center.y - ball.center.y)
                        <= diagonal * (config.motionSlackDiagonals + config.maxMotionDiagonalsPerSecond * dt)
                if !continuous { segment += 1 }
                if continuous {
                    for j in (p + 1)..<i {
                        if let value = raw[j] {
                            samples[j] = MatchSample(pixel: value.center, court: projection.project(value.center),
                                                     observed: false, segment: segment, track: value.trackID)
                        }
                    }
                }
            } else { segment += 1 }
            samples[i] = MatchSample(pixel: ball.center, court: projection.project(ball.center), observed: true,
                                     segment: segment, track: ball.trackID)
            previous = i
        }
        // Quadratic smoothing within continuous segments, using immutable original pixels.
        let originals = samples
        let groups = Dictionary(grouping: frames.indices.filter { samples[$0] != nil }, by: { samples[$0]!.segment })
        for indices in groups.values {
            var lo = 0, hi = 0
            for i in indices {
                while lo < indices.count && times[indices[lo]] < times[i] - 0.06 { lo += 1 }
                while hi < indices.count && times[indices[hi]] < times[i] + 0.06 { hi += 1 }
                let neighbours = indices[lo..<hi]
                guard neighbours.count > 2 else { continue }
                let rows = neighbours.map { j -> [Double] in let t = (times[j] - times[i]) / 0.06; return [1, t, t*t] }
                if let x = fit(rows, neighbours.map { originals[$0]!.pixel.x }),
                   let y = fit(rows, neighbours.map { originals[$0]!.pixel.y }) {
                    let pixel = CGPoint(x: x[0], y: y[0])
                    samples[i]!.pixel = pixel; samples[i]!.court = projection.project(pixel)
                }
            }
        }
        func validPair(_ i: Int, _ j: Int) -> Bool {
            guard let a = samples[i], let b = samples[j], a.observed, b.observed,
                  a.segment == b.segment, let p = a.court, let q = b.court else { return false }
            return hypot(q.x-p.x, q.y-p.y) / (times[j]-times[i]) * 3.6 <= 180
        }
        var speeds = [Double?](repeating: nil, count: frames.count)
        var durations = [Double](repeating: 0, count: frames.count)
        for i in frames.indices where i > 0 && validPair(i-1, i) {
            let a = samples[i-1]!.court!, b = samples[i]!.court!
            durations[i] = times[i] - times[i-1]
            speeds[i] = hypot(a.x-b.x, a.y-b.y) / durations[i] * 3.6
        }
        let unfiltered = speeds
        for i in frames.indices where unfiltered[i] != nil {
            var neighbours = [unfiltered[i]!]
            for direction in [-1, 1] {
                var j = i + direction
                while frames.indices.contains(j), let speed = unfiltered[j], abs(times[j]-times[i]) <= 0.125 {
                    neighbours.append(speed); j += direction
                }
            }
            neighbours.sort()
            let middle = neighbours.count / 2
            speeds[i] = neighbours.count % 2 == 0 ? (neighbours[middle-1]+neighbours[middle])/2 : neighbours[middle]
        }
        var crossings: [CrossingEvent] = []
        var stable: Int?, pending: Int?, since = 0.0, previousObserved: Int?
        var lastCrossing = -Double.infinity
        for i in frames.indices {
            guard let sample = samples[i], sample.observed, let point = sample.court else {
                stable = nil; pending = nil; previousObserved = nil; continue
            }
            if let p = previousObserved, !validPair(p, i) { stable = nil; pending = nil }
            let offset = point.y - CourtDimensions.pickleball.netPositionM
            let side = offset > 0.25 ? 1 : offset < -0.25 ? -1 : 0
            if side == 0 { pending = nil } else {
                if side != pending { pending = side; since = times[i] }
                if times[i] - since >= 0.04 {
                    if let stable, stable != side, times[i] - lastCrossing >= 0.20 {
                        crossings.append(CrossingEvent(frameIndex: i, timeS: times[i])); lastCrossing = times[i]
                    }
                    stable = side
                }
            }
            previousObserved = i
        }
        struct Group { var start: Int; var end: Int; var crossings: [Double] = [] }
        var rallyGroups: [Int: Group] = [:], frameGroups = [Int](repeating: 0, count: frames.count)
        var groupID = 0, lastObserved: Double?, inactiveSince: Double?, gapActive = false
        for i in frames.indices {
            let observed = samples[i]?.observed == true
            let missingBreak = lastObserved.map { times[i] - $0 >= 2 } ?? false
            if observed { lastObserved = times[i] }
            if observed, let speed = speeds[i], speed <= 1 { if inactiveSince == nil { inactiveSince = times[i] } }
            else { inactiveSince = nil }
            let inactiveBreak = inactiveSince.map { times[i] - $0 >= 2 } ?? false
            if missingBreak || inactiveBreak {
                if !gapActive { groupID += 1; gapActive = true }
            } else if observed { gapActive = false }
            frameGroups[i] = groupID
            if observed {
                if rallyGroups[groupID] == nil { rallyGroups[groupID] = Group(start: i, end: i) }
                rallyGroups[groupID]!.end = i
            }
        }
        for crossing in crossings { rallyGroups[frameGroups[crossing.frameIndex]]?.crossings.append(crossing.timeS) }
        var rallies: [Rally] = []
        for key in rallyGroups.keys.sorted() {
            let group = rallyGroups[key]!
            guard !group.crossings.isEmpty else { continue }
            let count = (group.start...group.end).filter { samples[$0]?.observed == true }.count
            let coverage = Double(count) / Double(group.end-group.start+1)
            rallies.append(Rally(id: rallies.count+1, startS: times[group.start], endS: times[group.end],
                                 crossingTimesS: group.crossings, shots: group.crossings.count,
                                 durationS: times[group.end]-times[group.start], ballObservationCoverage: coverage,
                                 qualityFlags: ["heuristic_rally"] + (coverage < 0.3 ? ["low_ball_coverage"] : [])))
        }
        // Hinge fits use raw measured image-y, never interpolated or smoothed samples.
        var candidates: [Bounce] = []
        for indices in groups.values {
            let observed = indices.filter { samples[$0]!.observed }
            var lo = 0, hi = 0
            for i in observed {
                while lo < observed.count && times[observed[lo]] < times[i]-0.12 { lo += 1 }
                while hi < observed.count && times[observed[hi]] <= times[i]+0.12 { hi += 1 }
                let neighbours = observed[lo..<hi]
                guard neighbours.filter({ times[$0] <= times[i] }).count >= 3,
                      neighbours.filter({ times[$0] >= times[i] }).count >= 3 else { continue }
                let offsets = neighbours.map { times[$0] - times[i] }
                let values = neighbours.map { raw[$0]!.center.y / frames[i].height }
                let hinge = offsets.map { [1, min($0, 0), max($0, 0)] }
                let line = offsets.map { [1, $0] }
                guard let split = fit(hinge, values), let straight = fit(line, values), split[1] >= 0.03, split[2] <= -0.03 else { continue }
                func error(_ rows: [[Double]], _ coefficients: [Double]) -> Double {
                    zip(rows, values).reduce(0) { total, pair in
                        let residual = zip(pair.0, coefficients).reduce(0) { $0 + $1.0 * $1.1 } - pair.1
                        return total + residual * residual
                    } / Double(values.count)
                }
                let singleError = error(line, straight)
                guard sqrt(singleError) >= 0.0008 else { continue }
                let improvement = 1 - error(hinge, split) / singleError
                guard improvement >= 0.45 else { continue }
                let pixel = raw[i]!.center
                guard !frames[i].detections.contains(where: { $0.classID == DetectionClass.paddle && hypot($0.center.x-pixel.x, $0.center.y-pixel.y) <= diagonal * 0.045 }),
                      let point = projection.project(pixel), point.x >= -2, point.x <= 8.10,
                      point.y >= -2, point.y <= 15.41 else { continue }
                let w = CourtDimensions.pickleball.widthM, l = CourtDimensions.pickleball.lengthM
                let inside = point.x >= -1e-5 && point.x <= w+1e-5 && point.y >= -1e-5 && point.y <= l+1e-5
                let boundary = inside ? min(point.x, w-point.x, point.y, l-point.y)
                    : hypot(point.x-min(max(point.x, 0), w), point.y-min(max(point.y, 0), l))
                candidates.append(Bounce(frameIndex: i, timeS: times[i], pixel: PixelPoint(x: pixel.x, y: pixel.y),
                                         court: point, call: inside ? .inBounds : .out, fitImprovement: improvement,
                                         qualityFlags: ["heuristic_bounce"] + (boundary <= 0.10 ? ["near_boundary"] : [])))
            }
        }
        var bounces: [Bounce] = []
        for candidate in candidates.sorted(by: { $0.fitImprovement == $1.fitImprovement ? $0.frameIndex < $1.frameIndex : $0.fitImprovement > $1.fitImprovement }) {
            if bounces.allSatisfy({ abs($0.timeS-candidate.timeS) >= 0.25 }) { bounces.append(candidate) }
        }
        bounces.sort { $0.timeS < $1.timeS }
        let observed = samples.compactMap { $0 }.filter(\.observed).count
        let interpolated = samples.compactMap { $0 }.filter { !$0.observed }.count
        let coverage = Double(observed) / Double(frames.count)
        let validDuration = durations.reduce(0, +)
        let average = validDuration > 0 ? zip(speeds, durations).reduce(0) { $0 + ($1.0 ?? 0) * $1.1 } / validDuration : nil
        var longest = 0, contiguous = 0, previousTrack: Int?
        for sample in samples {
            if let sample, sample.observed {
                contiguous = previousTrack == sample.track ? contiguous+1 : 1
                previousTrack = sample.track; longest = max(longest, contiguous)
            } else { contiguous = 0; previousTrack = nil }
        }
        let playerCounts = frames.map { $0.detections.filter { $0.classID == DetectionClass.player }.count }
        var warnings = ["Speed is a court-plane projection, not true airborne ball speed.",
                        "Bounce calls and net-crossing shot counts are heuristic estimates, not verified line calls.",
                        "Rallies are grouped by ball inactivity/loss, not official scoring rules.",
                        "Player identity and per-player measurements are not available.",
                        "Fixed camera required. Edited slow-motion timing is not corrected for physical speed."]
        if coverage < 0.3 { warnings.append("Low ball detection coverage: zero counts do not establish that no play occurred.") }
        if bounces.isEmpty { warnings.append("No supported bounce candidates; IN/OUT calls are unavailable.") }
        if average == nil { warnings.append("Insufficient consecutive ball observations to estimate speed.") }
        return GameStats(video: VideoInfo(width: calibration.width, height: calibration.height, fps: fps, frameCount: frames.count, durationS: duration),
                         rallyCount: rallies.count, shotCount: crossings.count, crossingEvents: crossings,
                         shotsPerRally: rallies.map(\.shots), longestRally: rallies.map(\.shots).max() ?? 0,
                         avgBallSpeedKmh: average, inOutCalls: bounces, bounceCandidateCount: bounces.count, rallies: rallies,
                         trackingSummary: TrackingSummary(playerDetectionCoverage: Double(playerCounts.filter { $0 > 0 }.count) / Double(frames.count),
                            framesWithPlayers: playerCounts.filter { $0 > 0 }.count, maxSimultaneousPlayerDetections: playerCounts.max() ?? 0,
                            playerTrackCount: 0, playerTracks: [], ballTrackCount: Set(samples.compactMap { $0?.track }).count,
                            longestContiguousBallObservationS: Double(longest) / fps),
                         quality: Quality(status: observed == 0 ? .insufficientEvidence : coverage < 0.3 ? .limitedEvidence : .heuristic,
                            ballDetectionCoverage: coverage, observedFrames: observed, interpolatedFrames: interpolated, coastedFrames: 0,
                            interpolationFraction: Double(interpolated) / Double(frames.count), validSpeedDurationS: validDuration,
                            validSpeedCoverage: validDuration / duration, measurementType: "heuristic_court_projection", warnings: warnings),
                         motion: Motion(measurementType: "partial_per_track_footpoint_distance", playerTracks: []))
    }
}

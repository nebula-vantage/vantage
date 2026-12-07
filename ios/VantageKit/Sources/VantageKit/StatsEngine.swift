import Foundation

extension GameStats {
    /// Post-game statistics from the analyzer's per-frame detections (detections.jsonl, in
    /// frame order) and the court corners the user marked: the desktop pipeline's numbers,
    /// computed on the device. Pure, so stats can be recomputed from saved detections.
    ///
    /// Runs `BallTracker` over the ball candidates, keeps paddles at or above
    /// `paddleConfidence` and players at or above `playerConfidence` who stand near the court,
    /// then builds the ball trajectory, finds bounces and aggregates exactly like the desktop's
    /// stats.py. Frame times are `timeSeconds`; frame indices are positions in `frames`.
    /// Phone detections carry no player identities, so there are no player tracks or distances.
    ///
    /// Throws `AnalysisError.message` with a short reason to show the user when there are no
    /// frames, the corners don't form a usable court, or they were marked on a frame of a
    /// different size than the analyzed video.
    public static func compute(frames: [FrameDetections], calibration: CourtCalibration,
                               config: StatsConfig = StatsConfig()) throws -> GameStats {
        let (width, height, homography) = try statsGeometry(frames, calibration, config)
        let records = StatsEngine.records(frames: frames, homography: homography, config: config)
        let samples = BallPhysics.trajectory(records: records, homography: homography, width: width, height: height,
                                             config: config)
        let bounces = BallPhysics.bounces(records: records, samples: samples, homography: homography, width: width,
                                          height: height, config: config)
        return StatsEngine.aggregate(records: records, samples: samples, bounces: bounces,
                                     fps: StatsEngine.estimatedFPS(frames), width: Int(width), height: Int(height),
                                     config: config)
    }

    /// Use the frozen trained rally model after recording. Keep the net-crossing detector when
    /// no model or usable audio is available; leave every other measurement unchanged.
    public static func compute(frames: [FrameDetections], calibration: CourtCalibration, video: URL,
                               rallyModel: Data, config: StatsConfig = StatsConfig()) async throws -> GameStats {
        let (width, height, homography) = try statsGeometry(frames, calibration, config)
        let fps = StatsEngine.estimatedFPS(frames)
        let duration = Double(frames.count) / fps
        let records = StatsEngine.records(frames: frames, homography: homography, config: config)
        let samples = BallPhysics.trajectory(records: records, homography: homography, width: width, height: height,
                                             config: config)
        let bounces = BallPhysics.bounces(records: records, samples: samples, homography: homography, width: width,
                                          height: height, config: config)
        var trainedRallies: [RallySpan]?
        if duration.isFinite, duration > 0, duration <= 24 * 60 * 60,
           let model = try? TrainedRallyModel(data: rallyModel),
           let audio = try await TrainedRallyAudio.columns(url: video, cellCount: Int(ceil(duration / 0.1))) {
            let n = Int(ceil(duration / 0.1))
            let crossings = StatsEngine.crossingEvents(samples, config: config)
            let video = try TrainedRallyVideo.columns(
                records: records, samples: samples, speeds: StatsEngine.speedSeries(samples, config: config).speeds,
                crossings: crossings, homography: homography, config: config, fps: fps, cells: n)
            let columns = model.featureNames.compactMap { audio[$0] ?? video[$0] }
            if columns.count == model.featureNames.count, columns.allSatisfy({ $0.count == n }) {
                let rows = (0..<n).map { i in columns.map { Float($0[i]) } }
                let probabilities = try model.probabilities(rows: rows)
                let intervals = TrainedRallyModel.intervals(probabilities: probabilities, duration: duration)
                var crossingIndex = 0
                trainedRallies = intervals.enumerated().map { i, interval in
                    while crossingIndex < crossings.count && crossings[crossingIndex].timeS < interval.lowerBound {
                        crossingIndex += 1
                    }
                    var times: [Double] = []
                    while crossingIndex < crossings.count && interval.contains(crossings[crossingIndex].timeS) {
                        times.append(crossings[crossingIndex].timeS)
                        crossingIndex += 1
                    }
                    return RallySpan(id: i + 1, startS: interval.lowerBound, endS: interval.upperBound,
                                     crossingTimesS: times)
                }
            }
        }
        try Task.checkCancellation()
        return StatsEngine.aggregate(records: records, samples: samples, bounces: bounces, fps: fps,
                                     width: Int(width), height: Int(height), config: config, trainedRallies: trainedRallies)
    }

    private static func statsGeometry(_ frames: [FrameDetections], _ calibration: CourtCalibration,
                                      _ config: StatsConfig) throws -> (Double, Double, CourtHomography) {
        guard let first = frames.first else { throw AnalysisError.message("The analysis has no frames.") }
        let width = first.width, height = first.height
        guard frames.allSatisfy({ $0.width == width && $0.height == height }) else {
            throw AnalysisError.message("The video changes size partway through.")
        }
        guard Double(calibration.width) == width, Double(calibration.height) == height else {
            throw AnalysisError.message(
                "The court corners were marked on a \(calibration.width)×\(calibration.height) frame, "
                    + "but the video is \(Int(width))×\(Int(height)). Mark the corners again.")
        }
        return (width, height, try CourtHomography(calibration: calibration, config: config))
    }
}

/// A rally as `segment_rallies` finds it, before `aggregate` adds its details.
struct RallySpan: Sendable, Hashable {
    let id: Int
    let startS: Double
    let endS: Double
    let crossingTimesS: [Double]
}

/// Estimated net-crossing shots, inactivity-based rallies, and court-projected speeds. Port of
/// the desktop's stats.py, plus how the phone builds its frame records.
enum StatsEngine {
    /// The phone's frame records: the tracker's ball, paddles at or above `paddleConfidence`,
    /// and players at or above `playerConfidence` standing near the court.
    static func records(frames: [FrameDetections], homography: CourtHomography,
                        config: StatsConfig) -> [FrameRecord] {
        let tracked = BallTrajectory.track(frames, config: config.tracker)
        return frames.enumerated().map { index, frame in
            FrameRecord(
                index: index, time: frame.timeSeconds,
                players: frame.detections.filter {
                    $0.classID == DetectionClass.player && isValid($0) && $0.confidence >= config.playerConfidence
                        && homography.standsNearCourt(box: $0.box)
                },
                ball: tracked[index],
                paddles: frame.detections.filter {
                    $0.classID == DetectionClass.paddle && isValid($0) && $0.confidence >= config.paddleConfidence
                })
        }
    }

    /// The desktop detector's check on every detection: finite, with a positive width and height.
    static func isValid(_ detection: Detection) -> Bool {
        let box = detection.box
        return box.count == 4 && (box + [detection.confidence]).allSatisfy(\.isFinite)
            && box[2] > box[0] && box[3] > box[1]
    }

    /// Frames per second from the timestamps: the frame intervals over the time they span. A
    /// video too short to tell (a single frame) counts as 30 fps.
    static func estimatedFPS(_ frames: [FrameDetections]) -> Double {
        guard frames.count >= 2, let first = frames.first?.timeSeconds, let last = frames.last?.timeSeconds,
              last > first else { return 30 }
        return Double(frames.count - 1) / (last - first)
    }

    /// `_valid_pair`: consecutive observed court positions in one segment, at a plausible speed.
    static func validPair(_ a: TrajectorySample?, _ b: TrajectorySample?, config: StatsConfig) -> Bool {
        guard let a, let b, a.source == .observed, b.source == .observed, let from = a.court, let to = b.court,
              a.segmentID == b.segmentID, b.time > a.time else { return false }
        return pythonDist(from, to) / (b.time - a.time) * 3.6 <= config.maxProjectedSpeedKmh
    }

    /// `speed_series`: court-plane speed (km/h) between adjacent observed frames, median-filtered
    /// over `speedSmoothWindowSeconds`, and each speed's duration (0 where there is none).
    static func speedSeries(_ samples: [TrajectorySample?],
                            config: StatsConfig) -> (speeds: [Double?], durations: [Double]) {
        var speeds = [Double?](repeating: nil, count: samples.count)
        var durations = [Double](repeating: 0, count: samples.count)
        for i in samples.indices.dropFirst() where validPair(samples[i - 1], samples[i], config: config) {
            let a = samples[i - 1]!, b = samples[i]!
            let dt = b.time - a.time
            speeds[i] = pythonDist(a.court!, b.court!) / dt * 3.6
            durations[i] = dt
        }
        var filtered = speeds
        let halfWindow = config.speedSmoothWindowSeconds / 2
        for (i, speed) in speeds.enumerated() {
            guard let speed else { continue }
            var neighbours = [speed]
            for direction in [-1, 1] {
                var j = i + direction
                while speeds.indices.contains(j), let neighbour = speeds[j] {
                    if abs(samples[j]!.time - samples[i]!.time) > halfWindow { break }
                    neighbours.append(neighbour)
                    j += direction
                }
            }
            filtered[i] = numpyMedian(neighbours)
        }
        return (filtered, durations)
    }

    /// `crossing_events`: the ball changing sides of the net, with stable observed support on
    /// both sides. Any missing, interpolated or coasted frame clears the confirmation state.
    static func crossingEvents(_ samples: [TrajectorySample?], config: StatsConfig) -> [CrossingEvent] {
        let net = config.courtLengthM / 2
        var events: [CrossingEvent] = []
        var stableSide: Int?, pendingSide: Int?, pendingSince: Double?
        var previous: TrajectorySample?
        var lastCrossing = -Double.infinity
        for sample in samples {
            guard let sample, sample.source == .observed, let court = sample.court else {
                (stableSide, pendingSide, pendingSince, previous) = (nil, nil, nil, nil)
                continue
            }
            if let previous, !validPair(previous, sample, config: config) {
                (stableSide, pendingSide, pendingSince) = (nil, nil, nil)
            }
            let offset = court.y - net
            let side = offset > config.netDeadbandM ? 1 : offset < -config.netDeadbandM ? -1 : 0
            if side == 0 {
                (pendingSide, pendingSince) = (nil, nil)
            } else {
                if side != pendingSide { (pendingSide, pendingSince) = (side, sample.time) }
                if let since = pendingSince, sample.time - since >= config.crossingSupportSeconds {
                    if let stable = stableSide, stable != side,
                       sample.time - lastCrossing >= config.crossingCooldownSeconds {
                        events.append(CrossingEvent(frameIndex: sample.frameIndex, timeS: sample.time))
                        lastCrossing = sample.time
                    }
                    stableSide = side
                }
            }
            previous = sample
        }
        return events
    }

    /// `segment_rallies`: observed play grouped until the ball is missing or still for
    /// `rallyGapSeconds`; groups with at least one crossing are rallies.
    static func segmentRallies(records: [FrameRecord], samples: [TrajectorySample?], crossings: [CrossingEvent],
                               speeds: [Double?], config: StatsConfig) -> [RallySpan] {
        // Missing evidence and stationary evidence are separate termination reasons. Brief loss
        // shouldn't split every rally, but can't itself count a shot.
        struct Group { var start: Double; var end: Double; var crossings: [Double] = [] }
        var groups: [Group] = []
        var position: [Int: Int] = [:]
        var groupID = 0
        var lastObserved: Double?
        var inactiveSince: Double?
        var frameGroups: [Int] = []
        var gapActive = false
        for (i, record) in records.enumerated() {
            let observed = samples[i]?.source == .observed
            let missingBreak = lastObserved.map { record.time - $0 >= config.rallyGapSeconds } ?? false
            if observed { lastObserved = record.time }
            if observed, let speed = speeds[i], speed <= config.inactiveSpeedKmh {
                if inactiveSince == nil { inactiveSince = record.time }
            } else {
                inactiveSince = nil
            }
            let inactiveBreak = inactiveSince.map { record.time - $0 >= config.rallyGapSeconds } ?? false
            if missingBreak || inactiveBreak {
                if !gapActive {
                    groupID += 1
                    gapActive = true
                }
            } else if observed {
                gapActive = false
            }
            frameGroups.append(groupID)
            if observed {
                if let at = position[groupID] {
                    groups[at].end = record.time
                } else {
                    position[groupID] = groups.count
                    groups.append(Group(start: record.time, end: record.time))
                }
            }
        }
        for event in crossings {
            if let at = position[frameGroups[event.frameIndex]] { groups[at].crossings.append(event.timeS) }
        }
        var rallies: [RallySpan] = []
        for group in groups where !group.crossings.isEmpty {
            rallies.append(RallySpan(id: rallies.count + 1, startS: group.start, endS: group.end,
                                     crossingTimesS: group.crossings))
        }
        return rallies
    }

    /// `tracking_summary`: observation coverage. Phone detections carry no player identities, so
    /// there are no player tracks; the ball's come from the tracker.
    static func trackingSummary(records: [FrameRecord], fps: Double) -> TrackingSummary {
        var ballIDs = Set<Int>()
        var playerFrames = 0, longestRun = 0, run = 0
        var previousBallID: Int?
        for record in records {
            playerFrames += record.players.isEmpty ? 0 : 1
            if let ball = record.ball {
                ballIDs.insert(ball.trackID)
                run = run != 0 && ball.trackID == previousBallID ? run + 1 : 1
                previousBallID = ball.trackID
                longestRun = max(longestRun, run)
            } else {
                run = 0
                previousBallID = nil
            }
        }
        return TrackingSummary(
            playerDetectionCoverage: records.isEmpty ? 0 : Double(playerFrames) / Double(records.count),
            framesWithPlayers: playerFrames,
            maxSimultaneousPlayerDetections: records.map(\.players.count).max() ?? 0,
            playerTrackCount: 0, playerTracks: [],
            ballTrackCount: ballIDs.count,
            longestContiguousBallObservationS: Double(longestRun) / fps)
    }

    /// `aggregate`: the stats.json numbers, with the desktop's quality status and warnings.
    static func aggregate(records: [FrameRecord], samples: [TrajectorySample?], bounces: [Bounce], fps: Double,
                          width: Int, height: Int, config: StatsConfig, trainedRallies: [RallySpan]? = nil) -> GameStats {
        let (speeds, durations) = speedSeries(samples, config: config)
        let crossings = crossingEvents(samples, config: config)
        let rallies = trainedRallies ?? segmentRallies(records: records, samples: samples, crossings: crossings,
                                                      speeds: speeds, config: config)
        func count(_ source: TrajectorySample.Source) -> Int { samples.filter { $0?.source == source }.count }
        let observed = count(.observed), interpolated = count(.interpolated), coasted = count(.coasted)
        let duration = pythonSum(durations)
        let average: Double? = duration != 0
            ? pythonSum(zip(speeds, durations).compactMap { speed, dt in speed.map { $0 * dt } }) / duration
            : nil
        let frameCount = Double(records.count)
        let coverage = records.isEmpty ? 0 : Double(observed) / frameCount
        let status: Quality.Status = observed == 0 ? .insufficientEvidence
            : coverage < config.lowCoverageFraction ? .limitedEvidence : .heuristic
        var frame = 0
        let details = rallies.map { rally in
            while frame < records.count && records[frame].time < rally.startS { frame += 1 }
            let start = frame
            var observed = 0
            while frame < records.count && records[frame].time <= rally.endS {
                if samples[frame]?.source == .observed { observed += 1 }
                frame += 1
            }
            let rallyCoverage = Double(observed) / Double(max(1, frame - start))
            return Rally(id: rally.id, startS: rally.startS, endS: rally.endS, crossingTimesS: rally.crossingTimesS,
                         shots: rally.crossingTimesS.count, durationS: rally.endS - rally.startS,
                         ballObservationCoverage: rallyCoverage,
                         qualityFlags: [trainedRallies == nil ? "heuristic_rally" : "trained_rally"]
                            + (rallyCoverage < config.lowCoverageFraction ? ["low_ball_coverage"] : []))
        }
        // The phone runs the trained pickleball model, so no COCO caveat (stats.py's
        // is_coco_model is false for it, as for web uploads).
        var warnings = [
            "Speed is a court-plane projection, not true airborne ball speed.",
            "Bounce calls and net-crossing shot counts are heuristic estimates.",
            trainedRallies == nil
                ? "Rallies are grouped by ball inactivity/loss, not official scoring rules."
                : "Rallies are estimated after recording from sound and on-court detections, not official scoring rules.",
            "Ball track IDs change after prolonged loss.",
        ]
        if coverage < config.lowCoverageFraction {
            warnings.append("Low ball detection coverage: zero counts do not establish that no play occurred.")
        }
        if bounces.isEmpty { warnings.append("No supported bounce candidates; IN/OUT calls are unavailable.") }
        if average == nil { warnings.append("Insufficient consecutive ball observations to estimate speed.") }
        return GameStats(
            schemaVersion: config.schemaVersion,
            video: VideoInfo(width: width, height: height, fps: fps, frameCount: records.count,
                             durationS: frameCount / fps),
            rallyCount: rallies.count, shotCount: crossings.count, crossingEvents: crossings,
            shotsPerRally: details.map(\.shots), longestRally: details.map(\.shots).max() ?? 0,
            avgBallSpeedKmh: average, inOutCalls: bounces, bounceCandidateCount: bounces.count, rallies: details,
            trackingSummary: trackingSummary(records: records, fps: fps),
            quality: Quality(status: status, ballDetectionCoverage: coverage, observedFrames: observed,
                             interpolatedFrames: interpolated, coastedFrames: coasted,
                             interpolationFraction: records.isEmpty ? 0 : Double(interpolated) / frameCount,
                             validSpeedDurationS: duration,
                             validSpeedCoverage: records.isEmpty ? 0 : duration / (frameCount / fps),
                             measurementType: "heuristic_court_projection", warnings: warnings),
            motion: Motion(measurementType: "partial_per_track_footpoint_distance", playerTracks: []))
    }
}

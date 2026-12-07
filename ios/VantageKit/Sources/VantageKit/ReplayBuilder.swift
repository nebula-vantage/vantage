import Foundation

/// The estimated 3D replay of a recorded game: a port of the desktop's replay.py
/// `build_replay`, from what the phone keeps of an analyzed game.
///
/// One fixed camera is enough because the court calibration fixes it (`ReplayCamera`): players
/// stand on the court, so the bottom of each box projects to the ground and up to two court slots
/// per side follow them (`ReplayPlayers`); the ball is airborne, so its height comes from fitting
/// gravity-only arcs to its image positions (`ReplayBallFlight`). Bounces come from the stats'
/// IN/OUT calls and net crossings from its crossing events. Every value is an estimate for review,
/// not a measurement, and the replay's warnings say so.
///
/// Numbers follow replay.py's arithmetic in numpy's order of operations, unrounded: replay.py
/// rounds them only to write JSON. The parity tests (ReplayBuilderParityTests) compare the two on
/// real phone detections.
public enum ReplayBuilder {
    /// The replay's warnings, in replay.py's words.
    public enum Warning {
        public static let ballHeightEstimated =
            "Ball height is estimated by fitting gravity-only flight to one camera's view; it is not measured."
        public static let playersArePositions =
            "Players are court positions, not identities: partners who cross over can swap."
        public static let estimatedFlight =
            "Short ball tracks assume a typical 1 m rally height, and brief gaps are bridged with estimated flight. "
            + "Both are drawn fainter, with shorter dashes."
        public static let lensAssumed =
            "The court's perspective didn't fix the lens, so a typical phone lens was assumed."
        public static let noBallFlight = "No ball flight could be reconstructed from this video's ball tracking."
    }

    /// replay.py `build_replay`, from what the phone saves for an analyzed game.
    ///
    /// - `timeline`: the frames `stats` was computed from, with the ball tracked with the same
    ///   `BallTrackerConfig`: `DetectionTimeline(contentsOf:)` of the game's detections.jsonl gives
    ///   the desktop's replay of those detections, and the saved playback track does too, give or
    ///   take its boxes' Float32 rounding (a ten-thousandth of a pixel). Every person at or above
    ///   `statsConfig.playerConfidence` is a candidate player, and the observed ball samples (not
    ///   the interpolated ones) are the ball's positions.
    /// - `calibration`: the court corners `stats` was computed with.
    /// - `stats`: the game's `GameStats`: its frame rate and duration, rallies, IN/OUT calls
    ///   (the bounces) and net crossings.
    /// - `config` and `statsConfig` must describe the same court, as config.py's one CONFIG does
    ///   (their defaults do): the homography and the player confidence come from `statsConfig`.
    ///
    /// Throws `ReplayUnavailable` with replay.py's message: `calibrationMismatch` when the corners
    /// were marked on a frame of another size, `incompleteTracking` without frames or a positive
    /// frame rate, `invalidCalibration` when the corners don't make a valid court,
    /// `cameraBelowCourt` when they put the camera below it, and `reconstructionFailed` for a
    /// frame rate that isn't finite; `CancellationError` once its task is cancelled. About a tenth
    /// of a second for a three-minute game in a release build on a Mac (seconds in a debug build,
    /// mostly `LeastSquares`): build it off the main thread.
    public static func build(timeline: DetectionTimeline, calibration: CourtCalibration, stats: GameStats,
                             config: ReplayConfig = ReplayConfig(),
                             statsConfig: StatsConfig = StatsConfig()) throws -> MatchReplay {
        try build(rows: rows(timeline, statsConfig: statsConfig), calibration: calibration, stats: stats,
                  config: config, statsConfig: statsConfig)
    }

    /// The timeline's frames as replay.py's tracks.jsonl rows: each frame's time, the people at or
    /// above the player confidence (valid boxes only, as the desktop's detector keeps them; no
    /// track IDs) and the tracked ball's centre where it was observed.
    static func rows(_ timeline: DetectionTimeline, statsConfig: StatsConfig) -> [ReplayRow] {
        zip(timeline.frames, timeline.ballSamples).map { frame, sample in
            ReplayRow(time: frame.timeSeconds,
                      players: frame.detections.filter {
                          $0.classID == DetectionClass.player && StatsEngine.isValid($0)
                              && $0.confidence >= statsConfig.playerConfidence
                      },
                      ball: sample.flatMap { $0.source == .observed ? PixelPoint(x: $0.center.x, y: $0.center.y) : nil })
        }
    }

    /// `build_replay` from tracks.jsonl-style rows, in time order.
    static func build(rows: [ReplayRow], calibration: CourtCalibration, stats: GameStats, config: ReplayConfig,
                      statsConfig: StatsConfig) throws -> MatchReplay {
        let video = stats.video
        let fps = video.fps
        guard calibration.width == video.width, calibration.height == video.height else {
            throw ReplayUnavailable.calibrationMismatch
        }
        // `fps <= 0` as replay.py tests it: NaN goes on, and fails to sample the players below.
        guard !rows.isEmpty, !(fps <= 0) else { throw ReplayUnavailable.incompleteTracking }
        let camera: ReplayCamera?
        do {
            let homography = try CourtHomography(calibration: calibration, config: statsConfig)
            camera = try ReplayCamera.make(corners: calibration.corners, toCourt: homography, width: video.width,
                                           height: video.height, config: config)
        } catch {
            throw ReplayUnavailable.invalidCalibration
        }
        guard let camera else { throw ReplayUnavailable.cameraBelowCourt }

        let bounces = bounces(stats)
        // Between the long stages, a cancelled build (someone left the replay) stops: CancellationError.
        try Task.checkCancellation()
        let (players, rate) = try ReplayPlayers.players(rows: rows, camera: camera, fps: fps, config: config)
        try Task.checkCancellation()
        let (pieces, used) = try ReplayBallFlight.ball(rows: rows, camera: camera, fps: fps, config: config,
                                                       bounces: bounces)
        let crossings = stats.crossingEvents.map { MatchReplay.Event.netCrossing(at: $0.timeS) }
        let events = (bounces.map(\.event) + crossings).enumerated()
            .sorted { ($0.element.timeS, $0.offset) < ($1.element.timeS, $1.offset) }
            .map(\.element)
        let shared = MatchReplay.shared(stats: stats, config: config)
        return MatchReplay(
            court: shared.court, gravityMS2: config.gravityMS2, video: shared.video, rallies: shared.rallies,
            synthetic: false, camera: camera.view, players: players, playerRateHz: rate, ball: pieces, events: events,
            quality: quality(pieces: pieces, used: used, players: players.count, camera: camera,
                             duration: video.durationS))
    }

    /// replay.py `_bounces` without events.jsonl: the stats' IN/OUT calls with a finite court
    /// position, in time order. Their positions are rounded to the millimetre, as replay.py
    /// rounds them, because the ball's arcs are pinned to them.
    static func bounces(_ stats: GameStats) -> [ReplayBounce] {
        stats.inOutCalls.filter { $0.court.x.isFinite && $0.court.y.isFinite }
            .map { call in
                ReplayBounce(time: call.timeS,
                             court: CourtPoint(x: pythonRound(call.court.x, 3), y: pythonRound(call.court.y, 3)),
                             call: call.call, nearLine: call.nearBoundary)
            }
            .enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
    }

    /// The replay's quality numbers and warnings (unrounded, unlike replay.py's JSON).
    private static func quality(pieces: [MatchReplay.BallPiece], used: Double, players: Int, camera: ReplayCamera,
                                duration: Double) -> MatchReplay.Quality {
        func covered(_ quality: MatchReplay.FlightQuality) -> Double {
            pythonSum(pieces.filter { $0.quality == quality }.map { $0.t1 - $0.t0 })
        }
        let fitted = covered(.fitted), approximate = covered(.approximate), bridged = covered(.bridged)
        var warnings = [Warning.ballHeightEstimated, Warning.playersArePositions]
        if approximate != 0 || bridged != 0 { warnings.append(Warning.estimatedFlight) }
        if !camera.focalEstimated { warnings.append(Warning.lensAssumed) }
        if pieces.isEmpty { warnings.append(Warning.noBallFlight) }
        return MatchReplay.Quality(
            ballObservationsUsed: used, ballFittedS: fitted, ballApproximateS: approximate, ballBridgedS: bridged,
            ballTimeFraction: duration != 0 ? pythonSum([fitted, approximate, bridged]) / duration : 0,
            playerCount: players, warnings: warnings)
    }

    /// Python's `round(value, digits)`: the decimal with `digits` places nearest the double's
    /// exact value (ties to even), read back as the nearest double. Scaling by 10^digits and
    /// rounding instead differs where the scaled value isn't exact, such as 1.0005 (Python: 1.0).
    static func pythonRound(_ value: Double, _ digits: Int) -> Double {
        guard value.isFinite else { return value }
        return Double(String(format: "%.\(digits)f", value)) ?? value
    }
}

/// One analyzed frame as the replay reads it: a row of the desktop's tracks.jsonl.
struct ReplayRow: Sendable {
    /// Seconds from the start of the video.
    let time: Double
    /// People at or above the player confidence, in detection order.
    let players: [Detection]
    /// The tracked ball's centre, image pixels, where it was observed (not interpolated).
    let ball: PixelPoint?
}

/// A bounce candidate: one of the stats' IN/OUT calls.
struct ReplayBounce: Sendable {
    let time: Double
    /// Court metres, rounded to the millimetre (replay.py's `court_m`).
    let court: CourtPoint
    let call: Bounce.Call
    let nearLine: Bool

    var event: MatchReplay.Event { .bounce(at: time, court: court, call: call, nearLine: nearLine) }
}

extension ReplayUnavailable {
    /// replay.py's reasons, word for word. The app reads a game's files itself: no saved
    /// detections is `noTrackingData`, and files that don't decode are `unreadableFiles`.
    public static let noTrackingData =
        ReplayUnavailable("This game has no saved tracking data. Analyze its video again to build a replay.")
    public static let unreadableFiles = ReplayUnavailable("This game's analysis files couldn't be read.")
    public static let calibrationMismatch = ReplayUnavailable("The court calibration doesn't match this video.")
    public static let incompleteTracking = ReplayUnavailable("This game's tracking data is incomplete.")
    public static let invalidCalibration = ReplayUnavailable("This game's court calibration is invalid. Recalibrate it.")
    public static let cameraBelowCourt =
        ReplayUnavailable("The court calibration doesn't place the camera above the court. Recalibrate it.")
    public static let reconstructionFailed = ReplayUnavailable("This game's tracking data couldn't be reconstructed.")
}

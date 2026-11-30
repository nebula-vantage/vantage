import Foundation

/// The desktop pipeline's `config.py` values the on-device statistics engine uses, under Swift
/// names. Defaults equal config.py; the stats parity fixtures (tools/coreml/make_stats_fixtures.py)
/// record the Python values, so a drift fails `swift test`.
public struct StatsConfig: Codable, Sendable, Equatable {
    // CONFIG["detection"]
    /// People below this confidence aren't players.
    public var playerConfidence = 0.25
    /// Paddles below this confidence don't suppress bounce candidates.
    public var paddleConfidence = 0.20

    // CONFIG["court"]
    /// Outer court size: doubles/singles width and baseline-to-baseline length.
    public var courtWidthM = 6.10
    public var courtLengthM = 13.41
    /// Smallest marked court accepted, as a fraction of the frame's area.
    public var minCourtAreaFraction = 0.005
    /// A corner may lie this share of the frame's shorter side outside the frame: a fence or
    /// corner mount often cuts one off just past the edge.
    public var cornerMarginFraction = 0.12
    /// Bounce calls this close to a line are flagged "near_boundary".
    public var lineToleranceM = 0.10
    /// Points this close to the homography's horizon have no court position.
    public var projectionEpsilon = 1e-9
    /// Floating-point tolerance on the inclusive court lines.
    public var boundaryEpsilonM = 1e-5

    // CONFIG["trajectory"] (interpolate_gap_s is tracker.interpolateGapSeconds)
    /// Display-only extrapolation after a track's last observation.
    public var coastSeconds = 0.10
    /// Total window and degree of the local polynomial that smooths ball positions.
    public var smoothWindowSeconds = 0.12
    public var smoothDegree = 2
    /// Faster court-plane speeds between frames are projection spikes, not measurements.
    public var maxProjectedSpeedKmh = 180.0

    // CONFIG["bounce"]
    /// Contacts projecting further outside the court than this aren't bounces.
    public var bounceMaxOutsideCourtM = 2.0
    /// Raw image-y motion fitted on each side of a candidate kink.
    public var bounceFitHalfWindowSeconds = 0.12
    /// Observations needed on each side of a kink.
    public var bounceMinSideObservations = 3
    /// Descent and ascent needed, in frame heights per second.
    public var bounceMinVerticalVelocityHeightsPerSecond = 0.03
    /// Relative error reduction of the hinge fit over one line.
    public var bounceMinFitImprovement = 0.45
    /// Tinier jitter, in frame heights, isn't a bounce.
    public var bounceMinSingleRMSEHeight = 0.0008
    /// Only the strongest candidate within this time of another is kept.
    public var bounceCooldownSeconds = 0.25
    /// A paddle within this many frame diagonals of the contact makes it a hit, not a bounce.
    public var bouncePaddleRadiusDiagonals = 0.045

    // CONFIG["stats"]
    /// A crossing has to clear the net by this much on both sides.
    public var netDeadbandM = 0.25
    /// Observed support needed on each side of the net.
    public var crossingSupportSeconds = 0.04
    public var crossingCooldownSeconds = 0.20
    /// A missing or still ball for this long ends a rally.
    public var rallyGapSeconds = 2.0
    public var inactiveSpeedKmh = 1.0
    /// Window of the median speed filter.
    public var speedSmoothWindowSeconds = 0.25
    /// Below this share of frames with a ball, the evidence is "limited".
    public var lowCoverageFraction = 0.30

    // CONFIG["replay"]
    /// People this far past a sideline, or behind a baseline, can still be players.
    public var playerSideMarginM = 1.5
    public var playerEndMarginM = 2.5

    // CONFIG["runtime"]
    public var schemaVersion = 2

    /// Ball tracking and the interpolation gate (CONFIG["detection"], CONFIG["ball_tracker"] and
    /// trajectory.interpolate_gap_s).
    public var tracker = BallTrackerConfig()

    public init() {}
}

import Foundation

/// The desktop pipeline's `config.py` values the 3D replay uses (CONFIG["replay"], plus the court
/// and kitchen sizes), under Swift names. Defaults equal config.py; the replay parity fixtures
/// record the Python values, so a drift fails `swift test`.
public struct ReplayConfig: Codable, Sendable, Equatable {
    // CONFIG["court"] and CONFIG["heatmap"]
    public var courtWidthM = 6.10
    public var courtLengthM = 13.41
    /// Non-volley zone depth on each side of the net (seven feet).
    public var kitchenDepthM = 2.1336

    // CONFIG["replay"]
    /// Player positions per second of video; the ball is analytic (flight pieces).
    public var sampleRateHz = 30.0
    public var gravityMS2 = 9.81
    /// The net is 36 in high at the posts and 34 in at the centre.
    public var netPostHeightM = 0.914
    public var netCenterHeightM = 0.864
    /// Plausible focal lengths, in image widths.
    public var focalRangeWidths: [Double] = [0.3, 4.0]
    /// A typical phone main lens, when the court's perspective can't tell.
    public var defaultFocalWidths = 0.75
    /// Far/near court depth needed to estimate the lens.
    public var minPerspectiveRatio = 1.15
    /// A camera at or below the court plane is a bad calibration.
    public var minCameraHeightM = 0.2
    /// People this far past a sideline, or behind a baseline, can still be players.
    public var playerSideMarginM = 1.5
    public var playerEndMarginM = 2.5
    /// Doubles; singles leaves one slot per side unused.
    public var playersPerSide = 2
    /// Prefer the detection a slot already follows.
    public var playerContinuityBonusM = 1.0
    /// Slot jumps faster than a sprint are rejected.
    public var playerMaxSpeedMS = 9.0
    /// Box jitter allowed on top of the speed limit.
    public var playerJumpSlackM = 0.75
    /// After this long without a position, a slot may pick up anyone on its side.
    public var playerReacquireS = 2.0
    /// Shorter flickers of a slot are dropped.
    public var playerMinFragmentS = 0.3
    /// Slot positions are smoothed across shorter gaps.
    public var playerGapFillS = 0.5
    /// Box-bottom jitter as a fraction of the box's height.
    public var playerFootJitterHeights = 0.03
    /// The smoother's typical player acceleration.
    public var playerAccelMS2 = 6.0
    /// Foot positions this many standard deviations from the smoothed path are ignored...
    public var playerGateSigmas = 3.5
    /// ...unless they persist this long.
    public var playerGateResetS = 0.2
    /// Slots seen for less of the video are hidden.
    public var playerMinCoverage = 0.15
    /// Heights estimated from box tops are clamped to this range.
    public var playerHeightRangeM: [Double] = [1.4, 2.1]
    /// Longer ball losses end a flight arc.
    public var ballMaxGapS = 0.20
    /// The smallest arc worth fitting.
    public var ballMinObservations = 3
    /// Fewer observations, or a shorter arc, make an arc approximate.
    public var ballFitMinObservations = 6
    public var ballFitMinSpanS = 0.15
    /// Expected detection jitter, in frame diagonals.
    public var ballPixelSigmaDiagonals = 0.0015
    /// A residual this large (frame diagonals) marks a point as off the arc.
    public var ballPointToleranceDiagonals = 0.0035
    /// A trusted arc's RMS residual stays below this (frame diagonals).
    public var ballFittedRMSDiagonals = 0.002
    /// Consecutive off-arc points for this long end the arc.
    public var ballBreakRunS = 0.05
    /// Typical rally height, a weak prior.
    public var ballHeightPriorM = 1.0
    /// Weak: long arcs are fixed by gravity, not the prior.
    public var ballHeightPriorSigmaM = 1.5
    /// A strong prior for arcs gravity alone can't place.
    public var ballFallbackSigmaM = 0.35
    /// Bounce candidates pin nearby arc ends to the court...
    public var bounceAnchorSigmaM = 0.25
    /// ...including across this much unobserved flight.
    public var bounceAnchorReachS = 0.3
    /// Fit noise slightly below the court is allowed.
    public var ballGroundToleranceM = 0.25
    /// Arcs above any plausible lob are rejected.
    public var ballMaxHeightM = 8.0
    /// Arcs faster than any plausible drive are rejected.
    public var ballMaxSpeedMS = 40.0
    /// Stricter for approximate and bridged flight.
    public var ballEstimatedMaxSpeedMS = 25.0
    /// Arcs this far outside the court are rejected.
    public var ballCourtMarginM = 4.0
    /// Arcs are joined across shorter gaps with ballistic flight.
    public var bridgeMaxGapS = 0.8

    public init() {}
}

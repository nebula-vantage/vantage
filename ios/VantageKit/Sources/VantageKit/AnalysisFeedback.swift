import Foundation

/// Capture/review feedback from actual observation counts. Coverage is not accuracy,
/// an in-play percentage, a shot count, or evidence about a particular player's skill.
public struct AnalysisFeedback: Sendable {
  public let trackedFraction: Double?
  public let headline: String
  public let advice: String

  public init(frames: Int, trackedFrames: Int) {
    guard frames > 0, (0...frames).contains(trackedFrames) else {
      trackedFraction = nil
      headline = "Tracking coverage is unavailable."
      advice = "Replay the video to review any available overlays."
      return
    }
    let share = Double(trackedFrames) / Double(frames)
    trackedFraction = share
    switch share {
    case 0: headline = "No ball track was established."
    case ..<0.2: headline = "Ball tracking was sparse."
    case ..<0.6: headline = "Ball tracking was intermittent."
    default: headline = "Ball tracking covered much of this clip."
    }
    advice =
      share < 0.6
      ? "Try a fixed landscape camera with the whole court visible, good light and an unobstructed ball. Review the overlays before using estimated stats."
      : "Replay the overlays to check what was tracked before using estimated stats."
  }
}

public enum LiveTrackingFeedback: String, Sendable {
  case off = "Live tracking off"
  case waiting = "Waiting for a fresh camera sample"
  case tracked = "Ball track observed"
  case candidate = "Ball candidate · not yet tracked"
  case searching = "Looking for the ball"

  public static func evaluate(
    enabled: Bool, capturedAt: Date?, now: Date,
    hasTrack: Bool, candidateCount: Int
  ) -> Self {
    guard enabled else { return .off }
    guard let capturedAt else { return .waiting }
    let age = now.timeIntervalSince(capturedAt)
    guard age >= 0, age < 0.6 else { return .waiting }
    if hasTrack { return .tracked }
    return candidateCount > 0 ? .candidate : .searching
  }
}

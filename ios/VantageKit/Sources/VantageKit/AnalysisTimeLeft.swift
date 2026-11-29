import Foundation

/// How long an on-device analysis has left, from the progress made since `start` (a progress
/// value) and the time that took, as the web app estimates its own from recent progress (app.js
/// analysisTimeLeft). Nil until there's a steady pace to go on: 5% of the frames and 4 seconds.
public enum AnalysisTimeLeft {
    public static func estimate(progress: Double, elapsed: TimeInterval, from start: Double = 0) -> TimeInterval? {
        guard progress.isFinite, elapsed.isFinite, start.isFinite, progress < 1, elapsed >= 4,
              progress - start >= 0.05 else {
            return nil
        }
        return elapsed * (1 - progress) / (progress - start)
    }

    /// "about 3 min left" or "less than a minute left", as the web says it.
    public static func text(_ seconds: TimeInterval) -> String {
        seconds < 50 ? "less than a minute left" : "about \(Int((seconds / 60).rounded())) min left"
    }
}

import SwiftUI
import VantageKit

/// Progress of an on-device analysis: a bar and "Analyzing · 62%", then "· about 2 min left" once
/// `startedAt` gives a steady pace. A nil `fraction` means the analysis hasn't started yet (the
/// video is still being copied) and reads "Preparing…".
struct AnalysisProgressView: View {
    let fraction: Double?
    var startedAt: Date? = nil
    /// The progress when `startedAt` was taken.
    var startProgress: Double = 0

    private var clamped: Double? { fraction.map { min(1, max(0, $0)) } }

    var body: some View {
        ProgressView(value: clamped) {
            EmptyView()
        } currentValueLabel: {
            Text(clamped.map { ["Analyzing · \(Format.percent($0))", timeLeft($0)].compactMap { $0 }.joined(separator: " · ") }
                ?? "Preparing…")
        }
        .progressViewStyle(BarProgressStyle())
    }

    /// Redrawn with each progress update, which comes many times a second during analysis.
    private func timeLeft(_ progress: Double) -> String? {
        guard let startedAt,
              let seconds = AnalysisTimeLeft.estimate(progress: progress, elapsed: Date.now.timeIntervalSince(startedAt),
                                                      from: startProgress)
        else { return nil }
        return AnalysisTimeLeft.text(seconds)
    }
}

private struct BarProgressStyle: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Capsule()
                .fill(Theme.Colors.track)
                .frame(height: Theme.Size.progressBar)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(Theme.Colors.ink)
                            .frame(width: proxy.size.width * (configuration.fractionCompleted ?? 0))
                    }
                }
            if let label = configuration.currentValueLabel {
                label
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .monospacedDigit()
            }
        }
    }
}

#Preview {
    VStack(spacing: Theme.Spacing.m) {
        AnalysisProgressView(fraction: nil).card()
        AnalysisProgressView(fraction: 0).card()
        AnalysisProgressView(fraction: 0.62).card()
        AnalysisProgressView(fraction: 1).card()
        AnalysisProgressView(fraction: 1.4).card()
    }
    .padding(Theme.Spacing.l)
    .frame(maxHeight: .infinity)
    .background(Theme.Colors.background)
}

import SwiftUI
import VantageKit

/// The video currently being analyzed. Not tappable: there's nothing to open until it finishes.
/// Pause keeps the copied video to finish later; Cancel discards it.
struct PendingGameRow: View {
    let pending: RunImporter.Pending
    let pause: () -> Void
    let cancel: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Pickleball · Analyzing").monoLabel()
                Text(pending.sourceName.map { GameName.make(fileName: $0, analyzedAt: pending.createdAt, recordedAt: pending.recordedAt) }
                     ?? "Video from Photos")
                    .font(Theme.Fonts.title)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            }
            AnalysisProgressView(fraction: pending.progress, startedAt: pending.analysisStartedAt,
                                 startProgress: pending.progressAtStart)
            Text("Keep Vantage open; analysis pauses in the background.")
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Spacing.m) {
                if pending.video != nil {
                    Button("Pause and keep video", action: pause)
                        .buttonStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button("Cancel", action: cancel)
                    .font(Theme.Fonts.button)
                    .foregroundStyle(Theme.Colors.error)
                    .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Theme.Colors.ink)
        .card()
    }
}

/// Why the last import failed or was cancelled.
struct NoticeCard: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            Image(systemName: "exclamationmark.circle")
                .font(Theme.Fonts.headline)
                .foregroundStyle(Theme.Colors.warning)
                .accessibilityHidden(true)
            Text(message)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly)
                .font(Theme.Fonts.headline)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                .contentShape(.rect)
                .buttonStyle(.plain)
        }
        .card()
    }
}

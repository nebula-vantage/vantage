import SwiftUI
import VantageKit

/// Saved before inference starts so a crash, suspension or pause does not lose the staged input.
/// Resume is the one thing to do here; restarting or discarding sit in its More menu.
struct UnfinishedGameRow: View {
    let job: AnalysisJob
    let resume: () -> Void
    let restart: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Unfinished analysis").monoLabel(Theme.Colors.warning)
                Text(job.sourceName)
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                if let message = job.message {
                    Text(message)
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: Theme.Spacing.m) {
                Button("Resume analysis", systemImage: "arrow.clockwise", action: resume)
                    .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                Spacer(minLength: 0)
                Menu {
                    Button("Restart analysis", systemImage: "gobackward", action: restart)
                    Button("Discard", systemImage: "trash", role: .destructive, action: discard)
                } label: {
                    Label("More", systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                        .font(Theme.Fonts.headline)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
                        .contentShape(.rect)
                }
            }
        }
        .card()
    }
}

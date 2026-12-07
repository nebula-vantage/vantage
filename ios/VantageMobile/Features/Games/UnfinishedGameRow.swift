import SwiftUI
import VantageKit

/// Saved before inference starts so a crash, suspension or pause does not lose the staged input.
/// Resume is the one thing to do here; restarting or discarding sit in its More menu.
struct UnfinishedGameRow: View {
    let job: AnalysisJob
    let resume: () -> Void
    let restart: () -> Void
    let discard: () -> Void

    /// What happened. A pause or a failure saves its own message; an analysis cut short when Vantage
    /// closed (or iOS closed it in the background) has none, so the card says so rather than nothing.
    private var detail: String? {
        if let message = job.message { return message }
        switch job.state {
        case .importing, .ready, .running:
            return "Vantage closed before this analysis finished. Resume picks up where it stopped."
        case .paused, .failed:
            return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Unfinished analysis").monoLabel(Theme.Colors.warning)
                // Named as the analyzing card and the finished game name it ("Saturday evening
                // game", "Practice rallies"), not by its file name.
                Text(GameName.make(fileName: job.sourceName, analyzedAt: job.createdAt, recordedAt: job.recordedAt))
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                if let message = detail {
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

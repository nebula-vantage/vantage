import SwiftUI
import VantageKit

/// Saved before inference starts so a crash, suspension or pause does not lose the staged input.
struct UnfinishedGameRow: View {
    let job: AnalysisJob
    let resume: () -> Void
    let restart: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Unfinished analysis").monoLabel()
            Text(job.sourceName).font(Theme.Fonts.headline)
            if let message = job.message { Text(message).font(Theme.Fonts.footnote) }
            HStack {
                Button("Resume analysis", action: resume)
                    .buttonStyle(.borderedProminent)
                Menu("More", systemImage: "ellipsis") {
                    Button("Restart analysis", action: restart)
                    Button("Discard", role: .destructive, action: discard)
                }
            }
        }
        .card()
    }
}

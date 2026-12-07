import SwiftUI
import VantageKit

/// What the replay shows and how far to trust it, as the web's "About this replay": what each mark
/// is, how the replay was made, the replay's own caveats, and the gestures.
struct ReplayAboutSheet: View {
    let replay: MatchReplay

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("What you’re seeing") {
                    legend("Near team, on the camera’s side") { dot(Theme.Colors.ink) }
                    legend("Far team") { dot(Theme.Colors.opponent) }
                    legend("The ball, its shadow straight below and its path") { dot(Theme.Colors.accent) }
                    legend("Landed in") { LandingMark(call: .inBounds, uncertain: false, selected: false) }
                    legend("Landed out") { LandingMark(call: .out, uncertain: false, selected: false) }
                    legend("Close to a line") { LandingMark(call: .inBounds, uncertain: true, selected: false) }
                }
                Section("How it’s made") {
                    if replay.synthetic {
                        Text("The sample game’s replay is generated play that follows its rallies, net crossings "
                             + "and landing spots, so you can see what a replay of your own game looks like.")
                    } else {
                        Text("Vantage rebuilt this game from the one camera that recorded it. The court you marked "
                             + "places the camera; players stand where their feet were seen; the ball flies arcs "
                             + "fitted to where it was tracked, with gravity filling in its height.")
                    }
                    Text("Built on this iPhone from the game’s saved analysis. Nothing is uploaded.")
                }
                if !replay.quality.warnings.isEmpty {
                    Section("Keep in mind") {
                        ForEach(replay.quality.warnings, id: \.self) { Text($0) }
                    }
                }
                Section("Controls") {
                    Text("Drag to turn the court, pinch to zoom, and drag with two fingers to move it. Pick a view "
                         + "to go back to it.")
                    Text("Skip between rallies with the buttons beside Play, or slow the replay down to follow a shot.")
                }
            }
            .navigationTitle("About this replay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func legend(_ title: String, @ViewBuilder mark: () -> some View) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            mark()
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
            Text(title)
        }
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 12, height: 12)
    }
}

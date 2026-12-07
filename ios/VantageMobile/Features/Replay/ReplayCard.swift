import SwiftUI
import VantageKit

/// The game screen's way into the 3D replay: the court in perspective on the video colour, as the
/// sample's video card draws it, beside what the replay is. Shown once there's a replay to see:
/// always for the sample game, and for a game of your own once its court is marked and measured.
struct ReplayCard: View {
    /// Nil for the sample game.
    let run: AnalysisRun?

    var body: some View {
        NavigationLink(value: GameRoute.replay(run)) {
            HStack(spacing: Theme.Spacing.m) {
                CourtMotif()
                    .padding(.horizontal, Theme.Spacing.xs)
                    .padding(.top, Theme.Spacing.s)
                    .frame(width: 92, height: 60)
                    .background(Theme.Colors.videoBackground,
                                in: .rect(cornerRadius: Theme.Radius.control, style: .continuous))
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("3D replay")
                        .font(Theme.Fonts.headline)
                        .foregroundStyle(Theme.Colors.ink)
                    Text("Every rally from any angle, shot by shot")
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkTertiary)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.card)
        .accessibilityHint("Opens the game in 3D")
        .accessibilityIdentifier("game.replay")
    }
}

#Preview {
    NavigationStack {
        VStack(spacing: Theme.Spacing.m) {
            ReplayCard(run: nil)
            ReplayCard(run: nil).dynamicTypeSize(.accessibility2)
        }
        .padding(Theme.Spacing.l)
        .frame(maxHeight: .infinity)
        .background(Theme.Colors.background)
    }
}

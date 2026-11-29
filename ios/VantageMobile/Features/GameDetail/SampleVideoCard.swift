import SwiftUI
import VantageKit

/// The sample game's place for a video: it has none, so the card shows the brand panel's court
/// on the video colour with the same badges a game's video has, as the web's sample does.
struct SampleVideoCard: View {
    let stats: GameStats?

    var body: some View {
        let tracked = stats?.quality.ballDetectionCoverage
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            CourtMotif()
                .padding(.top, Theme.Spacing.xl)
                .padding(.horizontal, Theme.Spacing.xl)
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 9, contentMode: .fit)
                .background(Theme.Colors.videoBackground)
                .overlay(alignment: .bottom) {
                    HStack {
                        badge(stats.map { "\(Format.duration($0.video.durationS)) analysis" } ?? Format.missing,
                              color: Theme.Colors.headingOnDark)
                        Spacer(minLength: Theme.Spacing.s)
                        badge("\(Format.percent(tracked)) of frames tracked", color: Theme.Colors.positiveOnDark)
                    }
                    .padding(Theme.Spacing.m)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                .clipShape(.rect(cornerRadius: Theme.Radius.card, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Sample game, no video")
                .accessibilityValue("\(Format.percent(tracked)) of frames tracked")
            Text(SampleGame.caption)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkSecondary)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(Theme.Fonts.label)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.xs)
            .background(Theme.Colors.scrim, in: .rect(cornerRadius: Theme.Radius.badge))
    }
}

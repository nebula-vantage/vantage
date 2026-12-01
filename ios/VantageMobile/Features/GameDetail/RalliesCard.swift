import SwiftUI
import VantageKit

/// The game's rallies in order: when each ran, how many shots crossed the net and how much of it
/// the ball was seen. With a video, a rally plays from its start when tapped.
struct RalliesCard: View {
    let rallies: [Rally]
    /// False without enough ball evidence to find rallies: then there's no count to give, as the
    /// game tiles read "—" rather than 0.
    var measured = true
    /// Plays the video from a moment; nil without a video (the sample game).
    var watch: ((Double) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Rallies")
                    .font(Theme.Fonts.title)
                    .foregroundStyle(Theme.Colors.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if measured {
                    Text(Format.count(rallies.count, "rally", "rallies")).monoLabel()
                }
            }
            if !measured {
                Text("Rallies need the ball seen crossing the net, and this game doesn't have enough ball "
                     + "evidence to find them.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if rallies.isEmpty {
                Text("No rallies with a shot over the net were found. Rallies need the ball seen crossing the "
                     + "net, so they're missed when it's hard to see.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rallies.enumerated()), id: \.element.id) { index, rally in
                        if index > 0 { Divider().overlay(Theme.Colors.hairline) }
                        row(rally, longest: rallies.count > 1 && rally.shots == rallies.map(\.shots).max())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder
    private func row(_ rally: Rally, longest: Bool) -> some View {
        let content = HStack(spacing: Theme.Spacing.m) {
            Text("\(rally.id)")
                .font(Theme.Fonts.label)
                .monospacedDigit()
                .foregroundStyle(Theme.Colors.inkSecondary)
                .frame(width: 26, height: 26)
                .background(Theme.Colors.track, in: .rect(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                HStack(spacing: Theme.Spacing.s) {
                    Text(Format.count(rally.shots, "shot", "shots"))
                        .font(Theme.Fonts.headline)
                        .foregroundStyle(Theme.Colors.ink)
                    if longest && rally.shots > 1 {
                        Text("Longest").monoLabel(Theme.Colors.accent)
                    }
                }
                Text("\(Format.duration(rally.startS))–\(Format.duration(rally.endS)) · "
                     + "ball seen \(Format.percent(rally.ballObservationCoverage))")
                    .font(Theme.Fonts.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
            Spacer(minLength: 0)
            if watch != nil {
                Image(systemName: "play.fill")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Theme.Spacing.s)
        .frame(minHeight: Theme.Size.minTouch)
        .contentShape(.rect)

        if let watch {
            Button {
                UsageReporter.shared.track("rally_watched")
                watch(max(0, rally.startS - 0.5))
            } label: { content }
                .buttonStyle(.plain)
                .accessibilityHint("Plays this rally")
        } else {
            content
        }
    }
}

#Preview {
    ScrollView {
        RalliesCard(rallies: GameStats.sample.rallies) { _ in }
            .padding(Theme.Spacing.l)
    }
    .background(Theme.Colors.background)
}

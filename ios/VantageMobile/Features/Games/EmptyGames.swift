import SwiftUI

/// No games yet: what the library will hold, a real button into the sample game for someone with
/// no clip at hand, then three filming tips for the first recording.
struct EmptyGames: View {
    private static let tips = [
        (step: "01", title: "Steady behind the baseline", detail: "Fence mount or tripod at chest height or higher."),
        (step: "02", title: "All four outer corners in view", detail: "Use 0.5× or 1× wide so the full court stays visible."),
        (step: "03", title: "Matches, drills, or club replays", detail: "1080p at 60 fps — or any saved court-camera clip."),
    ]

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            VStack(spacing: Theme.Spacing.l) {
                CourtDiagram(court: .pickleball)
                    .frame(width: Theme.Size.emptyCourt)
                    .accessibilityHidden(true)
                VStack(spacing: Theme.Spacing.s) {
                    Text("Your next game starts here.")
                        .font(Theme.Fonts.heading)
                        .tracking(Theme.Fonts.headingTracking)
                        .foregroundStyle(Theme.Colors.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Each game you add shows its rallies, where the ball landed and a 3D replay, "
                         + "with a practice plan from your coach.")
                        .font(Theme.Fonts.callout)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
                .multilineTextAlignment(.center)
                // Above the tips: below them it was off the first screen, so someone with no clip at
                // hand never saw there's a sample game.
                NavigationLink(value: GameRoute.sample) {
                    Label("Explore the sample game", systemImage: "play.circle")
                }
                .buttonStyle(.secondary)
                .accessibilityHint("Opens a synthetic game to look around")
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text("Filming tips").monoLabel()
                ForEach(Self.tips, id: \.step) { tip in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                        Text(tip.step)
                            .monoLabel()
                            .frame(width: 24, alignment: .leading)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            Text(tip.title)
                                .font(Theme.Fonts.headline)
                                .foregroundStyle(Theme.Colors.ink)
                            Text(tip.detail)
                                .font(Theme.Fonts.footnote)
                                .foregroundStyle(Theme.Colors.inkSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.top, Theme.Spacing.l)
            .overlay(alignment: .top) {
                Rectangle().fill(Theme.Colors.hairline).frame(height: Theme.Size.hairline)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.xl)
        .frame(maxWidth: .infinity)
        .background(Theme.Colors.surfaceFaint, in: shape)
        .overlay {
            shape.strokeBorder(Theme.Colors.hairline,
                               style: StrokeStyle(lineWidth: Theme.Size.hairline, dash: [Theme.Size.dash]))
        }
    }
}

#Preview("Light") {
    NavigationStack {
        ScrollView { EmptyGames().padding(Theme.Spacing.l) }
            .background(Theme.Colors.background)
    }
}

#Preview("Dark") {
    NavigationStack {
        ScrollView { EmptyGames().padding(Theme.Spacing.l) }
            .background(Theme.Colors.background)
    }
    .preferredColorScheme(.dark)
}

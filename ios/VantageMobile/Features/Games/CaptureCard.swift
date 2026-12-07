import SwiftUI

/// The one way into a new game, at the top of Games and at the end of the sample game: record a
/// match with the camera or import a video (Photos or Files), side by side on the brand panel, with
/// the privacy promise under them. While a video is being analyzed both wait, and the card says
/// so instead of only dimming them. The buttons stack at accessibility text sizes.
struct CaptureCard: View {
    let record: () -> Void
    let importVideo: () -> Void
    /// A video is being analyzed: another can't start until it finishes.
    var busy = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Add a game").monoLabel(Theme.Colors.inkOnDark)
                Text("Bring your game into focus.")
                    .font(Theme.Fonts.tileTitle)
                    .tracking(Theme.Fonts.tileTitleTracking)
                    .foregroundStyle(Theme.Colors.headingOnDark)
                    .accessibilityAddTraits(.isHeader)
                Text("Film from behind the baseline, or bring in a match video. Vantage tracks the ball and players on this iPhone.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkOnDark)
            }
            .fixedSize(horizontal: false, vertical: true)
            actions
            footnote
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.videoBackground, in: shape)
        .overlay { shape.strokeBorder(Theme.Colors.panelLine, lineWidth: Theme.Size.hairline) }
        .environment(\.colorScheme, .dark)
    }

    private var actions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
            : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
        return layout {
            Button(action: record) {
                Label("Record a match", systemImage: "video.fill")
            }
            .buttonStyle(PanelButtonStyle())
            Button(action: importVideo) {
                Label("Import a video", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(PanelButtonStyle(prominent: false))
        }
        .labelStyle(PanelLabelStyle())
        .disabled(busy)
    }

    private var footnote: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Image(systemName: busy ? "hourglass" : "lock.fill")
                .font(Theme.Fonts.footnote)
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
            Text(busy ? "You can add another game when this analysis finishes."
                      : "Analyzed on this iPhone. Your videos aren’t uploaded, and no account is needed.")
                .font(Theme.Fonts.footnote)
                .foregroundStyle(Theme.Colors.inkOnDark)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The icon beside the title, as one unit that wraps as a whole at large text sizes.
private struct PanelLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            configuration.icon.imageScale(.small)
            configuration.title.lineLimit(2).minimumScaleFactor(0.85)
        }
    }
}

#Preview("Light") {
    VStack(spacing: Theme.Spacing.l) {
        CaptureCard(record: {}, importVideo: {})
        CaptureCard(record: {}, importVideo: {}, busy: true)
    }
    .padding(Theme.Spacing.l)
    .frame(maxHeight: .infinity)
    .background(Theme.Colors.background)
}

#Preview("Dark") {
    CaptureCard(record: {}, importVideo: {})
        .padding(Theme.Spacing.l)
        .frame(maxHeight: .infinity)
        .background(Theme.Colors.background)
        .preferredColorScheme(.dark)
}

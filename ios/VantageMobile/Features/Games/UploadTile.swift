import SwiftUI

/// "Bring your game into focus.": the way into analyzing a video, at the top of Games and at the
/// end of the sample game, where there's otherwise nothing to do next. The icon sits beside the
/// text, as on the web at phone width; at accessibility sizes it moves above so the text keeps the
/// tile's width.
struct UploadTile: View {
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.l))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.l))
        return Button(action: action) {
            layout {
                // A fixed square, as on the web, so the arrow stops growing before it outgrows it.
                Image(systemName: "arrow.up")
                    .font(Theme.Fonts.title)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(Theme.Colors.surface)
                    .frame(width: Theme.Size.tileIcon, height: Theme.Size.tileIcon)
                    .background(Theme.Colors.ink, in: .rect(cornerRadius: Theme.Radius.tileIcon, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                        Text("Bring your game into focus.")
                            .font(Theme.Fonts.tileTitle)
                            .tracking(Theme.Fonts.tileTitleTracking)
                        Text("Upload a match video. Review the play. Find your next practice focus.")
                            .font(Theme.Fonts.footnote)
                            .foregroundStyle(Theme.Colors.inkSecondary)
                    }
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("Analyze a video")
                        Image(systemName: "arrow.up.right").accessibilityHidden(true)
                    }
                    .font(Theme.Fonts.headline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
        }
        .buttonStyle(.card)
    }
}

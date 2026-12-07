import SwiftUI

// Liquid Glass (iOS 26 and later) for the controls that float over content: the video's controls
// and badges, court marking's actions and magnifier, and filter chips. Content itself (cards,
// tiles, the court diagrams) stays solid so it stays legible, as Apple's guidance has it: glass
// is the layer above the content, not the content. Toolbars and sheets get the system's glass on
// their own. Before iOS 26 each helper falls back to the app's own look.

extension View {
    /// Glass in `shape`, tinted and reacting to touch when asked; before iOS 26, `fallback` fills
    /// the shape, outlined in `fallbackStroke` if given.
    @ViewBuilder
    func glass<S: Shape>(in shape: S, tint: Color? = nil, interactive: Bool = false,
                         fallback: some ShapeStyle, fallbackStroke: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(liquidGlass(tint: tint, interactive: interactive), in: shape)
        } else {
            background(fallback, in: shape)
                .overlay { if let fallbackStroke { shape.stroke(fallbackStroke, lineWidth: Theme.Size.hairline) } }
        }
    }

    /// A button in glass: prominent for a screen's main action floating over content, plain
    /// otherwise. Before iOS 26, the app's primary and secondary styles.
    func glassButton(prominent: Bool = false) -> some View {
        modifier(GlassButton(prominent: prominent))
    }
}

@available(iOS 26.0, *)
private func liquidGlass(tint: Color?, interactive: Bool) -> Glass {
    var glass = Glass.regular
    if let tint { glass = glass.tint(tint) }
    if interactive { glass = glass.interactive() }
    return glass
}

private struct GlassButton: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                // Ink, as the app's primary button: dark glass in light mode, light in dark.
                content.buttonStyle(.glassProminent).tint(Theme.Colors.ink).foregroundStyle(Theme.Colors.surface)
            } else {
                content.buttonStyle(.glass).foregroundStyle(Theme.Colors.ink)
            }
        } else if prominent {
            content.buttonStyle(.primary)
        } else {
            content.buttonStyle(.secondary)
        }
    }
}

/// Glass shapes that sit close together, grouped so they blend and morph into each other
/// (`GlassEffectContainer`, iOS 26); laid out as given before.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// A small label over video, as the "41% of frames tracked" badge: dark glass on iOS 26, the dark
/// scrim before, whatever the app's appearance. Darker than the controls' glass, so its text stays
/// legible where the video is bright (a white wall, a sunlit court).
struct VideoBadge: View {
    let text: String
    var color: Color = Theme.Colors.headingOnDark

    var body: some View {
        Text(text)
            .font(Theme.Fonts.label)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Theme.Spacing.s + Theme.Spacing.xxs)
            .padding(.vertical, Theme.Spacing.xs + Theme.Spacing.xxs)
            .glass(in: .capsule, tint: Theme.Colors.badgeGlass, fallback: Theme.Colors.scrim)
            .environment(\.colorScheme, .dark)
    }
}

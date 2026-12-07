import SwiftUI

/// The layout both sign-in screens share: the dark brand panel above the form, which sits on the
/// page background (side by side on the web's desktop layout and in landscape on the phone,
/// stacked in portrait), and the footnote under it. Where the form wouldn't otherwise fit the
/// first screen (Create account on a 6.3-inch iPhone put its button below the fold), the panel's
/// court shrinks or steps aside, sized once for the screen so nothing moves while you type.
struct AuthScreen<Form: View>: View {
    @ViewBuilder let form: Form

    @State private var panelHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    /// The screen's height for the content, without the keyboard.
    @State private var viewportHeight: CGFloat = 0
    @State private var motifHeight = Theme.Size.courtMotif
    /// The viewport height the court was last fitted to.
    @State private var fittedFor: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    /// Whether the panel is still behind the status bar, which then draws in white.
    @State private var panelUnderStatusBar = true
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        if verticalSizeClass == .compact {
            sideBySide
        } else {
            stacked
        }
    }

    /// Landscape on iPhone: the panel beside the form, as on the web's desktop layout. Stacked, the
    /// panel alone filled the screen and every field started below the fold.
    private var sideBySide: some View {
        HStack(spacing: 0) {
            ScrollView {
                // No court: beside a form there's no room for it.
                BrandPanel(motifHeight: 0)
                    .padding(.top, Theme.Spacing.l)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: 340)
            .background(Theme.Colors.videoBackground.ignoresSafeArea())
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    form
                    StatusNote("Your account and games are saved on this iPhone.")
                }
                .frame(maxWidth: 520, alignment: .leading)
                .padding(Theme.Spacing.xl)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.Colors.background.ignoresSafeArea())
        }
    }

    private var stacked: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BrandPanel(motifHeight: motifHeight)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { panelHeight = $0 }
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    form
                    StatusNote("Your account and games are saved on this iPhone.")
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.top, Theme.Spacing.xxl)
                .padding(.bottom, Theme.Spacing.xl)
                .background(Theme.Colors.background)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                contentHeight = height
                fitMotif()
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size.height, initial: true) { _, height in
                    viewportHeight = height
                    fitMotif()
                }
            }
            .ignoresSafeArea(.keyboard)
        }
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            // The visible rect starts at the top of the screen; the status bar fills the top inset.
            geometry.visibleRect.minY + geometry.contentInsets.top / 2 < panelHeight
        } action: { _, underStatusBar in
            panelUnderStatusBar = underStatusBar
        }
        #if DEBUG
        .debugScrollAnchor("sign-in screens")
        #endif
        // The panel colour runs under the status bar and shows when you pull past the top; the
        // page colour shows past the bottom.
        .background {
            VStack(spacing: 0) {
                Theme.Colors.videoBackground
                Theme.Colors.background
            }
            .ignoresSafeArea()
        }
        .statusBar(overPanel: panelUnderStatusBar, page: colorScheme)
    }

    /// Gives the court the room left on the first screen once everything else fits: all of it
    /// where there's room, less where there's some, none under `minimumMotif` (too small to read
    /// as a court). Once per viewport height, so error messages or the keyboard don't resize it.
    private func fitMotif() {
        guard contentHeight > 0, viewportHeight > 0, fittedFor != viewportHeight else { return }
        fittedFor = viewportHeight
        let room = viewportHeight - (contentHeight - motifHeight)
        let fitted = room >= Theme.Size.courtMotif ? Theme.Size.courtMotif : room >= Self.minimumMotif ? room : 0
        if abs(fitted - motifHeight) > 1 { motifHeight = fitted }
    }

    private static var minimumMotif: CGFloat { 56 }
}

private extension View {
    /// White status bar text over the panel; over the form, the page's own (dark text on the light
    /// page, white on the dark one). Before iOS 27 the style can't be set per screen, so the status
    /// bar is hidden rather than drawn dark on dark.
    @ViewBuilder func statusBar(overPanel: Bool, page: ColorScheme) -> some View {
        if #available(iOS 27.0, *) {
            toolbarColorScheme(overPanel ? .dark : page, for: .statusBar)
        } else {
            statusBarHidden()
        }
    }
}

/// The wordmark, the headline, three short lines and the court, on the panel colour. At
/// accessibility text sizes the panel keeps the wordmark and headline only: with the lines and
/// the court it filled more than the first screen, putting the form a scroll or two below.
private struct BrandPanel: View {
    /// The court's height: `Theme.Size.courtMotif`, less when the screen is short (`AuthScreen`).
    let motifHeight: CGFloat

    private static let points = [
        // Not "Upload": on the iPhone nothing is uploaded, as the capture card on Games says.
        (icon: "video", text: "Film or import a match from one fixed camera."),
        (icon: "scope", text: "See the rally, the ball and the court."),
        (icon: "checkmark", text: "Take a focused plan into your next session."),
    ]

    /// Keeps the icons in one column as the text scales.
    @ScaledMetric(relativeTo: .subheadline) private var iconWidth = Theme.Size.brandIcon
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                Wordmark(large: true, onDark: true)
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    Text("Your game.\nA new perspective.")
                        .font(Theme.Fonts.display)
                        .tracking(Theme.Fonts.displayTracking)
                        .foregroundStyle(Theme.Colors.headingOnDark)
                        .fixedSize(horizontal: false, vertical: true)
                    if !typeSize.isAccessibilitySize {
                        points
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.xl)
            // The status bar above already gives the wordmark room.
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, typeSize.isAccessibilitySize ? Theme.Spacing.xl : 0)
            if !typeSize.isAccessibilitySize {
                if motifHeight > 0 {
                    CourtMotif()
                        .frame(maxWidth: .infinity)
                        .frame(height: motifHeight)
                } else {
                    // Without the court, the panel still ends a little below the last line.
                    Spacer().frame(height: Theme.Spacing.xl)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.videoBackground)
    }

    private var points: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ForEach(Self.points, id: \.text) { point in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
                    // Regular weight, like the web's line icons (1.8 stroke in 20px).
                    Image(systemName: point.icon)
                        .fontWeight(.regular)
                        .foregroundStyle(Theme.Colors.accent)
                        .frame(width: iconWidth)
                        .accessibilityHidden(true)
                    Text(point.text)
                        .foregroundStyle(Theme.Colors.inkOnDark)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(Theme.Fonts.callout)
    }
}

/// Eyebrow, title and one line of body at the top of the form.
struct FormHeader: View {
    let eyebrow: String
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(eyebrow).monoLabel()
            Text(title)
                .font(Theme.Fonts.formTitle)
                .tracking(Theme.Fonts.displayTracking)
                .foregroundStyle(Theme.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

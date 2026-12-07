import SwiftUI

enum OnboardingAction { case skip, importVideo, sample }

enum OnboardingStep: Int, CaseIterable {
    case review = 1
    case filming
    case privacy

    var title: String {
        switch self {
        case .review: "Replay your rallies."
        case .filming: "Film the whole court."
        case .privacy: "Private on iPhone."
        }
    }

    var detail: String {
        switch self {
        case .review:
            "Watch each rally again in 3D, see where the ball landed and where you stood, and get a practice plan for your "
                + "next session."
        case .filming:
            "Mount your phone behind the baseline at chest height or higher. Film in landscape and keep all four outer corners in view."
        case .privacy:
            "Vantage analyzes your video on this iPhone. It stays on your device unless you choose to share it. No account needed."
        }
    }
}

/// The same tour opens on a new installation and from Help & privacy.
struct OnboardingView: View {
    let importAvailable: Bool
    let onFinish: (OnboardingAction) -> Void
    @State private var step = OnboardingStep.review
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        GeometryReader { proxy in
            // Landscape on iPhone: too short for the diagram above the words, so they sit side by
            // side, and the buttons share a row.
            let wide = verticalSizeClass == .compact
            ScrollView {
                VStack(alignment: .leading, spacing: wide ? Theme.Spacing.l : Theme.Spacing.xl) {
                    header
                    if wide {
                        HStack(alignment: .center, spacing: Theme.Spacing.xl) {
                            OnboardingDiagram(step: step)
                                .frame(height: 150)
                                .frame(maxWidth: .infinity)
                            stepText
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        OnboardingDiagram(step: step)
                            .frame(height: min(290, max(150, proxy.size.height * 0.36)))
                        stepText
                    }
                }
                .frame(maxWidth: wide ? 760 : 500, alignment: .topLeading)
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.vertical, wide ? Theme.Spacing.m : Theme.Spacing.xl)
                .frame(maxWidth: .infinity)
            }
            .id(step)
            .scrollBounceBehavior(.basedOnSize)
            // The step's buttons stay at the bottom of the screen, where they sat before, and in
            // reach when the step itself scrolls (at the largest text sizes Continue started below
            // the fold, as it did in landscape).
            .safeAreaInset(edge: .bottom, spacing: 0) {
                actions(wide: wide)
                    .frame(maxWidth: wide ? 760 : 500)
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.top, Theme.Spacing.m)
                    .padding(.bottom, wide ? Theme.Spacing.m : Theme.Spacing.xl)
                    .frame(maxWidth: .infinity)
                    .background(Theme.Colors.background)
            }
        }
        .foregroundStyle(Theme.Colors.ink)
        .background(Theme.Colors.background)
        .accessibilityAction(.escape) { onFinish(.skip) }
        .onChange(of: step) { titleFocused = true }
    }

    /// The step's progress, title and sentence.
    private var stepText: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            progress
            Text(step.title)
                .font(Theme.Fonts.pageTitle)
                .tracking(Theme.Fonts.pageTitleTracking)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("onboarding.step.\(step.rawValue)")
                .accessibilityFocused($titleFocused)
            Text(step.detail)
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.inkSecondary)
        }
        .lineLimit(nil)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.m) {
            ViewThatFits(in: .horizontal) {
                Wordmark(large: true).fixedSize()
                VantageMark().frame(width: Theme.Size.markLarge)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            Spacer(minLength: 0)
            HStack(spacing: Theme.Spacing.m) {
                if step != .review {
                    Button("Back") { move(to: step == .privacy ? .filming : .review) }
                        .accessibilityIdentifier("onboarding.back")
                }
                Button("Skip") { onFinish(.skip) }
                    .accessibilityIdentifier("onboarding.skip")
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .font(Theme.Fonts.button)
        .buttonStyle(OnboardingNavigationStyle())
    }

    private var progress: some View {
        HStack(spacing: Theme.Spacing.m) {
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? Theme.Colors.accent : Theme.Colors.hairline)
                        .frame(width: 20, height: 3)
                }
            }
            Text("Step \(step.rawValue) of \(OnboardingStep.allCases.count)").monoLabel()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step.rawValue) of \(OnboardingStep.allCases.count)")
    }

    @ViewBuilder private func actions(wide: Bool) -> some View {
        if step == .privacy {
            if wide {
                VStack(spacing: Theme.Spacing.xs) {
                    HStack(spacing: Theme.Spacing.m) {
                        importButton
                        sampleButton
                    }
                    importNote
                }
            } else {
                VStack(spacing: Theme.Spacing.xs) {
                    importButton
                    importNote
                    sampleButton
                        .padding(.top, Theme.Spacing.xs)
                }
            }
        } else {
            Button("Continue") { move(to: step == .review ? .filming : .privacy) }
                .buttonStyle(.primary)
                .accessibilityIdentifier("onboarding.next")
        }
    }

    private var importButton: some View {
        Button("Import a video") { onFinish(.importVideo) }
            .buttonStyle(.primary)
            .disabled(!importAvailable)
            .accessibilityIdentifier("onboarding.import")
    }

    @ViewBuilder private var importNote: some View {
        if !importAvailable {
            Text("You can import another video when this analysis finishes.")
                .font(Theme.Fonts.footnote)
                .foregroundStyle(Theme.Colors.inkSecondary)
        }
    }

    /// A real button, as on the empty Games screen: someone with no clip at hand should see there's
    /// a game to look around in, not a small link under the main action.
    private var sampleButton: some View {
        Button { onFinish(.sample) } label: {
            Label("Try the sample game", systemImage: "play.circle")
        }
        .buttonStyle(.secondary)
        .accessibilityIdentifier("onboarding.sample")
    }

    private func move(to destination: OnboardingStep) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
            step = destination
        }
    }
}

private struct OnboardingNavigationStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.isPressed ? Theme.Colors.ink : Theme.Colors.inkSecondary)
            .frame(minWidth: Theme.Size.minTouch, minHeight: Theme.Size.minTouch)
            .contentShape(.rect)
    }
}

#Preview("Light") {
    OnboardingView(importAvailable: true) { _ in }.preferredColorScheme(.light)
}

#Preview("Dark") {
    OnboardingView(importAvailable: true) { _ in }.preferredColorScheme(.dark)
}

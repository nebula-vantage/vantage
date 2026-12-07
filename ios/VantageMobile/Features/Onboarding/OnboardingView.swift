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

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    header
                    OnboardingDiagram(step: step)
                        .frame(height: min(290, max(150, proxy.size.height * 0.36)))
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
                    Spacer(minLength: 0)
                    actions
                }
                .frame(maxWidth: 500, minHeight: max(0, proxy.size.height - Theme.Spacing.xl * 2), alignment: .topLeading)
                .padding(Theme.Spacing.xl)
                .frame(maxWidth: .infinity)
            }
            .id(step)
            .scrollBounceBehavior(.basedOnSize)
        }
        .foregroundStyle(Theme.Colors.ink)
        .background(Theme.Colors.background)
        .accessibilityAction(.escape) { onFinish(.skip) }
        .onChange(of: step) { titleFocused = true }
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

    @ViewBuilder private var actions: some View {
        if step == .privacy {
            VStack(spacing: Theme.Spacing.xs) {
                Button("Import a video") { onFinish(.importVideo) }
                    .buttonStyle(.primary)
                    .disabled(!importAvailable)
                    .accessibilityIdentifier("onboarding.import")
                if !importAvailable {
                    Text("You can import another video when this analysis finishes.")
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
                // A real button, as on the empty Games screen: someone with no clip at hand should see
                // there's a game to look around in, not a small link under the main action.
                Button { onFinish(.sample) } label: {
                    Label("Try the sample game", systemImage: "play.circle")
                }
                .buttonStyle(.secondary)
                .padding(.top, Theme.Spacing.xs)
                .accessibilityIdentifier("onboarding.sample")
            }
        } else {
            Button("Continue") { move(to: step == .review ? .filming : .privacy) }
                .buttonStyle(.primary)
                .accessibilityIdentifier("onboarding.next")
        }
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

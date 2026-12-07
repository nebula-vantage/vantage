import SwiftUI

/// Account for someone without one, which is most people: no account is needed. It looks like the
/// signed-in Account (the same cards and type), says where the games are, offers the optional local
/// account and, in builds that report usage, the Share anonymous usage switch with what it sends.
struct GuestAccountView: View {
    let create: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var shareUsage = UsageReporter.shared.isEnabled

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    header
                    storageSection
                    accountSection
                }
                .padding(Theme.Spacing.l)
            }
            .background(Theme.Colors.background)
            .navigationTitle("Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var header: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.m))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Theme.Spacing.l))
        return layout {
            InitialsAvatar(initials: nil, large: true)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Guest")
                    .font(Theme.Fonts.heading)
                    .tracking(Theme.Fonts.headingTracking)
                    .foregroundStyle(Theme.Colors.ink)
                Text("You can record, analyze and share games without an account.")
                    .font(Theme.Fonts.callout)
                    .foregroundStyle(Theme.Colors.inkSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            sectionTitle("Where your games live")
            StatusNote("Your games are saved on this iPhone. Videos are analyzed on the device.")
            if UsageReporter.shared.isConfigured {
                Toggle(isOn: $shareUsage) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text("Share anonymous usage")
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.ink)
                        Text("""
                            Tells the Vantage team when the app is opened and what was done in it, such as analyzing \
                            a game. Never your name, email, videos or games.
                            """)
                            .font(Theme.Fonts.footnote)
                            .foregroundStyle(Theme.Colors.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, Theme.Spacing.s)
                // The app's ink tint is near white in dark, where an on switch would vanish.
                .tint(Theme.Colors.accent)
                .onChange(of: shareUsage) { _, enabled in UsageReporter.shared.isEnabled = enabled }
            }
        }
        .card()
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            sectionTitle("Local account")
            Text("Optional. Keeps your name with your games behind a password on this iPhone. It doesn't sync anywhere.")
                .font(Theme.Fonts.callout)
                .foregroundStyle(Theme.Colors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Create optional local account", action: create)
                .buttonStyle(.secondary)
                .padding(.top, Theme.Spacing.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(Theme.Fonts.title)
            .foregroundStyle(Theme.Colors.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview("Light") {
    GuestAccountView {}
}

#Preview("Dark") {
    GuestAccountView {}.preferredColorScheme(.dark)
}

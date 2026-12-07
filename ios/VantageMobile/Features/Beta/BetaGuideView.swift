import SwiftUI

/// Help & privacy, from the ? in the Games header: the privacy promise first, the introduction
/// to watch again, then how to get a game in, review it, share it and pick up an analysis that
/// stopped, each a short line led by the icon of the control it names, and the policy and support
/// links.
struct BetaGuideView: View {
    let replayIntroduction: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "Vantage \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    privacyPromise
                    Button("Replay introduction", systemImage: "play.rectangle", action: replayIntroduction)
                }
                Section("Add a game") {
                    tip("Tap Record a match and mount the phone behind the baseline with all four outer court corners in view. "
                        + "Keep Vantage open while it records.", systemImage: "video")
                    tip("Tap Import a video to choose a clip from Photos or Files. Vantage keeps its own copy and never changes "
                        + "the original.", systemImage: "square.and.arrow.down")
                }
                Section("Review a game") {
                    tip("Mark the court’s four outer corners to measure rallies, landing spots and where players stood.",
                        systemImage: "skew")
                    tip("Tap a rally or a landing spot to watch that moment in the video.", systemImage: "play.circle")
                    tip("Open 3D replay on a game to watch every rally from any angle. It appears once the court is marked.",
                        systemImage: "cube")
                    tip("Tap Coaching on a game for a practice plan and answers to your questions, worked out on this iPhone.",
                        systemImage: "figure.pickleball")
                    tip("Rallies and net crossings are estimates, not official scores or paddle contacts.",
                        systemImage: "info.circle")
                }
                Section("Share") {
                    tip("Tap Share on a game for a video with its overlays drawn in, or a stats image.",
                        systemImage: "square.and.arrow.up")
                }
                Section("If analysis stops") {
                    tip("Keep Vantage open while it analyzes. If it stops, tap Resume analysis on Games.",
                        systemImage: "arrow.clockwise")
                    tip("Restart analysis redoes the analysis and keeps the video. Keep your own copy of important footage.",
                        systemImage: "gobackward")
                }
                Section("Privacy and support") {
                    tip("Delete a game from its menu (touch and hold it on Games) to remove Vantage’s copy. Deleting a local "
                        + "account keeps your games.", systemImage: "trash")
                    if UsageReporter.shared.isConfigured {
                        tip("Turn Share anonymous usage on or off in Account.", systemImage: "chart.bar")
                    }
                    Link(destination: URL(string: "https://vantage-landing.fly.dev/privacy.html")!) {
                        Label("Privacy policy", systemImage: "hand.raised")
                    }
                    Link(destination: URL(string: "https://vantage-landing.fly.dev/support.html")!) {
                        Label("Vantage support", systemImage: "envelope")
                    }
                }
                Section {
                    Text(version)
                        .font(Theme.Fonts.footnote)
                        .foregroundStyle(Theme.Colors.inkSecondary)
                }
            }
            .font(Theme.Fonts.callout)
            .navigationTitle("Help & privacy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    /// The promise the app keeps, in the brand's words, at the top.
    private var privacyPromise: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Image(systemName: "lock.fill")
                .font(Theme.Fonts.headline)
                .foregroundStyle(Theme.Colors.headingOnDark)
                .frame(width: Theme.Size.tileIcon, height: Theme.Size.tileIcon)
                .background(Theme.Colors.videoBackground, in: .rect(cornerRadius: Theme.Radius.tileIcon, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Your videos stay on this iPhone")
                    .font(Theme.Fonts.headline)
                    .foregroundStyle(Theme.Colors.ink)
                Text("Vantage analyzes them on the device. Video, audio and analysis stay here unless you share a file, "
                     + "and you don’t need an account.")
                    .font(Theme.Fonts.footnote)
                    .foregroundStyle(Theme.Colors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityElement(children: .combine)
    }

    private func tip(_ text: String, systemImage: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.Colors.accent)
                .accessibilityHidden(true)
        }
    }
}

#Preview("Light") {
    BetaGuideView {}
}

#Preview("Dark") {
    BetaGuideView {}.preferredColorScheme(.dark)
}

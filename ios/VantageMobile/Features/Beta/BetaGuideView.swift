import SwiftUI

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
                    Button("Replay introduction", systemImage: "play.rectangle", action: replayIntroduction)
                }
                Section("Record or import") {
                    Text("Use Record a match and keep all four outer court corners in view. Keep Vantage open while recording.")
                    Text("Use the upload tile to import from Photos or Files. Vantage keeps a copy without changing the original.")
                }
                Section("Review and share") {
                    Text("Open a game to replay tracking overlays and mark the court for estimated stats.")
                    Text("Choose Share game from More to make an annotated video or a stats image.")
                    Text("Rallies and net crossings are estimates, not official scores or paddle contacts.")
                }
                Section("Saved work") {
                    Text("Keep Vantage open for processing. If analysis stops, use Resume analysis from Games.")
                    Text("Restart analysis removes the derived analysis, not the video. Keep a separate copy of important footage.")
                }
                Section("Privacy and support") {
                    Text("Video, audio, analysis, and local profile details stay on your device unless you choose to share a file.")
                    Text("Deleting a local account keeps the library. Delete a game from Games to remove Vantage’s copy.")
                    if UsageReporter.shared.isConfigured {
                        Text("Use Share anonymous usage in Account to control whether usage events are sent.")
                    }
                    Link("Privacy policy", destination: URL(string: "https://vantage-landing.fly.dev/privacy.html")!)
                    Link("Vantage support", destination: URL(string: "https://vantage-landing.fly.dev/support.html")!)
                }
                Section("Build") { Text(version) }
            }
            .navigationTitle("Help & privacy")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

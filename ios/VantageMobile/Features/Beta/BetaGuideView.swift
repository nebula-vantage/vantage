import SwiftUI

struct BetaGuideView: View {
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        Section("Record with live feedback") {
          Text(
            "Use Record & get live feedback. Allow camera access; microphone access is optional. Keep the whole court in view and the phone fixed in landscape."
          )
          Text(
            "Live feedback shows sampled detections and whether a ball track is observed. It is not a scorekeeper, hit counter or coaching assessment. Heat can pause live inference while video recording continues."
          )
          Text(
            "Finish & analyze saves the complete clip before analysing it. Leaving Vantage stops the camera and attempts to save; iOS does not allow ordinary background camera recording."
          )
        }
        Section("Import and review") {
          Text(
            "Choose Analyze a video, then Photo Library or Files. Start with a 30–60 second clip. The original stays where it was; Vantage keeps its own copy."
          )
          Text(
            "Open the completed game for clip feedback and replay with tracking overlays. Review tracking offers scrubbing, slow motion and overlay controls. Mark the court to request estimated match stats."
          )
        }
        Section("Saved work") {
          Text(
            "Analysis can pause when iOS limits background time. Resume continues saved work; Restart keeps the video. Force-quitting stops processing until you reopen the app."
          )
          Text(
            "Keep Vantage open while an import is copying. Avoid starting a long recording with little free storage. Keep a separate copy of important footage."
          )
        }
        Section("Privacy and limits") {
          Text(
            "Videos, recordings, account details and analysis stay on this iPhone. Vantage does not upload or sync them. If you choose to share a file, the destination you select handles it. Microphone audio is saved with recordings for playback; audio-assisted hit detection is separate research, not an enabled feature."
          )
          Text(
            "Only record people who agree to be filmed. Delete a game from its library context menu to remove that saved video and analysis. Account → Delete local account removes the local profile and sign-in while keeping games. The app’s Documents are also accessible in Files."
          )
          Text(
            "Missed balls, false detections and estimated rally/shot counts remain possible. Per-player identity, accurate line calls and personalised coaching are not available."
          )
          Link("Privacy policy", destination: URL(string: "https://vantage-landing.fly.dev/privacy.html")!)
          Link("Vantage support", destination: URL(string: "https://vantage-landing.fly.dev/support.html")!)
          Text(
            "When reporting a bug, include the app version, iPhone/iOS version and steps to reproduce. Share clips only with permission from everyone recorded."
          )
        }
        Section("Build") {
          Text(
            "Vantage \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))"
          )
        }
      }
      .navigationTitle("Help & privacy")
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
  }
}

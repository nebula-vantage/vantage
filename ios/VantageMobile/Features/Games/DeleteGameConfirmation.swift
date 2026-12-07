import SwiftUI

/// Asks before deleting a game, from its menu on Games (touch and hold) and from the game's More
/// menu. Deleting removes Vantage's copy of the video and its analysis; an original in Photos or
/// Files isn't touched. A match recorded with Vantage's camera was never in Photos, so the video
/// here is its only copy: the dialog says so and offers to save it to Photos first, deleting the
/// game only once the video is saved.
struct DeleteGameConfirmation: ViewModifier {
    @Binding var run: AnalysisRun?
    let store: RunStore
    /// Called as the game is deleted (the game screen goes back to Games).
    var deleted: () -> Void = {}

    @State private var saveError: String?

    func body(content: Content) -> some View {
        content
            .confirmationDialog("Delete this game?", isPresented: isPresented, titleVisibility: .visible,
                                presenting: run) { run in
                if run.recordedInVantage {
                    Button("Save Video, Then Delete") { saveThenDelete(run) }
                    Button("Delete Without Saving", role: .destructive) { delete(run) }
                } else {
                    Button("Delete", role: .destructive) { delete(run) }
                }
            } message: { run in
                Text(Self.message(for: run))
            }
            .alert("The video wasn't saved", isPresented: savingFailed, presenting: saveError) { _ in
                Button("OK", role: .cancel) {}
            } message: { error in
                Text("\(error) The game was kept.")
            }
    }

    static func message(for run: AnalysisRun) -> String {
        run.recordedInVantage
            ? "You recorded this match with Vantage, so its video is only here, not in Photos. "
                + "Deleting removes the video and its analysis for good."
            : "Vantage's copy of the video and its analysis are removed. Your original in Photos or Files isn't touched."
    }

    private var isPresented: Binding<Bool> {
        Binding { run != nil } set: { if !$0 { run = nil } }
    }

    private var savingFailed: Binding<Bool> {
        Binding { saveError != nil } set: { if !$0 { saveError = nil } }
    }

    private func delete(_ run: AnalysisRun) {
        deleted()
        Task { await store.delete(run) }
    }

    private func saveThenDelete(_ run: AnalysisRun) {
        let video = store.videoURL(for: run)
        Task {
            do {
                try await PhotoLibrary.add(video, as: .video)
                delete(run)
            } catch {
                saveError = error.localizedDescription
            }
        }
    }
}

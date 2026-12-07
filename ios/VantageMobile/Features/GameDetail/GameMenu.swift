import SwiftUI
import VantageKit

/// The game screen's toolbar: Share game (an annotated video or a stats image), one tap away
/// beside the More menu (•••), which holds Mark the court (Adjust the court once marked), which
/// measures the game on this iPhone; Share original video, the share sheet with the game's own
/// video (to send a partner the clip, or save it to Files); and Rename and Delete, as in a game's
/// menu on Games (touch and hold) and in the web's game header, asking with the same alert and
/// confirmation. Deleting goes back to Games. The sample game, which has no run, has neither.
struct GameMenu: ViewModifier {
    let run: AnalysisRun?
    let store: RunStore
    /// Opens court marking for this game.
    var markCourt: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var deleting = false
    @State private var newName = ""
    @State private var sharing = false

    /// The share sheet's header: the game's name and its cover, as on Games.
    private func preview(for run: AnalysisRun) -> SharePreview<Image, Never> {
        let title = store.latest(run).title
        guard let cover = UIImage(contentsOfFile: store.thumbnailURL(for: run).path(percentEncoded: false)) else {
            return SharePreview(title, image: Image(systemName: "video"))
        }
        return SharePreview(title, image: Image(uiImage: cover))
    }

    func body(content: Content) -> some View {
        content
            .toolbar {
                if let run {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Share game", systemImage: "square.and.arrow.up") { sharing = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if let markCourt {
                                Button(store.court(for: run) == nil ? "Mark the court" : "Adjust the court",
                                       systemImage: "skew") { markCourt() }
                            }
                            ShareLink(item: store.videoURL(for: run), preview: preview(for: run)) {
                                Label("Share original video", systemImage: "film")
                            }
                            Button("Rename", systemImage: "pencil") {
                                newName = store.latest(run).title
                                renaming = true
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
                        } label: {
                            Label("More", systemImage: "ellipsis")
                        }
                        // On the button, so from iOS 26 its popover opens from what was tapped.
                        .confirmationDialog("Delete this game?", isPresented: $deleting, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) {
                                dismiss()
                                Task { await store.delete(run) }
                            }
                        } message: {
                            Text("The video and its analysis are removed from this iPhone.")
                        }
                    }
                }
            }
            .sheet(isPresented: $sharing) {
                if let run {
                    GameShareView(run: run, stats: store.stats(for: run), video: store.videoURL(for: run),
                                  detections: store.detectionsURL(for: run))
                }
            }
            .alert("Rename game", isPresented: $renaming) {
                TextField("Game name", text: $newName)
                Button("Save") {
                    guard let run else { return }
                    do { try store.rename(run, to: newName) } catch { store.notice = "The game couldn't be renamed. Try again." }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Leave it empty to go back to the automatic name.")
            }
    }
}

import SwiftUI
import VantageKit

/// The game screen's More menu (•••): Rename and Delete, as in a game's menu on Games (touch and
/// hold) and in the web's game header, asking with the same alert and confirmation, and Mark the
/// court (Adjust the court once marked), which measures the game on this iPhone. Deleting goes
/// back to Games. The sample game, which has no run, has no menu.
struct GameMenu: ViewModifier {
    let run: AnalysisRun?
    let store: RunStore
    /// Opens court marking for this game.
    var markCourt: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var deleting = false
    @State private var newName = ""

    func body(content: Content) -> some View {
        content
            .toolbar {
                if let run {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if let markCourt {
                                Button(store.court(for: run) == nil ? "Mark the court" : "Adjust the court",
                                       systemImage: "skew") { markCourt() }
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

import Foundation
import Photos

/// Adds a file to the photo library (a stats image, a game's video), asking for add-only access
/// the first time. Vantage never reads the library this way.
enum PhotoLibrary {
    /// Adding to Photos is turned off for Vantage in Settings.
    struct NotAllowed: LocalizedError {
        var errorDescription: String? {
            "Vantage isn't allowed to add to Photos. Turn it on in Settings → Apps → Vantage → Photos."
        }
    }

    static func add(_ file: URL, as type: PHAssetResourceType) async throws {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else { throw NotAllowed() }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: type, fileURL: file, options: nil)
        }
    }
}

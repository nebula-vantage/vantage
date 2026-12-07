import Foundation

/// A match filmed with Vantage's own camera (Record a match). Its video is kept only in the app,
/// never saved to Photos: in Recordings (Files → On My iPhone → Vantage) until it's analyzed, then
/// as the game's own video. Its file name says it came from the camera, so deleting the game can
/// warn that it would delete the only copy.
enum VantageRecording {
    /// "Match-2026-12-07T091530-1A2B3C.mov": when recording started (UTC), and a short code so two
    /// takes started in the same second don't collide.
    static func fileName(startedAt date: Date, code: String = String(UUID().uuidString.prefix(6))) -> String {
        let stamp = date.formatted(.iso8601.year().month().day().dateSeparator(.dash)
            .time(includingFractionalSeconds: false).timeSeparator(.omitted))
        return "Match-\(stamp)-\(code).mov"
    }

    /// Whether a game's source file name is one Vantage's camera gave it.
    static func isRecording(fileName: String) -> Bool {
        fileName.wholeMatch(of: /Match-\d{4}-\d{2}-\d{2}T\d{6}-[0-9A-F]{6}\.mov/) != nil
    }

    /// Where the camera saves takes (Files → On My iPhone → Vantage → Recordings).
    static var folder: URL { URL.documentsDirectory.appending(path: "Recordings", directoryHint: .isDirectory) }

    /// Removes the camera's original of a take whose game is now saved, if it's still there. Only
    /// a name the camera gave, so nothing else in the folder is touched.
    static func removeOriginal(named fileName: String, in folder: URL = folder) {
        guard isRecording(fileName: fileName) else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: fileName))
    }
}

extension AnalysisRun {
    /// Whether this game was filmed with Vantage's camera, so its video is only in Vantage.
    var recordedInVantage: Bool { VantageRecording.isRecording(fileName: sourceName) }
}

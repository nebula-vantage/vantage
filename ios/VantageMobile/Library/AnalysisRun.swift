import Foundation
import VantageKit

/// One completed on-device analysis. Stored as `run.json` inside the run's folder,
/// next to the copied source video, its detections, and a thumbnail.
struct AnalysisRun: Codable, Identifiable, Hashable, Sendable {
    static let metadataFileName = "run.json"
    static let detectionsFileName = "detections.jsonl"
    static let thumbnailFileName = "thumbnail.jpg"

    let id: UUID
    let createdAt: Date
    /// Original file name as picked in Files.
    let sourceName: String
    /// File name of the copied video inside the run folder.
    let videoFileName: String
    let frames: Int
    /// Frames with any raw ball candidate.
    let ballFrames: Int
    /// Frames with a tracked (measured) ball. Nil for runs made before tracking existed.
    var trackedBallFrames: Int? = nil
    let averageMilliseconds: Double
    let width: Double
    let height: Double
    let durationSeconds: Double
    /// When the video was recorded, from its metadata. Nil when it doesn't say, and for runs made
    /// before this was kept.
    var recordedAt: Date? = nil
    /// A name the player chose (Rename on Games), shown instead of the automatic one.
    var name: String? = nil

    /// The game's name: "Saturday evening game" for a camera file name like IMG_4021.MOV (from
    /// when it was recorded, else analyzed), otherwise the file name as written
    /// (docs/app-experience.md, "Game names").
    var title: String {
        name ?? GameName.make(fileName: sourceName, analyzedAt: createdAt, recordedAt: recordedAt)
    }

    var ballFrameFraction: Double { frames > 0 ? Double(ballFrames) / Double(frames) : 0 }
    var trackedBallFraction: Double? {
        trackedBallFrames.map { frames > 0 ? Double($0) / Double(frames) : 0 }
    }

    /// The "% of frames ball tracked" trust signal: the engine's figure once stats exist,
    /// the analyzer's until then.
    func ballTrackedFraction(with stats: GameStats?) -> Double? {
        stats?.quality.ballDetectionCoverage ?? trackedBallFraction
    }
}

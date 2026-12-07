import AVFoundation
import Foundation
import ImageIO
import Observation
import os
import UIKit
import VantageKit

/// Persists analysis runs under `Documents/Runs/<id>/`. A folder only counts as a run
/// once `run.json` is written. A job marker keeps an unfinished video available for recovery.
@MainActor @Observable
final class RunStore {
    private(set) var runs: [AnalysisRun] = []
    private(set) var unfinished: [AnalysisJob] = []
    var notice: String?
    /// The last `reload()` found games it couldn't read, as before the first unlock after a
    /// restart, when iOS can launch the app; reloading once they're readable lists them.
    private(set) var hadUnreadableRuns = false
    private var statsByRun: [UUID: GameStats] = [:]
    /// The court corners marked for each game (`calibration.json`), from which its stats are measured.
    private var courtByRun: [UUID: CourtCalibration] = [:]
    /// Where players stood in each measured game (`positions.json`).
    private var positionsByRun: [UUID: CourtPositions] = [:]
    /// Games being measured from their court and detections right now.
    private(set) var measuring: Set<UUID> = []
    /// Games whose corners changed while they were being measured: measured again after.
    private var measureAgain: Set<UUID> = []
    /// The measurements writing into game folders right now, so deleting a game can stop them first.
    @ObservationIgnored private var statsWriters: [UUID: Task<(GameStats, CourtPositions), Error>] = [:]
    static let libraryDirectory = URL.documentsDirectory.appending(path: "Runs", directoryHint: .isDirectory)
    let root: URL

    private static let log = Logger(subsystem: "Vantage", category: "RunStore")

    init() {
        root = Self.libraryDirectory
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    /// Lists the runs on disk and removes interrupted ones, so not during an import, whose folder has
    /// no `run.json` until it finishes.
    func reload() {
        notice = nil
        hadUnreadableRuns = false
        let folders: [URL]
        do {
            folders = try FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles])
        } catch {
            notice = "Your games could not be read. Try opening Vantage again."
            hadUnreadableRuns = true
            Self.log.error("Could not list runs: \(String(describing: error), privacy: .public)")
            return
        }
        var loaded: [AnalysisRun] = []
        var recoverable: [AnalysisJob] = []
        var removedInterrupted = false
        for folder in folders {
            guard let folderID = UUID(uuidString: folder.lastPathComponent),
                  let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true else { continue }
            let metadata = folder.appending(path: AnalysisRun.metadataFileName)
            var hasCompletionMarker = false
            do {
                // Attributes inspect the marker itself, including a dangling symlink.
                // Failure to read an existing marker must not classify a run as incomplete.
                _ = try FileManager.default.attributesOfItem(atPath: metadata.path(percentEncoded: false))
                hasCompletionMarker = true
                let data = try Data(contentsOf: metadata)
                let run = try Self.decoder.decode(AnalysisRun.self, from: data)
                guard run.id == folderID else {
                    notice = "Some saved games could not be read. Their files have been kept."
                    Self.log.error("Run identity does not match folder \(folderID.uuidString, privacy: .public)")
                    continue
                }
                loaded.append(run)
            } catch CocoaError.fileReadNoSuchFile where !hasCompletionMarker {
                // Keep a job even if its marker is unreadable; the original may only live here.
                let jobURL = folder.appending(path: AnalysisJob.fileName)
                if FileManager.default.fileExists(atPath: jobURL.path) {
                    if let job = try? AnalysisJob.load(in: folder) {
                        recoverable.append(job)
                    } else {
                        notice = "An unfinished analysis could not be read. Its video was kept."
                        hadUnreadableRuns = true
                    }
                    continue
                }
                do {
                    try FileManager.default.removeItem(at: folder)
                    removedInterrupted = true
                } catch {
                    Self.log.error("Could not remove incomplete run: \(String(describing: error), privacy: .public)")
                }
            } catch {
                notice = "Some saved games could not be read. Their files have been kept."
                // A corrupt file stays corrupt; one that can't be opened may be readable later.
                if !(error is DecodingError) { hadUnreadableRuns = true }
                Self.log.error("Unreadable run \(folderID.uuidString, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }
        // Otherwise the video imported before Vantage closed would just be gone, without a word.
        if removedInterrupted && notice == nil {
            notice = "An analysis was interrupted when Vantage closed. Analyze the video again."
        }
        runs = loaded.sorted { $0.createdAt > $1.createdAt }
        unfinished = recoverable.sorted { $0.createdAt > $1.createdAt }
        statsByRun = [:]
        courtByRun = [:]
        positionsByRun = [:]
        for run in loaded {
            statsByRun[run.id] = loadStats(for: run.id)
            courtByRun[run.id] = Self.loadCourt(in: folder(for: run.id))
            positionsByRun[run.id] = Self.loadPositions(in: folder(for: run.id))
        }
    }

    nonisolated func folder(for id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }
    func videoURL(for run: AnalysisRun) -> URL { folder(for: run.id).appending(path: run.videoFileName) }
    func detectionsURL(for run: AnalysisRun) -> URL {
        folder(for: run.id).appending(path: AnalysisRun.detectionsFileName)
    }
    func thumbnailURL(for run: AnalysisRun) -> URL {
        folder(for: run.id).appending(path: AnalysisRun.thumbnailFileName)
    }
    /// The video's overlay, saved when the analysis finished (`PlaybackTrack`); games analyzed
    /// before that get it the first time they're opened.
    func playbackURL(for run: AnalysisRun) -> URL {
        folder(for: run.id).appending(path: PlaybackTrack.fileName)
    }

    /// Stats the engine wrote after analysis; nil until it has (or if the file is unreadable).
    func stats(for run: AnalysisRun) -> GameStats? { statsByRun[run.id] }

    /// The court corners marked for a game; nil until they are.
    func court(for run: AnalysisRun) -> CourtCalibration? { courtByRun[run.id] }

    /// Where players stood, measured with the stats; nil until the court is marked.
    func positions(for run: AnalysisRun) -> CourtPositions? { positionsByRun[run.id] }

    /// Saves the court corners marked for a game and measures it from its detections: rallies,
    /// shots, ball speed and landing spots. A game still analyzing is measured when it finishes
    /// (`RunImporter`), from the same saved corners.
    func saveCourt(_ court: CourtCalibration, for id: UUID) async {
        do {
            let data = try Self.encoder.encode(court)
            try data.write(to: folder(for: id).appending(path: CourtCalibration.fileName), options: .atomic)
        } catch {
            notice = "The court couldn't be saved. Try again."
            Self.log.error("Could not save court: \(String(describing: error), privacy: .public)")
            return
        }
        courtByRun[id] = court
        UsageReporter.shared.track("court_marked")
        if runs.contains(where: { $0.id == id }) { await measure(id) }
    }

    /// Measures a finished game from its saved detections and court, writing `stats.json` and
    /// `positions.json`.
    func measure(_ id: UUID) async {
        guard let court = courtByRun[id] ?? Self.loadCourt(in: folder(for: id)) else { return }
        guard let run = runs.first(where: { $0.id == id }) else { return }
        guard !measuring.contains(id) else {
            measureAgain.insert(id)
            return
        }
        courtByRun[id] = court
        measuring.insert(id)
        defer {
            measuring.remove(id)
            if measureAgain.remove(id) != nil { Task { await measure(id) } }
        }
        let folder = folder(for: id)
        let video = videoURL(for: run)
        let writer = Task.detached(priority: .userInitiated) {
            try await Self.writeStats(in: folder, court: court, video: video)
        }
        statsWriters[id] = writer
        defer { statsWriters[id] = nil }
        do {
            let (stats, positions) = try await writer.value
            // Deleted while it was being measured.
            guard runs.contains(where: { $0.id == id }) else { return }
            statsByRun[id] = stats
            positionsByRun[id] = positions
        } catch is CancellationError {
            // Stopped because the game is being deleted (`stopWriting(into:)`).
        } catch {
            guard runs.contains(where: { $0.id == id }) else { return }
            notice = "This game couldn't be measured. \(error.localizedDescription)"
            Self.log.error("Could not measure run: \(String(describing: error), privacy: .public)")
        }
    }

    /// Computes a game's stats and where its players stood on this iPhone, from its detections and
    /// court, and saves them. Call off the main actor. Cancellation stops before writing the results.
    @discardableResult
    nonisolated static func writeStats(in folder: URL, court: CourtCalibration,
                                       video: URL) async throws -> (GameStats, CourtPositions) {
        let frames = try DetectionTimeline.load(folder.appending(path: AnalysisRun.detectionsFileName))
        try Task.checkCancellation()
        let stats: GameStats
        if let model = Bundle.main.url(forResource: "trained-rally-model", withExtension: "json"),
           let data = try? Data(contentsOf: model) {
            stats = try await GameStats.compute(frames: frames, calibration: court, video: video, rallyModel: data)
        } else {
            stats = try GameStats.compute(frames: frames, calibration: court)
        }
        let homography = try CourtHomography(calibration: court)
        let positions = CourtPositions.measure(frames: frames) { homography.project($0) }
        try Task.checkCancellation()
        try CourtPositions.encoder.encode(positions)
            .write(to: folder.appending(path: CourtPositions.fileName), options: .atomic)
        try GameStats.encoder.encode(stats).write(to: folder.appending(path: GameStats.fileName), options: .atomic)
        return (stats, positions)
    }

    nonisolated static func loadPositions(in folder: URL) -> CourtPositions? {
        guard let data = try? Data(contentsOf: folder.appending(path: CourtPositions.fileName)) else { return nil }
        return try? CourtPositions.decoder.decode(CourtPositions.self, from: data)
    }

    nonisolated static func loadCourt(in folder: URL) -> CourtCalibration? {
        guard let data = try? Data(contentsOf: folder.appending(path: CourtCalibration.fileName)) else { return nil }
        return try? JSONDecoder().decode(CourtCalibration.self, from: data)
    }

    /// The run as the library has it now (renamed, say), or as given once it's gone.
    func latest(_ run: AnalysisRun) -> AnalysisRun { runs.first { $0.id == run.id } ?? run }

    func add(_ run: AnalysisRun) throws {
        let data = try Self.encoder.encode(run)
        try data.write(to: folder(for: run.id).appending(path: AnalysisRun.metadataFileName), options: .atomic)
        runs.insert(run, at: 0)
        unfinished.removeAll { $0.id == run.id }
        try? FileManager.default.removeItem(at: folder(for: run.id).appending(path: AnalysisJob.fileName))
        statsByRun[run.id] = loadStats(for: run.id)
        courtByRun[run.id] = Self.loadCourt(in: folder(for: run.id))
        positionsByRun[run.id] = Self.loadPositions(in: folder(for: run.id))
    }

    /// Gives a game a name of the player's own, as the web's Rename does; an empty name goes back to
    /// the automatic one. Names are trimmed, single-spaced and at most `GameName.maxLength` long.
    func rename(_ run: AnalysisRun, to name: String) throws {
        guard let index = runs.firstIndex(where: { $0.id == run.id }) else { return }
        let cleaned = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(GameName.maxLength))
        var renamed = runs[index]
        renamed.name = cleaned.isEmpty ? nil : cleaned
        let data = try Self.encoder.encode(renamed)
        try data.write(to: folder(for: run.id).appending(path: AnalysisRun.metadataFileName), options: .atomic)
        runs[index] = renamed
        UsageReporter.shared.track("game_renamed")
    }

    func delete(_ run: AnalysisRun) async {
        // Nothing more may be written into the folder once it's going. If deleting fails, its cover
        // just isn't remade this launch.
        await stopWriting(into: run.id)
        do {
            try await Self.removeFolder(folder(for: run.id))
        } catch {
            notice = "This game could not be deleted. Please try again."
            Self.log.error("Could not delete run: \(String(describing: error), privacy: .public)")
            return
        }
        runs.removeAll { $0.id == run.id }
        statsByRun[run.id] = nil
        UsageReporter.shared.track("game_deleted")
        courtByRun[run.id] = nil
        positionsByRun[run.id] = nil
        PracticePlanProgress.forget(game: run.id.uuidString)
    }

    /// How many games `deleteAll` would delete: every game folder on this iPhone, listed or not (one
    /// that couldn't be read, the import being analyzed), and the import under way (`pending`) when
    /// its video isn't in its folder yet.
    func gameCount(includingImport pending: UUID?) -> Int {
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        let ids = Set(folders.compactMap { folder -> UUID? in
            guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return nil }
            return UUID(uuidString: folder.lastPathComponent)
        })
        let importing = pending.map { ids.contains($0) ? 0 : 1 } ?? 0
        return max(ids.count, runs.count) + importing
    }

    /// Deletes every game on this iPhone, as Forgot password's "Reset and delete games" asks before a
    /// new account takes over a shared iPhone: each game's folder with its video and analysis, and
    /// anything else in the library folder. Returns whether everything went; a game that couldn't
    /// be deleted stays listed.
    func deleteAll() async -> Bool {
        let folders: [URL]
        do {
            folders = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        } catch {
            Self.log.error("Could not list runs to delete: \(String(describing: error), privacy: .public)")
            return false
        }
        var deletedAll = true
        for folder in folders {
            // Nothing more may be written into a folder once it's going, as in `delete(_:)`.
            if let id = UUID(uuidString: folder.lastPathComponent) { await stopWriting(into: id) }
            do {
                try await Self.removeFolder(folder)
                PracticePlanProgress.forget(game: folder.lastPathComponent)
            } catch {
                deletedAll = false
                Self.log.error("""
                    Could not delete \(folder.lastPathComponent, privacy: .public): \
                    \(String(describing: error), privacy: .public)
                    """)
            }
        }
        reload()
        return deletedAll
    }

    /// Stops what would still write into a game's folder: its cover being remade, and its stats
    /// being measured (cancelled, then waited for, so its files are in before the folder goes).
    private func stopWriting(into id: UUID) async {
        await Self.thumbnails.forget(id)
        if let writer = statsWriters[id] {
            writer.cancel()
            _ = await writer.result
        }
    }

    /// Removes a game's folder; one that's already gone is fine. A writer nothing here knows of
    /// (the game screen saving the playback track it just made) can put a file in between the
    /// listing and the removal, failing it with "directory not empty": one more try a moment
    /// later, once that file is in, takes it too.
    nonisolated static func removeFolder(_ folder: URL) async throws {
        do {
            try FileManager.default.removeItem(at: folder)
        } catch CocoaError.fileNoSuchFile {
        } catch {
            try? await Task.sleep(for: .milliseconds(250))
            do {
                try FileManager.default.removeItem(at: folder)
            } catch CocoaError.fileNoSuchFile {}
        }
    }

    /// Decodes a run's stats.json once, so screens don't read disk on every render. A file that
    /// exists but can't be used is logged rather than silently shown as "not measured".
    private func loadStats(for id: UUID) -> GameStats? {
        let url = folder(for: id).appending(path: GameStats.fileName)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        do {
            let stats = try GameStats.decoder.decode(GameStats.self, from: Data(contentsOf: url))
            guard stats.schemaVersion <= GameStats.currentSchemaVersion else {
                Self.log.error("""
                    stats.json for \(id.uuidString, privacy: .public) has schema \(stats.schemaVersion), \
                    newer than \(GameStats.currentSchemaVersion)
                    """)
                return nil
            }
            return stats
        } catch {
            Self.log.error("""
                Unreadable stats.json for \(id.uuidString, privacy: .public): \
                \(String(describing: error), privacy: .public)
                """)
            return nil
        }
    }

    /// Called when a committed input could not finish. Keep its staged copy and derived work.
    func exposeUnfinished(_ job: AnalysisJob) {
        unfinished.removeAll { $0.id == job.id }
        unfinished.insert(job, at: 0)
    }

    /// Removes a run folder that never completed.
    func discard(_ id: UUID) {
        guard !runs.contains(where: { $0.id == id }) else { return }
        do {
            try FileManager.default.removeItem(at: folder(for: id))
        } catch CocoaError.fileNoSuchFile {
        } catch {
            notice = "The unfinished analysis could not be deleted. Try again."
            return
        }
        unfinished.removeAll { $0.id == id }
    }

    /// Installs the video in the run folder. Keep the original camera take until analysis succeeds.
    /// Synchronous; call off the main actor.
    nonisolated static func stageVideo(from source: URL, into folder: URL, keepOriginal: Bool) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        let destination = folder.appending(path: "video.\(ext)")
        if keepOriginal {
            try FileManager.default.copyItem(at: source, to: destination)
        } else {
            try FileManager.default.moveItem(at: source, to: destination)
        }
        return destination
    }

    /// The longest side of a saved thumbnail, in pixels. A landscape video's frame then fills a game
    /// card's cover (about 370 × 188 points, drawn at 3×) without upscaling, at about 200 KB on disk.
    nonisolated static let thumbnailMaxDimension: CGFloat = 1280

    /// Remakes covers that are too small, one video at a time.
    nonisolated static let thumbnails = ThumbnailRefresher()

    /// A thumbnail of the video at half a second, as JPEG; nil when the video gives no picture or
    /// the task is cancelled.
    nonisolated static func makeThumbnail(for video: URL) async -> Data? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: thumbnailMaxDimension, height: thumbnailMaxDimension)
        guard let (image, _) = try? await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)),
              !Task.isCancelled else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.8)
    }

    /// Best-effort list thumbnail; failures only mean the court drawing.
    nonisolated static func writeThumbnail(for video: URL, to destination: URL) async {
        guard let data = await makeThumbnail(for: video) else { return }
        try? data.write(to: destination, options: .atomic)
    }

    /// A game card's cover, decoded off the main thread at `size` (pixels: the cover's size on
    /// screen), so a list of games doesn't hold full-size pictures; nil (the court drawing) without
    /// a thumbnail. A thumbnail smaller than the video allows (games imported when thumbnails were
    /// 320 pixels) is made again from the video first (`thumbnails`), so older games sharpen too.
    nonisolated static func coverImage(for run: AnalysisRun, thumbnail: URL, video: URL, size: CGSize) async -> UIImage? {
        // Reading the size doesn't decode the picture.
        guard let saved = await Task.detached(priority: .userInitiated, operation: { pixelSize(of: thumbnail) }).value
        else { return nil }
        let possible = min(thumbnailMaxDimension, max(run.width, run.height))
        if max(saved.width, saved.height) < possible - 1 {
            _ = await thumbnails.refresh(run.id, video: video, thumbnail: thumbnail)
        }
        guard !Task.isCancelled else { return nil }
        return await Task.detached(priority: .userInitiated) { downsample(thumbnail, toFill: size) }.value
    }

    nonisolated private static func pixelSize(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    /// Decodes the picture at the smallest size that still fills `size` (pixels) once cropped to
    /// it, as the cover's `scaledToFill` does, so it stays sharp. Never larger than the file.
    nonisolated private static func downsample(_ url: URL, toFill size: CGSize) -> UIImage? {
        guard let pixels = pixelSize(of: url),
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let longest = max(pixels.width, pixels.height)
        let fill = max(size.width / pixels.width, size.height / pixels.height)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // Decoded here, off the main thread, rather than when first drawn.
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: min(longest, (longest * fill).rounded(.up)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

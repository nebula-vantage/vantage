import Foundation
import Observation
import PhotosUI
import SwiftUI
import UIKit
import AVFoundation
import UniformTypeIdentifiers
import VantageKit

/// Imports one video at a time: copies it into a new run folder, writes its thumbnail, analyzes
/// it on device and adds the finished run to the store. Once the video is in its folder, Games
/// offers to mark the court (`CourtMarkingView`) while the analysis runs: with the corners saved
/// by the time it finishes, the game is measured then (rallies, shots, speed, landing spots).
/// Owned by the app, so the job keeps going while the user moves between screens.
@MainActor @Observable
final class RunImporter {
    struct Pending: Identifiable {
        let id: UUID
        /// When the analysis was first started: the game is named from it, as the unfinished card
        /// and the finished game are, so a game resumed days later keeps its name.
        var createdAt = Date.now
        /// Nil until the video has arrived from Photos.
        var sourceName: String?
        /// The video in the run's folder, once copied: what the court is marked on.
        var video: URL?
        /// When the video was recorded, from its metadata, once it has arrived.
        var recordedAt: Date?
        /// Nil while the video is being copied, then 0...1 during analysis.
        var progress: Double?
        /// When the pace clock for the time-left estimate started, and the progress then: when
        /// analysis (not the copy from Photos) started, and again each time the app comes back to
        /// the foreground, since analysis pauses while it's in the background.
        var analysisStartedAt: Date?
        var progressAtStart: Double = 0
    }

    private(set) var pending: Pending?
    /// Why the last import failed or stopped, until dismissed.
    var notice: String?

    private let store: RunStore
    private var job: Task<Void, Never>?
    private var pauseRequested = false
    @ObservationIgnored private var foregroundObserver: NSObjectProtocol?

    var isRunning: Bool { job != nil }

    init(store: RunStore) {
        self.store = store
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartPaceClock() }
        }
    }

    deinit {
        if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
    }

    /// Back in the foreground: time the pace from now, so the paused minutes don't count.
    private func restartPaceClock() {
        guard pending?.analysisStartedAt != nil, let progress = pending?.progress else { return }
        pending?.analysisStartedAt = .now
        pending?.progressAtStart = progress
    }

    func cancel() { job?.cancel() }

    func pause() {
        guard pending?.video != nil, let job else { return }
        pauseRequested = true
        job.cancel()
    }

    /// Cancels the running import, if any, and waits until it has stopped and its folder is gone,
    /// so deleting every game can't be followed by one more arriving. Says nothing about it after.
    func stop() async {
        guard let job else { return }
        pauseRequested = false
        job.cancel()
        await job.value
        notice = nil
    }

    func start(_ item: PhotosPickerItem) {
        start(recording: nil, importSource: "photos") {
            // Videos only in iCloud download here, which can take a while.
            guard let picked = try await item.loadTransferable(type: PickedVideo.self) else {
                throw AnalysisError.message("This video can't be read from Photos.")
            }
            return picked.url
        }
    }

    func startFile(_ url: URL) {
        start(recording: nil, importSource: "files") {
            try await Task.detached {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try VideoInput.coordinatedTemporaryCopy(of: url)
            }.value
        }
    }

    @discardableResult
    func start(_ take: CameraTake) -> Bool {
        start(recording: take, importSource: nil) { take.url }
    }

    @discardableResult
    private func start(
        recording: CameraTake?, importSource: String?, sourceURL: @escaping () async throws -> URL
    ) -> Bool {
        guard job == nil else { return false }
        guard let model = Bundle.main.url(forResource: "VantageDetector", withExtension: "mlmodelc") else {
            notice = "Missing model. Add the exported VantageDetector.mlpackage to the app target."
            return false
        }
        let id = UUID()
        let folder = store.folder(for: id)
        notice = nil
        pending = Pending(id: id, sourceName: recording?.url.lastPathComponent, recordedAt: recording?.startedAt, progress: nil)
        if let importSource {
            UsageReporter.shared.track("game_import_started", props: ["source": importSource])
        }
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            defer { finishJob() }
            var staged: AnalysisJob?
            do {
                let source = try await sourceURL()
                if recording != nil {
                    let duration = try? await AVURLAsset(url: source).load(.duration).seconds
                    UsageReporter.shared.track("recording_saved", duration: duration.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil })
                }
                defer {
                    if recording == nil { try? FileManager.default.removeItem(at: source.deletingLastPathComponent()) }
                }
                try Task.checkCancellation()
                let recordedAt: Date?
                if let recording { recordedAt = recording.startedAt }
                else { recordedAt = await Self.recordingDate(of: source) }
                pending?.recordedAt = recordedAt
                pending?.sourceName = source.lastPathComponent
                let video = try await Task.detached {
                    try RunStore.stageVideo(from: source, into: folder, keepOriginal: recording != nil)
                }.value
                try Task.checkCancellation()
                var document = AnalysisJob(id: id, sourceName: source.lastPathComponent, videoFileName: video.lastPathComponent)
                document.recordedAt = recordedAt
                if recording != nil { document.cameraTake = true }
                pending?.createdAt = document.createdAt
                try document.save(in: folder)
                staged = document
                try await analyze(document, video: video, folder: folder, model: model)
                if let recording { try? FileManager.default.removeItem(at: recording.url) }
            } catch is CancellationError {
                if pauseRequested, let staged {
                    keepUnfinished(staged, paused: true, message: "Analysis paused. Your video was kept.")
                } else {
                    store.discard(id)
                    notice = "Analysis cancelled." + Self.recoveryMessage(for: recording)
                    UsageReporter.shared.track("analysis_cancelled")
                }
            } catch {
                // A file that can't be read as a video has nothing to resume: say so once and
                // drop Vantage's copy. Anything else keeps the video for Resume analysis.
                if let staged, !Self.isUnreadableVideo(error) {
                    keepUnfinished(staged, paused: false, message: Self.message(for: error))
                } else {
                    store.discard(id)
                    notice = Self.message(for: error) + Self.recoveryMessage(for: recording)
                }
                UsageReporter.shared.track("analysis_failed", props: ["reason": Self.failureKind(error)])
            }
        }
        return true
    }

    private func analyze(_ document: AnalysisJob, video: URL, folder: URL, model: URL) async throws {
        await RunStore.writeThumbnail(for: video, to: folder.appending(path: AnalysisRun.thumbnailFileName))
        pending?.video = video
        // Read, then write: reading `pending` inside its own assignment is an exclusivity violation.
        if pending?.progress == nil { pending?.progress = 0 }
        // The pace clock starts at the analyzer's first report, not here: on Resume that report is
        // where the checkpoint left off (60% a few seconds in), which counted from 0% read as a
        // racing pace ("less than a minute left" with minutes to go).
        pending?.analysisStartedAt = nil
        let analysisStarted = Date.now
        // The analysis also saves what the game's video draws (playback.bin) from its own
        // tracking, so opening the game neither decodes every detection nor tracks the ball.
        let result = try await VideoAnalyzer().analyze(
            video: video, model: model, destination: folder.appending(path: AnalysisRun.detectionsFileName),
            playbackDestination: folder.appending(path: PlaybackTrack.fileName), resume: true
        ) { value in
            await MainActor.run {
                if self.pending?.analysisStartedAt == nil {
                    self.pending?.analysisStartedAt = .now
                    self.pending?.progressAtStart = value
                }
                self.pending?.progress = value
            }
        }
        #if DEBUG
        // UI check hook: `-holdAfterAnalysis` keeps the import at 100% for four seconds,
        // ignoring Cancel as slow work there would, so Cancel at 100% can be checked.
        if LaunchHooks.take("-holdAfterAnalysis") { try? await Task.sleep(for: .seconds(4)) }
        #endif
        try Task.checkCancellation()
        let run = AnalysisRun(
            id: document.id, createdAt: document.createdAt, sourceName: document.sourceName,
            videoFileName: video.lastPathComponent, frames: result.frames, ballFrames: result.ballFrames,
            trackedBallFrames: result.trackedBallFrames,
            averageMilliseconds: result.averageMilliseconds, width: result.width, height: result.height,
            durationSeconds: result.durationSeconds, recordedAt: document.recordedAt)
        // Corners marked during the analysis: measure the game before it appears, so it
        // opens with its stats. Marked later, `RunStore.saveCourt` measures it then. Off the
        // main actor, and cancelled with the import, which then stops waiting for it.
        if let court = RunStore.loadCourt(in: folder) {
            let measuring = Task.detached(priority: .userInitiated) {
                try await RunStore.writeStats(in: folder, court: court, video: video)
            }
            _ = try? await withTaskCancellationHandler { try await measuring.value } onCancel: { measuring.cancel() }
        }
        // Cancelled at 100%, while the game was being measured or saved: it doesn't appear.
        try Task.checkCancellation()
        try store.add(run)
        UsageReporter.shared.track(
            "analysis_completed", duration: Date.now.timeIntervalSince(analysisStarted),
            props: ["video_seconds": String(Int(result.durationSeconds.rounded())),
                    "court_marked": store.court(for: run) == nil ? "no" : "yes"])
        if store.court(for: run) != nil, store.stats(for: run) == nil { await store.measure(run.id) }
    }

    private func keepUnfinished(_ document: AnalysisJob, paused: Bool, message: String) {
        var saved = document
        saved.state = paused ? .paused : .failed
        saved.progress = pending?.progress
        saved.message = message
        try? saved.save(in: store.folder(for: document.id))
        store.exposeUnfinished(saved)
        // The unfinished game's card says what happened, right under the capture card: a banner
        // with the same words would say it twice.
        notice = nil
    }

    func resume(_ document: AnalysisJob, restart: Bool = false) {
        guard job == nil, store.unfinished.contains(where: { $0.id == document.id }),
              let model = Bundle.main.url(forResource: "VantageDetector", withExtension: "mlmodelc") else { return }
        let folder = store.folder(for: document.id)
        let video = folder.appending(path: document.videoFileName)
        guard let values = try? video.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true else {
            notice = "The saved video could not be opened. Its files were kept."
            return
        }
        if restart {
            let detections = folder.appending(path: AnalysisRun.detectionsFileName)
            do {
                for artifact in [detections, detections.appendingPathExtension("checkpoint.json"),
                                 detections.appendingPathExtension("partial"),
                                 folder.appending(path: PlaybackTrack.fileName)] {
                    do { try FileManager.default.removeItem(at: artifact) } catch CocoaError.fileNoSuchFile {}
                }
            } catch {
                notice = "Could not reset analysis. Your video was kept."
                return
            }
        }
        notice = nil
        // Running again: if Vantage closes this time, the card says so rather than repeating the
        // last pause or failure ("Analysis paused. Your video was kept.").
        var document = document
        document.state = .running
        document.message = nil
        // Restart's detections are gone: its saved progress would show until the first report.
        if restart { document.progress = nil }
        try? document.save(in: folder)
        // Restart begins again at 0%; Resume shows where it stopped until the analyzer catches up.
        pending = Pending(id: document.id, createdAt: document.createdAt, sourceName: document.sourceName,
                          recordedAt: document.recordedAt, progress: document.progress)
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            defer { finishJob() }
            do {
                try await analyze(document, video: video, folder: folder, model: model)
                // A take recorded in Vantage waits in Recordings until its game is saved (`start` removes it
                // then); one finished through Resume stayed there for good, a second full copy in Files.
                // Only the camera's own: a take someone kept and imported again through Files stays.
                if document.cameraTake == true { VantageRecording.removeOriginal(named: document.sourceName) }
            } catch is CancellationError {
                if pauseRequested { keepUnfinished(document, paused: true, message: "Analysis paused. Your video was kept.") }
                else { store.discard(document.id) }
            } catch {
                // As a new import does: a video that can't be read has nothing to resume, so its card
                // (including one an earlier version kept) goes, and the banner says why once.
                if Self.isUnreadableVideo(error) {
                    store.discard(document.id)
                    notice = Self.message(for: error)
                } else {
                    keepUnfinished(document, paused: false, message: Self.message(for: error))
                }
            }
        }
    }

    private func finishJob() {
        job = nil
        pending = nil
        pauseRequested = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private static func recoveryMessage(for recording: CameraTake?) -> String {
        recording == nil ? "" : " Your original is in Files → On My iPhone → Vantage → Recordings."
    }

    /// What kind of failure it was, for the usage report: never the message itself, which can
    /// name the video.
    nonisolated static func failureKind(_ error: Error) -> String {
        if error is AnalysisError { return "analysis" }
        if isOutOfSpace(error) { return "no_space" }
        if isInterruption(error) { return "interrupted" }
        if (error as NSError).domain == AVFoundationErrorDomain { return "not_a_video" }
        return "other"
    }

    /// AVFoundation stopped for a while rather than for good: the decoder was taken away while
    /// Vantage was off screen, or the media services restarted. Resuming picks up from there.
    nonisolated static func isInterruption(_ error: Error) -> Bool {
        let error = error as NSError
        guard error.domain == AVFoundationErrorDomain else { return false }
        let passing: [AVError.Code] = [.decoderTemporarilyUnavailable, .operationInterrupted, .mediaServicesWereReset,
                                       .sessionWasInterrupted, .outOfMemory]
        return passing.contains { $0.rawValue == error.code }
    }

    /// AVFoundation can't read the file as a video on this iPhone (a format or codec it can't
    /// decode, a damaged or protected file). Trying again won't help.
    nonisolated static func isUnreadableVideo(_ error: Error) -> Bool {
        (error as NSError).domain == AVFoundationErrorDomain && !isInterruption(error) && !isOutOfSpace(error)
    }

    nonisolated private static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        return (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError)
            || (error.domain == AVFoundationErrorDomain && error.code == AVError.Code.diskFull.rawValue)
    }

    /// What went wrong, in words people can act on. The analyzer's own errors already are;
    /// AVFoundation's aren't ("Cannot Open" for a file that isn't a video), nor is a full disk's.
    nonisolated static func message(for error: Error) -> String {
        if let error = error as? AnalysisError { return error.localizedDescription }
        if isOutOfSpace(error) {
            return "There isn't enough space on this iPhone to import this video. Free up some space and try again."
        }
        if isInterruption(error) {
            return "The analysis stopped while Vantage was in the background. Resume it to pick up where it stopped."
        }
        let error = error as NSError
        if error.domain == AVFoundationErrorDomain {
            return "This file couldn't be opened as a video. Choose another video."
        }
        return "This video couldn't be analyzed. \(error.localizedDescription)"
    }

    /// When a video was recorded, from its metadata (Photos' creation date travels in the file);
    /// nil when it doesn't say. Read before analysis so the game is named for when it was played.
    nonisolated static func recordingDate(of video: URL) async -> Date? {
        guard let item = try? await AVURLAsset(url: video).load(.creationDate) else { return nil }
        // The clock time where it was recorded, as the web reads it, not converted to this
        // phone's time zone; a date in another form falls back to the absolute time.
        if let text = try? await item.load(.stringValue), let local = GameName.recordedWallClock(text) {
            return local
        }
        return try? await item.load(.dateValue)
    }
}

/// A video from the photo library. Photos hands over a file that's deleted once the import
/// closure returns, so it's copied into its own temporary folder (keeping the original name).
private struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appending(path: received.file.lastPathComponent)
            do {
                try FileManager.default.copyItem(at: received.file, to: copy)
                return PickedVideo(url: copy)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }
    }
}

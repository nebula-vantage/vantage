import Foundation
import Observation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VantageKit

/// One durable on-device analysis at a time. The app owns the task, not a screen;
/// background expiration pauses it without deleting the source or committed detections.
@MainActor @Observable
final class RunImporter {
  struct Pending: Identifiable {
    let id: UUID
    var sourceName: String?
    var progress: Double?
    var status: String
    var canResume: Bool
  }

  private(set) var pending: Pending?
  var notice: String?
  private let store: RunStore
  private var job: Task<Void, Never>?
  private var saved: AnalysisJob?
  @ObservationIgnored private var background: AnalysisBackgroundCoordinator!
  private var pauseMessage: String?
  private var pauseWasRequestedByUser = false
  private var lastSavedProgress = -1.0

  var isRunning: Bool { job != nil }
  var canStart: Bool { job == nil && pending == nil }
  var currentJobID: UUID? { saved?.id }
  var hasSavedVideo: Bool {
    guard let saved else { return false }
    return FileManager.default.fileExists(
      atPath: store.folder(for: saved.id).appending(path: saved.videoFileName).path)
  }
  var allowsAutomaticResume: Bool { saved?.autoResume != false && saved?.state != .failed }

  init(store: RunStore) {
    self.store = store
    recover()
    background = AnalysisBackgroundCoordinator(owner: self)
  }

  func start(_ item: PhotosPickerItem) {
    guard canStart else { return }
    pauseWasRequestedByUser = false
    notice = nil
    let id = UUID()
    pending = Pending(
      id: id, sourceName: nil, progress: nil,
      status: "Copying from Photos. Keep Vantage open until the video is saved.", canResume: false)
    background.beginGrace()
    UIApplication.shared.isIdleTimerDisabled = true
    job = Task {
      defer { finishWorker() }
      do {
        guard let picked = try await item.loadTransferable(type: PickedVideo.self) else {
          throw AnalysisError.message("This video can't be read from Photos.")
        }
        defer { try? FileManager.default.removeItem(at: picked.url.deletingLastPathComponent()) }
        try Task.checkCancellation()
        try await stage(picked.url, name: picked.url.lastPathComponent, id: id)
        try await analyzeSaved()
      } catch { handle(error) }
    }
  }

  /// Files/iCloud providers retain ownership of their originals. Hold the security scope
  /// until an app-owned copy has been staged, including while the provider downloads it.
  func startFile(_ source: URL) {
    guard canStart else { return }
    pauseWasRequestedByUser = false
    let access = source.startAccessingSecurityScopedResource()
    let id = UUID()
    notice = nil
    pending = Pending(
      id: id, sourceName: source.lastPathComponent, progress: nil,
      status: "Copying from Files. Keep Vantage open until the video is saved.", canResume: false)
    background.beginGrace()
    UIApplication.shared.isIdleTimerDisabled = true
    job = Task {
      defer {
        if access { source.stopAccessingSecurityScopedResource() }
        finishWorker()
      }
      do {
        let copy = try await Task.detached(priority: .userInitiated) {
          try VideoInput.coordinatedTemporaryCopy(of: source)
        }.value
        defer { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
        try Task.checkCancellation()
        try await stage(copy, name: source.lastPathComponent, id: id)
        try await analyzeSaved()
      } catch { handle(error) }
    }
  }

  /// A full recording is saved first. Live preview detections are NOT used as complete
  /// analysis: final processing reads every source frame through the resumable analyzer.
  func startRecordedVideo(_ url: URL) {
    guard canStart else {
      notice = "Your recording is saved. Finish the current analysis to process it."
      return
    }
    pauseWasRequestedByUser = false
    let id = UUID()
    notice = nil
    pending = Pending(
      id: id, sourceName: "Recorded match", progress: nil,
      status: "Saving your recording…", canResume: false)
    background.beginGrace()
    UIApplication.shared.isIdleTimerDisabled = UIApplication.shared.applicationState == .active
    job = Task {
      defer { finishWorker() }
      do {
        try await stage(
          url, name: "Recorded match · \(Date.now.formatted(date: .abbreviated, time: .shortened))",
          id: id)
        // Only the app-owned capture directory is removed, after the durable move.
        if url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
          == "Captures"
        {
          try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        try await analyzeSaved()
      } catch { handle(error) }
    }
  }

  private func stage(_ source: URL, name: String, id: UUID) async throws {
    let folder = store.folder(for: id)
    let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
    var document = AnalysisJob(
      id: id, sourceName: name, videoFileName: "video.\(ext)", state: .importing)
    document.autoResume = !pauseWasRequestedByUser
    try document.save(in: folder)  // Preserve intent before moving the owned input.
    saved = document
    _ = try await Task.detached(priority: .userInitiated) {
      try RunStore.moveVideo(from: source, into: folder)
    }.value
    try Task.checkCancellation()
    document.state = .ready
    try document.save(in: folder)
    saved = document
  }

  func resume() {
    guard job == nil, hasSavedVideo else { return }
    pauseWasRequestedByUser = false
    saved?.autoResume = true
    saved?.state = .ready
    pauseMessage = nil
    startSavedWorker(requestContinued: true)
  }

  /// Pause is non-destructive, including when the system's progress UI is cancelled.
  func pause() {
    pauseWasRequestedByUser = true
    saved?.autoResume = false
    pauseMessage = "Paused by you. Tap Resume to continue from saved detections."
    // Persist intent before cancellation: an immediate force-quit must not undo manual pause.
    persistPause()
    if let id = saved?.id { background.cancelRequests(jobID: id) }
    job?.cancel()
  }

  func pauseForSystem(_ message: String, automaticallyResume: Bool = true) {
    pauseMessage = message
    let mayResume = automaticallyResume && saved?.autoResume != false
    saved?.autoResume = mayResume
    persistPause()
    job?.cancel()
  }

  /// Recompute derived detections without deleting the only copy of a live recording.
  func restart() {
    guard job == nil, var saved else { return }
    let folder = store.folder(for: saved.id)
    do {
      let detections = folder.appending(path: AnalysisRun.detectionsFileName)
      for url in [
        detections, detections.appendingPathExtension("partial"),
        detections.appendingPathExtension("checkpoint.json"),
      ] {
        if FileManager.default.fileExists(atPath: url.path) {
          try FileManager.default.removeItem(at: url)
        }
      }
      saved.progress = 0
      saved.state = .ready
      saved.autoResume = true
      saved.message = nil
      try saved.save(in: folder)
      self.saved = saved
      resume()
    } catch {
      notice = "Could not restart analysis: \(error.localizedDescription) Your video is kept."
    }
  }

  /// Explicitly destructive; the UI asks before removing a saved video/checkpoint.
  func discard() {
    guard job == nil, let id = saved?.id ?? pending?.id else { return }
    background.cancelRequests(jobID: id)
    store.discard(id)
    saved = nil
    pending = nil
    notice = nil
  }

  func applicationBecameActive() {
    if saved == nil && job == nil { recover() }
    if isRunning {
      // A restored job can start before UIApplication becomes active. Request its
      // continued-processing lease now, but never resubmit a job already being paused.
      if let saved, saved.state == .running, saved.autoResume != false {
        background.requestContinued(for: saved)
      }
      return
    }
    if job == nil, saved != nil, allowsAutomaticResume, hasSavedVideo {
      startSavedWorker(requestContinued: true)
    } else if canStart {
      // A recording may have finalized while the process/view was interrupted.
      recoverRecording()
    }
  }

  func applicationEnteredBackground() {
    guard isRunning else { return }
    background.beginGrace()
    background.scheduleDeferred()
  }

  func runScheduledTask() {
    guard hasSavedVideo, isRunning || allowsAutomaticResume else {
      background.finish(success: false)
      return
    }
    if !isRunning { startSavedWorker(requestContinued: false) }
  }

  func backgroundMessage(_ text: String) { pending?.status = text }

  private func startSavedWorker(requestContinued: Bool) {
    guard job == nil, let saved else { return }
    pending = Pending(
      id: saved.id, sourceName: saved.sourceName, progress: saved.progress,
      status: "Resuming saved analysis…", canResume: false)
    notice = nil
    pauseMessage = nil
    background.beginGrace()
    UIApplication.shared.isIdleTimerDisabled = UIApplication.shared.applicationState == .active
    job = Task {
      defer { finishWorker() }
      do { try await analyzeSaved(requestContinued: requestContinued) } catch { handle(error) }
    }
  }

  private func analyzeSaved(requestContinued: Bool = true) async throws {
    try Task.checkCancellation()
    guard var document = saved else { throw AnalysisError.message("No saved analysis job.") }
    guard let model = Bundle.main.url(forResource: "VantageDetector", withExtension: "mlmodelc")
    else {
      throw AnalysisError.message(
        "Missing model. Add the exported VantageDetector.mlpackage to the app target.")
    }
    let folder = store.folder(for: document.id)
    let video = folder.appending(path: document.videoFileName)
    document.state = .running
    document.message = nil
    try document.save(in: folder)
    saved = document
    pending = Pending(
      id: document.id, sourceName: document.sourceName, progress: document.progress ?? 0,
      status: "Analyzing with checkpointed, background-safe processing…", canResume: false)
    if requestContinued { background.requestContinued(for: document) }
    let thumbnail = folder.appending(path: AnalysisRun.thumbnailFileName)
    if !FileManager.default.fileExists(atPath: thumbnail.path) {
      await RunStore.writeThumbnail(for: video, to: thumbnail)
    }
    let result = try await VideoAnalyzer().analyze(
      video: video, model: model,
      destination: folder.appending(path: AnalysisRun.detectionsFileName), resume: true,
      backgroundSafe: true
    ) { [weak self] value in
      await self?.updateProgress(value)
    }
    try Task.checkCancellation()
    let run = AnalysisRun(
      id: document.id, createdAt: document.createdAt, sourceName: document.sourceName,
      videoFileName: document.videoFileName, frames: result.frames, ballFrames: result.ballFrames,
      trackedBallFrames: result.trackedBallFrames, averageMilliseconds: result.averageMilliseconds,
      width: result.width, height: result.height, durationSeconds: result.durationSeconds)
    try store.add(run)  // Publish completion before removing the durable intent.
    try? FileManager.default.removeItem(at: folder.appending(path: AnalysisJob.fileName))
    background.cancelRequests(jobID: document.id)
    background.finish(success: true)
    saved = nil
    pending = nil
  }

  private func updateProgress(_ fraction: Double) {
    pending?.progress = fraction
    saved?.progress = fraction
    background.update(fraction)
    if fraction - lastSavedProgress >= 0.01, let saved {
      try? saved.save(in: store.folder(for: saved.id))
      lastSavedProgress = fraction
    }
  }

  private func handle(_ error: Error) {
    background.finish(success: false)
    if hasSavedVideo {
      if error is CancellationError {
        persistPause()
        if allowsAutomaticResume { background.scheduleDeferred() }
      } else {
        saved?.state = .failed
        saved?.autoResume = false
        saved?.message = error.localizedDescription
        if let saved { try? saved.save(in: store.folder(for: saved.id)) }
        pending?.status = "Analysis stopped: \(error.localizedDescription) Your video is kept."
        pending?.canResume = true
        notice = error.localizedDescription
      }
    } else {
      if let id = saved?.id ?? pending?.id { store.discard(id) }
      saved = nil
      pending = nil
      notice =
        error is CancellationError
        ? "Import paused before the video was saved. Select it again from Photos."
        : error.localizedDescription
    }
  }

  private func persistPause() {
    // A copy/move can create the job after Pause was tapped. Keep that manual intent
    // across the handoff instead of allowing a background task to restart it.
    if pauseWasRequestedByUser { saved?.autoResume = false }
    saved?.state = .paused
    saved?.message = pauseMessage ?? "Analysis interrupted. Resume from the saved checkpoint."
    if let saved {
      try? saved.save(in: store.folder(for: saved.id))
      pending = Pending(
        id: saved.id, sourceName: saved.sourceName, progress: saved.progress,
        status: saved.message!, canResume: true)
    }
  }

  private func finishWorker() {
    job = nil
    UIApplication.shared.isIdleTimerDisabled = false
    background.endGrace()
    lastSavedProgress = -1
  }

  private func recover() {
    guard saved == nil, job == nil,
      let folders = try? FileManager.default.contentsOfDirectory(
        at: store.root,
        includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles])
    else { return }
    let documents = folders.compactMap { folder -> AnalysisJob? in
      guard (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
        !FileManager.default.fileExists(
          atPath: folder.appending(path: AnalysisRun.metadataFileName).path)
      else { return nil }
      return try? AnalysisJob.load(in: folder)
    }.sorted { $0.createdAt < $1.createdAt }
    guard var document = documents.first else { return }
    if document.state == .running { document.state = .paused }
    saved = document
    pending = Pending(
      id: document.id, sourceName: document.sourceName, progress: document.progress,
      status: document.message ?? "Saved analysis found. Resume to continue; your video was kept.",
      canResume: hasSavedVideo)
    if !hasSavedVideo {
      saved?.autoResume = false
      pending?.status =
        "The video copy was interrupted. Discard this job and select the original again."
    }
  }

  private func recoverRecording() {
    let root = URL.documentsDirectory.appending(path: "Captures", directoryHint: .isDirectory)
    guard
      let folders = try? FileManager.default.contentsOfDirectory(
        at: root,
        includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles])
    else { return }
    for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
      guard (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true
      else { continue }
      let video = folder.appending(path: "recording.mov")
      if FileManager.default.fileExists(atPath: folder.appending(path: "ready").path),
        FileManager.default.fileExists(atPath: video.path)
      {
        startRecordedVideo(video)
        return
      }
    }
  }
}

/// Photos deletes its handed-over URL when the transfer returns. Own a temporary copy first.
private struct PickedVideo: Transferable {
  let url: URL
  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(importedContentType: .movie) { received in
      try await Task.detached(priority: .userInitiated) {
        PickedVideo(url: try VideoInput.temporaryCopy(of: received.file))
      }.value
    }
  }
}

import BackgroundTasks
import UIKit
import VantageKit

/// CPU-only background leases. Continued processing is user initiated and available on
/// iOS 26+; legacy processing is discretionary. Neither survives a user's force-quit.
@MainActor
final class AnalysisBackgroundCoordinator {
  static var processingID: String { "\(Bundle.main.bundleIdentifier!).analysis" }
  private weak var owner: RunImporter?
  private var active: BGTask?
  private var grace: UIBackgroundTaskIdentifier = .invalid
  private var graceGeneration = 0
  private var registered: Set<String> = []
  private var requestedFor: UUID?

  init(owner: RunImporter) {
    self.owner = owner
    BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.processingID, using: .main) {
      [weak self] task in
      Task { @MainActor in self?.receive(task, jobID: nil) }
    }
  }

  func beginGrace() {
    // Never let a 30-second fallback lease prematurely cancel an extended OS task.
    guard active == nil, grace == .invalid else { return }
    graceGeneration += 1
    let generation = graceGeneration
    grace = UIApplication.shared.beginBackgroundTask(withName: "Save video analysis") {
      [weak self] in
      Task { @MainActor in
        guard let self, self.graceGeneration == generation, self.active == nil else { return }
        self.owner?.pauseForSystem("iOS paused analysis. Your video and checkpoint are saved.")
        self.endGrace()
      }
    }
  }

  func endGrace() {
    guard grace != .invalid else { return }
    graceGeneration += 1
    UIApplication.shared.endBackgroundTask(grace)
    grace = .invalid
  }

  func requestContinued(for job: AnalysisJob) {
    guard active == nil, requestedFor != job.id else { return }
    guard UIApplication.shared.applicationState == .active else {
      scheduleDeferred()
      return
    }
    guard #available(iOS 26.0, *) else {
      owner?.backgroundMessage(
        "Checkpointed analysis; iOS may grant background time, otherwise resume in Vantage.")
      scheduleDeferred()
      return
    }
    let identifier = "\(Bundle.main.bundleIdentifier!).continued.\(job.id.uuidString)"
    if registered.insert(identifier).inserted {
      let accepted = BGTaskScheduler.shared.register(
        forTaskWithIdentifier: identifier, using: .main
      ) { [weak self] task in
        Task { @MainActor in self?.receive(task, jobID: job.id) }
      }
      if !accepted {
        registered.remove(identifier)
        owner?.backgroundMessage(
          "Background processing is unavailable. Your progress is checkpointed.")
        scheduleDeferred()
        return
      }
    }
    requestedFor = job.id
    let request = BGContinuedProcessingTaskRequest(
      identifier: identifier,
      title: "Analyzing your video", subtitle: job.sourceName)
    request.strategy = .fail
    // Default resources only: no background GPU entitlement or hidden background mode.
    request.requiredResources = []
    Task { [weak self] in
      do {
        try await Self.submit(request)
        guard self?.owner?.currentJobID == job.id, self?.owner?.isRunning == true,
          self?.owner?.allowsAutomaticResume == true
        else {
          BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
          return
        }
      } catch {
        guard let self, self.owner?.currentJobID == job.id,
          self.owner?.allowsAutomaticResume == true
        else { return }
        if self.requestedFor == job.id { self.requestedFor = nil }
        self.owner?.backgroundMessage(
          "iOS couldn't grant continued processing now. Progress is saved if it pauses.")
        self.scheduleDeferred()
      }
    }
  }

  private func receive(_ task: BGTask, jobID: UUID?) {
    guard let owner, owner.hasSavedVideo, owner.allowsAutomaticResume,
      jobID == nil || owner.currentJobID == jobID
    else {
      task.setTaskCompleted(success: false)
      return
    }
    guard active == nil else {
      task.setTaskCompleted(success: false)
      return
    }
    active = task
    let mayResumeAutomatically: Bool
    if #available(iOS 26.0, *), task is BGContinuedProcessingTask {
      // Continued-task expiration can mean the user cancelled its system UI.
      // iOS doesn't distinguish that from resource expiration: require manual Resume.
      mayResumeAutomatically = false
    } else {
      mayResumeAutomatically = true
    }
    task.expirationHandler = { [weak self, weak task] in
      Task { @MainActor in
        guard let self, let task, self.active === task else { return }
        self.owner?.pauseForSystem(
          "Background time ended. Tap Resume; your video and checkpoint are saved.",
          automaticallyResume: mayResumeAutomatically)
        self.finish(success: false)
        if mayResumeAutomatically { self.scheduleDeferred() }
      }
    }
    if #available(iOS 26.0, *), let continued = task as? BGContinuedProcessingTask {
      continued.progress.totalUnitCount = 1_000
    }
    endGrace()
    owner.backgroundMessage(
      "Analyzing in the background; iOS can pause this task if resources are needed.")
    owner.runScheduledTask()
  }

  func update(_ fraction: Double) {
    if #available(iOS 26.0, *), let continued = active as? BGContinuedProcessingTask {
      continued.progress.completedUnitCount = Int64(min(1, max(0, fraction)) * 1_000)
    }
  }

  func scheduleDeferred() {
    guard owner?.hasSavedVideo == true, owner?.allowsAutomaticResume == true else { return }
    let request = BGProcessingTaskRequest(identifier: Self.processingID)
    request.requiresNetworkConnectivity = false
    request.requiresExternalPower = false
    request.earliestBeginDate = .now.addingTimeInterval(60)
    Task {
      // The OS may decline/discard this request (e.g. Background App Refresh off).
      // The durable job remains available to the foreground Resume button.
      try? await Self.submit(request)
    }
  }

  func finish(success: Bool) {
    active?.setTaskCompleted(success: success)
    active = nil
    requestedFor = nil
    endGrace()
  }

  func cancelRequests(jobID: UUID) {
    if requestedFor == jobID { requestedFor = nil }
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.processingID)
    BGTaskScheduler.shared.cancel(
      taskRequestWithIdentifier: "\(Bundle.main.bundleIdentifier!).continued.\(jobID.uuidString)")
  }

  private nonisolated static func submit(_ request: BGTaskRequest) async throws {
    if #available(iOS 27.0, *) {
      try await BGTaskScheduler.shared.submitTaskRequest(request)
    } else {
      try BGTaskScheduler.shared.submit(request)
    }
  }
}

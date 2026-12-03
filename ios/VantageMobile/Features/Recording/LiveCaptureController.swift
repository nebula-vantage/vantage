@preconcurrency import AVFoundation
import CoreImage
import Foundation
import Observation
import UIKit
import VantageKit

/// Retains an immutable camera-owned buffer until synchronous inference returns. The
/// capture pool cannot reuse it while retained; only one is held by the bounded pipeline.
private struct RetainedCameraBuffer: @unchecked Sendable { let value: CVPixelBuffer }

struct LiveSnapshot: Sendable {
  let frame: FrameDetections
  let ball: TrackedBall?
  let counts: LiveFrameGate.Counts
  let capturedAt: Date
}

/// Experimental foreground camera. The complete 720p movie is independent of the
/// sampled detector. A completed movie is persisted before asking the importer to analyze it.
@MainActor @Observable
final class LiveCaptureController {
  enum State { case opening, ready, recording, finishing, stopped, failed }
  private(set) var state = State.opening
  private(set) var snapshot: LiveSnapshot?
  private(set) var message = "Opening camera…"
  private(set) var rotation: CGFloat = 90
  private(set) var hasAudio = false
  private(set) var liveAvailable = false
  private(set) var liveStatus = "Loading the live detector…"
  private(set) var needsSettings = false
  private(set) var startedAt: Date?
  var liveEnabled = true
  var onRecordingReady: ((URL) -> Void)?
  @ObservationIgnored private var service: LiveCameraService!
  @ObservationIgnored private var isOpen = true
  @ObservationIgnored private var isForeground = true
  @ObservationIgnored private var requestedStop = false
  @ObservationIgnored private var savingLease: UIBackgroundTaskIdentifier = .invalid

  var session: AVCaptureSession { service.session }
  var isBusy: Bool { state == .recording || state == .finishing }

  init() {
    service = LiveCameraService { [weak self] event in
      Task { @MainActor in self?.receive(event) }
    }
  }

  func open() async {
    #if targetEnvironment(simulator)
      state = .failed
      liveEnabled = false
      liveStatus = "Camera and live feedback are unavailable in Simulator."
      message =
        "Live recording requires a physical iPhone. Import a video to test processing in Simulator."
    #else
      let camera = await Self.authorized(for: .video)
      guard isOpen else { return }
      guard camera else {
        state = .failed
        message = "Camera access is off. Enable it in Settings to record a match."
        needsSettings = true
        liveEnabled = false
        liveStatus = "Live feedback needs camera access."
        return
      }
      let microphone = await Self.authorized(for: .audio)
      guard isOpen else { return }
      service.configure(audio: microphone, rotation: Self.angle(UIDevice.current.orientation) ?? 90)
    #endif
  }

  func record() {
    guard state == .ready else { return }
    requestedStop = false
    state = .finishing  // Disable repeated taps while the recording delegate starts.
    message = "Starting recording…"
    UIApplication.shared.isIdleTimerDisabled = true
    service.record()
  }

  func finish() {
    guard isBusy else { return }
    requestedStop = true
    state = .finishing
    message = "Saving the full video…"
    beginSavingLease()
    service.stop(closeSession: false)
  }

  func sceneBecameInactive() {
    isForeground = false
    if isBusy {
      requestedStop = true
      state = .finishing
      message = "Camera stopped in the background. Saving your recording…"
      beginSavingLease()
    }
    service.stop(closeSession: true)
    snapshot = nil
    if !isBusy {
      state = .stopped
      message = "Camera paused. Close and reopen recording to continue."
    }
  }

  func close() {
    isOpen = false
    service.stop(closeSession: true)
    // A completed recording may already have handed idle-timer ownership to analysis.
    if isBusy { UIApplication.shared.isIdleTimerDisabled = false }
    snapshot = nil
  }

  func setLiveEnabled(_ enabled: Bool) {
    liveEnabled = enabled
    service.setLiveEnabled(enabled)
    if !enabled { snapshot = nil }
  }

  func orientationChanged() {
    guard !isBusy, let angle = Self.angle(UIDevice.current.orientation) else { return }
    service.updateRotation(angle)
  }

  private func receive(_ event: LiveCameraService.Event) {
    switch event {
    case .ready(let audio):
      guard isOpen, isForeground, state == .opening else {
        service.stop(closeSession: true)
        return
      }
      hasAudio = audio
      state = .ready
      message =
        audio
        ? "Experimental live detection · keep the camera fixed."
        : "Microphone unavailable: recording video without audio."
    case .liveAvailability(let available, let text):
      guard isOpen else { return }
      liveAvailable = available
      liveStatus = text
      if !available { setLiveEnabled(false) }
    case .rotation(let angle): rotation = angle
    case .frame(let frame):
      guard isOpen, state == .ready || state == .recording else { return }
      snapshot = frame
    case .started:
      guard !requestedStop else { return }
      state = .recording
      startedAt = .now
      message = "Recording 720p video. Live detections are sampled, not complete match stats."
    case .finished(let url):
      state = .stopped
      message = "Recording saved. Preparing complete analysis…"
      UIApplication.shared.isIdleTimerDisabled = false
      endSavingLease()
      onRecordingReady?(url)
    case .failure(let text):
      guard isOpen || isBusy else { return }
      state = .failed
      liveAvailable = false
      setLiveEnabled(false)
      liveStatus = "Live feedback unavailable. Close and reopen the recorder to retry."
      message = text
      UIApplication.shared.isIdleTimerDisabled = false
      endSavingLease()
    case .interrupted(let text):
      guard isOpen || isBusy else { return }
      message = text
      snapshot = nil
      if isBusy {
        requestedStop = true
        state = .finishing
        beginSavingLease()
      } else {
        state = .stopped
      }
    case .message(let text): message = text
    }
  }

  private func beginSavingLease() {
    guard savingLease == .invalid else { return }
    savingLease = UIApplication.shared.beginBackgroundTask(withName: "Finish match recording") {
      [weak self] in
      Task { @MainActor in self?.endSavingLease() }
    }
  }

  private func endSavingLease() {
    guard savingLease != .invalid else { return }
    UIApplication.shared.endBackgroundTask(savingLease)
    savingLease = .invalid
  }

  private static func authorized(for type: AVMediaType) async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: type) {
    case .authorized: return true
    case .notDetermined: return await AVCaptureDevice.requestAccess(for: type)
    default: return false
    }
  }

  private static func angle(_ orientation: UIDeviceOrientation) -> CGFloat? {
    switch orientation {
    case .portrait: return 90
    case .portraitUpsideDown: return 270
    case .landscapeLeft: return 0
    case .landscapeRight: return 180
    default: return nil
    }
  }
}

/// Session mutations are on sessionQueue; detector/tracker are confined to inferenceQueue.
/// A lock protects the tiny cross-queue admission state, and LiveFrameGate bounds work to 1.
private final class LiveCameraService: NSObject, @unchecked Sendable,
  AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureFileOutputRecordingDelegate
{
  enum Event: Sendable {
    case ready(Bool)
    case liveAvailability(Bool, String)
    case rotation(CGFloat)
    case frame(LiveSnapshot)
    case started
    case finished(URL)
    case failure(String)
    case interrupted(String)
    case message(String)
  }
  let session = AVCaptureSession()
  private let sessionQueue = DispatchQueue(label: "vantage.camera.session")
  private let sampleQueue = DispatchQueue(label: "vantage.camera.samples")
  private let inferenceQueue = DispatchQueue(label: "vantage.camera.inference", qos: .userInitiated)
  private let movie = AVCaptureMovieFileOutput()
  private let frames = AVCaptureVideoDataOutput()
  private let gate = LiveFrameGate(maximumFramesPerSecond: 10)
  private let lock = NSLock()
  private var accepting = false
  private var liveEnabled = true
  private var generation = 0
  private var detector: Detector?
  private var tracker: BallTracker?
  private var origin: Double?
  private var inferredFrames = 0
  private var recordingURL: URL?
  private var closeAfterSaving = false
  private var configured = false
  private var observers: [NSObjectProtocol] = []
  private let send: @Sendable (Event) -> Void

  init(send: @escaping @Sendable (Event) -> Void) {
    self.send = send
    super.init()
    observers.append(
      NotificationCenter.default.addObserver(
        forName: AVCaptureSession.wasInterruptedNotification,
        object: session, queue: nil
      ) { [weak self] _ in
        self?.send(
          .interrupted("Camera interrupted. Any completed recording will be kept for analysis."))
        self?.stop(closeSession: true)
      })
    observers.append(
      NotificationCenter.default.addObserver(
        forName: AVCaptureSession.runtimeErrorNotification,
        object: session, queue: nil
      ) { [weak self] notification in
        let error = notification.userInfo?[AVCaptureSessionErrorKey] as? Error
        self?.send(.interrupted(error?.localizedDescription ?? "Camera interrupted."))
        self?.stop(closeSession: true)
      })
    observers.append(
      NotificationCenter.default.addObserver(
        forName: ProcessInfo.thermalStateDidChangeNotification,
        object: nil, queue: nil
      ) { [weak self] _ in
        if ProcessInfo.processInfo.thermalState == .serious
          || ProcessInfo.processInfo.thermalState == .critical
        {
          self?.send(
            .message("Live inference paused due to heat. Full video recording is prioritized."))
        }
      })
  }

  func configure(audio: Bool, rotation: CGFloat) {
    inferenceQueue.async { [weak self] in
      guard let self else { return }
      do {
        guard let url = Bundle.main.url(forResource: "VantageDetector", withExtension: "mlmodelc")
        else {
          throw AnalysisError.message("Live detector is missing; you can still record video.")
        }
        // A prediction already in flight may finish after the app becomes inactive.
        // CPU/software rendering avoids a background GPU request during movie finalization.
        self.detector = try Detector(url: url, backgroundSafe: true)
        self.send(
          .liveAvailability(
            true, "Live samples are estimates. Complete analysis runs after saving."))
      } catch { self.send(.liveAvailability(false, error.localizedDescription)) }
    }
    sessionQueue.async { [weak self] in
      guard let self, !self.configured else { return }
      do {
        self.session.beginConfiguration()
        do {
          self.session.sessionPreset = .hd1280x720
          // Periodic fragments improve recovery odds after termination; an interrupted
          // movie still isn't published as complete without a ready marker.
          self.movie.movieFragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)
          self.movie.minFreeDiskSpaceLimit = VideoInput.minimumFreeBytes
          guard
            let camera = AVCaptureDevice.default(
              .builtInWideAngleCamera, for: .video, position: .back)
          else {
            throw AnalysisError.message(
              "No rear camera is available. Live recording needs a physical iPhone.")
          }
          let input = try AVCaptureDeviceInput(device: camera)
          guard self.session.canAddInput(input) else {
            throw AnalysisError.message("Cannot add the camera.")
          }
          self.session.addInput(input)
          var audioAdded = false
          if audio, let microphone = AVCaptureDevice.default(for: .audio),
            let microphoneInput = try? AVCaptureDeviceInput(device: microphone),
            self.session.canAddInput(microphoneInput)
          {
            self.session.addInput(microphoneInput)
            audioAdded = true
          }
          self.frames.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
          ]
          self.frames.alwaysDiscardsLateVideoFrames = true
          self.frames.setSampleBufferDelegate(self, queue: self.sampleQueue)
          guard self.session.canAddOutput(self.movie) else {
            throw AnalysisError.message("This device cannot record video.")
          }
          self.session.addOutput(self.movie)
          guard self.session.canAddOutput(self.frames) else {
            throw AnalysisError.message("This device cannot combine recording with live detection.")
          }
          self.session.addOutput(self.frames)
          self.applyRotation(rotation)
          self.session.commitConfiguration()
          self.configured = true
          self.setAccepting(true)
          self.session.startRunning()
          self.send(.ready(audioAdded))
        } catch {
          self.session.commitConfiguration()
          throw error
        }
      } catch { self.send(.failure(error.localizedDescription)) }
    }
  }

  func updateRotation(_ angle: CGFloat) {
    sessionQueue.async { [weak self] in
      guard let self, self.recordingURL == nil, self.configured else { return }
      self.setAccepting(false)
      self.applyRotation(angle)
      self.inferenceQueue.async {
        self.tracker = nil
        self.origin = nil
      }
      self.setAccepting(true)
    }
  }

  private func applyRotation(_ requested: CGFloat) {
    let connections = [movie.connection(with: .video), frames.connection(with: .video)].compactMap {
      $0
    }
    let angle: CGFloat =
      connections.allSatisfy({ $0.isVideoRotationAngleSupported(requested) }) ? requested : 0
    for connection in connections { connection.videoRotationAngle = angle }
    send(.rotation(angle))
  }

  func setLiveEnabled(_ value: Bool) {
    lock.lock()
    liveEnabled = value
    generation += 1
    lock.unlock()
  }

  private func setAccepting(_ value: Bool) {
    lock.lock()
    accepting = value
    generation += 1
    lock.unlock()
  }

  func record() {
    sessionQueue.async { [weak self] in
      guard let self, self.configured, self.session.isRunning, self.recordingURL == nil else {
        self?.send(.failure("Camera isn't ready. Close and reopen the recorder."))
        return
      }
      do {
        let capacity = try? URL.documentsDirectory.resourceValues(forKeys: [
          .volumeAvailableCapacityForImportantUsageKey
        ]).volumeAvailableCapacityForImportantUsage
        try VideoInput.checkSpace(requiredBytes: 1, availableBytes: capacity)
        let folder = URL.documentsDirectory.appending(path: "Captures", directoryHint: .isDirectory)
          .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
          at: folder, withIntermediateDirectories: true,
          attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let url = folder.appending(path: "recording.mov")
        self.recordingURL = url
        self.movie.startRecording(to: url, recordingDelegate: self)
      } catch { self.send(.failure(error.localizedDescription)) }
    }
  }

  func stop(closeSession: Bool) {
    if closeSession { setAccepting(false) }
    sessionQueue.async { [weak self] in
      guard let self else { return }
      self.closeAfterSaving = self.closeAfterSaving || closeSession
      if self.recordingURL != nil {
        self.movie.stopRecording()
      } else if closeSession {
        self.session.stopRunning()
      }
    }
  }

  func fileOutput(
    _ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL,
    from connections: [AVCaptureConnection]
  ) {
    // Permit the recorder to finalize this file if the screen locks mid-take.
    try? FileManager.default.setAttributes(
      [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
      ofItemAtPath: fileURL.path)
    send(.started)
  }

  func fileOutput(
    _ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
    from connections: [AVCaptureConnection], error: Error?
  ) {
    sessionQueue.async { [weak self] in
      guard let self else { return }
      self.recordingURL = nil
      if self.closeAfterSaving { self.session.stopRunning() }
      let completed =
        error == nil
        || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
      guard completed else {
        self.send(
          .failure(
            "Recording stopped: \(error!.localizedDescription) Any partial file is kept in Captures."
          ))
        return
      }
      do {
        try FileManager.default.setAttributes(
          [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
          ofItemAtPath: outputFileURL.path)
        try Data().write(
          to: outputFileURL.deletingLastPathComponent().appending(path: "ready"),
          options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        self.send(.finished(outputFileURL))
      } catch {
        self.send(
          .failure("Recording saved, but could not mark it ready: \(error.localizedDescription)"))
      }
    }
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    lock.lock()
    let enabled = accepting && liveEnabled
    let token = generation
    lock.unlock()
    guard enabled, ProcessInfo.processInfo.thermalState != .serious,
      ProcessInfo.processInfo.thermalState != .critical,
      let buffer = CMSampleBufferGetImageBuffer(sampleBuffer)
    else { return }
    let sourceTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
    guard gate.admit(time: sourceTime) else { return }
    let capturedAt = Date.now
    let retained = RetainedCameraBuffer(value: buffer)
    inferenceQueue.async { [weak self] in
      guard let self else { return }
      defer { self.gate.finish() }
      guard let detector = self.detector else { return }
      do {
        let snapshot: LiveSnapshot = try autoreleasepool {
          let image = CIImage(cvPixelBuffer: retained.value)
          if self.origin == nil { self.origin = sourceTime }
          let time = sourceTime - self.origin!
          let start = CFAbsoluteTimeGetCurrent()
          let detections = try detector.detect(image)
          let frame = FrameDetections(
            timeSeconds: time, width: image.extent.width, height: image.extent.height,
            inferenceMilliseconds: (CFAbsoluteTimeGetCurrent() - start) * 1000,
            detections: detections)
          if self.tracker == nil {
            self.tracker = BallTracker(width: frame.width, height: frame.height)
          }
          let ball = try self.tracker?.select(frame.balls, at: time)
          self.inferredFrames += 1
          return LiveSnapshot(
            frame: frame, ball: ball, counts: self.gate.counts, capturedAt: capturedAt)
        }
        self.lock.lock()
        let current = self.accepting && self.liveEnabled && self.generation == token
        self.lock.unlock()
        if current { self.send(.frame(snapshot)) }
      } catch {
        self.setLiveEnabled(false)
        self.send(
          .liveAvailability(
            false, "Live detection paused: \(error.localizedDescription) Recording is independent.")
        )
      }
    }
  }

  deinit {
    for observer in observers { NotificationCenter.default.removeObserver(observer) }
  }
}

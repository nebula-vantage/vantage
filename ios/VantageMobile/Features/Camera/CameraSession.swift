import AVFoundation
import Combine
import CoreImage
import Observation
import UIKit
import VantageKit

struct CameraTake: Identifiable, Sendable {
    var id: URL { url }
    let url: URL
    let startedAt: Date
}

/// The built-in rear camera's native landscape has the Home indicator on the right.
@MainActor
func cameraAngle(in scene: UIWindowScene?) -> CGFloat {
    let orientation: UIInterfaceOrientation?
    if #available(iOS 26, *) { orientation = scene?.effectiveGeometry.interfaceOrientation }
    else { orientation = scene?.interfaceOrientation }
    switch orientation {
    case .landscapeRight: return 0
    case .landscapeLeft: return 180
    case .portraitUpsideDown: return 270
    default: return 90
    }
}

@MainActor @Observable
final class CameraSession {
    enum Phase: Equatable {
        case opening, ready, starting, recording, finishing, review, unavailable, permissionDenied, interrupted
    }

    private(set) var phase = Phase.opening
    private(set) var take: CameraTake?
    private(set) var started: CFTimeInterval?
    private(set) var hasAudio = false
    private(set) var trackingAvailable = Bundle.main.url(forResource: "VantageDetector", withExtension: "mlmodelc") != nil
    private(set) var tracking = true
    private(set) var message: String?
    @ObservationIgnored var readPreviewAngle: (() -> CGFloat)?
    @ObservationIgnored var unmountPreview: (() -> Void)?
    @ObservationIgnored let detections = PassthroughSubject<[LiveBox], Never>()
    // swiftlint:disable:next implicitly_unwrapped_optional - set first thing in init; its callback captures self
    @ObservationIgnored private var worker: CaptureWorker!
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var backgrounded = false
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func connectPreview(_ layer: AVCaptureVideoPreviewLayer, didConnect: @escaping @MainActor @Sendable () -> Void) -> () -> Void {
        worker.connectPreview(layer, didConnect: didConnect)
    }
    func updatePreviewAngle(_ angle: CGFloat) { worker.trackingAngle.value = angle }
    var inTake: Bool { [.starting, .recording, .finishing].contains(phase) }

    init() {
        worker = CaptureWorker { [weak self] event in
            DispatchQueue.main.async { self?.receive(event) }
        }
    }

    func open() async {
        visible = true
        message = nil
        if take != nil || inTake { return }
        phase = .opening
        #if targetEnvironment(simulator)
        phase = .unavailable
        message = "Open Vantage on an iPhone to record a match."
        #else
        guard await Self.authorize(.video) else {
            if visible { phase = .permissionDenied }
            return
        }
        let audio = await Self.authorize(.audio)
        guard visible, !Task.isCancelled else { return }
        worker.prepare(audio: audio, tracking: tracking && trackingAvailable, running: !backgrounded)
        #endif
    }

    private static func authorize(_ type: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: type)
        default: return false
        }
    }

    func leave() {
        visible = false
        // SwiftUI can call onDisappear before dismantleUIView. Stop layout and detection
        // updates from reading the preview connection once session shutdown has been queued.
        unmountPreview?()
        unmountPreview = nil
        worker.suspend()
    }

    func setBackgrounded(_ isBackgrounded: Bool) {
        backgrounded = isBackgrounded
        guard visible else { return }
        if isBackgrounded {
            if inTake { phase = .finishing }
            detections.send([])
            worker.suspend()
        } else if phase == .ready || phase == .interrupted || phase == .opening {
            worker.resume()
        }
    }

    func toggleTracking() {
        guard trackingAvailable else { return }
        tracking.toggle()
        UsageReporter.shared.track("live_overlay_toggled", props: ["shown": tracking ? "yes" : "no"])
        if !tracking { detections.send([]) }
        worker.setTracking(tracking)
    }

    func shutter() {
        switch phase {
        case .ready where !backgrounded:
            phase = .starting
            message = nil
            UIApplication.shared.isIdleTimerDisabled = true
            backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Finish match recording") { [weak self] in
                self?.worker.suspend()
                self?.endBackgroundTask()
            }
            worker.record(angle: readPreviewAngle?() ?? 90)
        case .recording:
            phase = .finishing
            worker.stopTake()
        default: break
        }
    }

    func discardTake() async {
        guard let take else { return }
        do {
            try FileManager.default.removeItem(at: take.url)
        } catch {
            message = "The recording couldn't be deleted. Try again."
            return
        }
        UsageReporter.shared.track("recording_discarded")
        self.take = nil
        await open()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func receive(_ event: CaptureWorker.Event) {
        switch event {
        case .ready(let audio):
            guard visible, !backgrounded, !inTake, take == nil else { return }
            hasAudio = audio
            phase = .ready
        case .interrupted:
            detections.send([])
            if take == nil, visible { phase = inTake ? .finishing : .interrupted }
        case .unavailable(let reason):
            if visible, take == nil { phase = .unavailable; message = reason }
        case .started(let time):
            started = time
            UsageReporter.shared.track("recording_started")
            if phase == .starting { phase = .recording }
        case .finished(let result, let reason):
            started = nil
            UIApplication.shared.isIdleTimerDisabled = false
            endBackgroundTask()
            guard visible else { return }
            message = reason
            take = result
            phase = result != nil ? .review : .interrupted
            if result == nil, !backgrounded { worker.resume() }
        case .boxes(let boxes):
            if visible, !backgrounded, tracking, trackingAvailable, phase == .ready || phase == .recording {
                detections.send(boxes)
            }
        case .trackingUnavailable:
            trackingAvailable = false
            detections.send([])
            worker.setTracking(false)
        }
    }
}

/// Normalized top-left coordinates in the unrotated camera buffer, as expected by the preview layer.
struct LiveBox: Sendable {
    var rect: CGRect
    var isBall: Bool
}

/// Owns all session mutations on a serial queue. Inference has its own queue with late frames
/// dropped; a slow model never blocks the movie-file output or changes its orientation/crop.
private final class CaptureWorker: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case ready(Bool), interrupted, unavailable(String), started(CFTimeInterval)
        case finished(CameraTake?, String?), boxes([LiveBox]), trackingUnavailable
    }

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "vantage.capture.session", qos: .userInitiated)
    private let movie = AVCaptureMovieFileOutput()
    private let frames = AVCaptureVideoDataOutput()
    private let trackingQueue = DispatchQueue(label: "vantage.capture.inference", qos: .utility)
    private let tracker: LiveDetector
    var trackingAngle: LockedAngle { tracker.currentRotation }
    private let notify: @Sendable (Event) -> Void
    private var observers: [NSObjectProtocol] = []
    private var configured = false
    private var hasAudio = false
    private var wantsSession = false
    private var taking: CameraTake?
    private var stopRequested = false
    private var startConfirmed = false

    init(notify: @escaping @Sendable (Event) -> Void) {
        self.notify = notify
        tracker = LiveDetector(notify: notify)
        super.init()
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                queue.async { self.notify(.interrupted); self.requestStop() }
            },
            center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
                guard let self else { return }
                queue.async { self.startSessionIfWanted() }
            },
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] note in
                guard let self else { return }
                let code = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.code
                queue.async {
                    if code == AVError.Code.mediaServicesWereReset.rawValue, self.wantsSession, self.taking == nil {
                        self.startSessionIfWanted()
                    } else if self.taking != nil {
                        self.notify(.interrupted)
                        self.requestStop()
                    } else {
                        self.notify(.unavailable("The camera stopped. Close and reopen Camera to try again."))
                    }
                }
            },
        ]
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    /// Bind and unbind the standalone preview layer on the same queue as configuration and
    /// start/stopRunning. Either setter can synchronously change the capture graph.
    func connectPreview(_ layer: AVCaptureVideoPreviewLayer, didConnect: @escaping @MainActor @Sendable () -> Void) -> () -> Void {
        queue.async {
            layer.session = self.session
            DispatchQueue.main.async(execute: didConnect)
        }
        return { [queue] in
            queue.async { layer.session = nil }
        }
    }

    func prepare(audio: Bool, tracking: Bool, running: Bool) {
        queue.async {
            self.wantsSession = running
            if !self.configured { self.configure(audio: audio) }
            self.setTrackingOnQueue(tracking)
            self.startSessionIfWanted()
        }
    }

    private func configure(audio: Bool) {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
        guard session.canAddInput(input) else { return }
        session.addInput(input)
        if audio, let mic = AVCaptureDevice.default(for: .audio),
           let micInput = try? AVCaptureDeviceInput(device: mic), session.canAddInput(micInput) {
            session.addInput(micInput)
            hasAudio = true
        }
        guard session.canAddOutput(movie) else {
            session.inputs.forEach { session.removeInput($0) }
            return
        }
        session.addOutput(movie)
        // Stabilization may crop the movie differently from the preview; this mode is for a fixed mount.
        if let connection = movie.connection(with: .video), connection.isVideoStabilizationSupported {
            connection.preferredVideoStabilizationMode = .off
        }
        if session.canAddOutput(frames) {
            frames.alwaysDiscardsLateVideoFrames = true
            session.addOutput(frames)
            frames.setSampleBufferDelegate(tracker, queue: trackingQueue)
            if let connection = frames.connection(with: .video), connection.isVideoRotationAngleSupported(0) {
                connection.videoRotationAngle = 0
            }
            if let connection = frames.connection(with: .video), connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .off
            }
        } else { notify(.trackingUnavailable) }
        configured = true
    }

    private func startSessionIfWanted() {
        guard wantsSession, taking == nil else { return }
        guard configured else { notify(.unavailable("This device couldn't open the rear camera.")); return }
        if !session.isRunning && !session.isInterrupted { session.startRunning() }
        if session.isRunning && !session.isInterrupted { notify(.ready(hasAudio)) }
        else { notify(.interrupted) }
    }

    func setTracking(_ on: Bool) { queue.async { self.setTrackingOnQueue(on) } }

    private func setTrackingOnQueue(_ on: Bool) {
        // A stable capture graph. Enable/disable inference without replacing the output delegate.
        tracker.enabled.value = on
    }

    func resume() { queue.async { self.wantsSession = true; self.startSessionIfWanted() } }

    func suspend() {
        queue.async {
            self.wantsSession = false
            if self.taking != nil { self.requestStop() }
            else if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func record(angle: CGFloat) {
        queue.async {
            guard self.wantsSession, self.session.isRunning, !self.session.isInterrupted,
                  self.taking == nil, let connection = self.movie.connection(with: .video),
                  connection.isVideoRotationAngleSupported(angle) else {
                self.notify(.finished(nil, "The camera isn't ready to record. Try again."))
                return
            }
            do {
                let folder = URL.documentsDirectory.appending(path: "Recordings", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let now = Date()
                let stamp = now.formatted(.iso8601.year().month().day().dateSeparator(.dash)
                    .time(includingFractionalSeconds: false).timeSeparator(.omitted))
                let name = "Match-\(stamp)-\(UUID().uuidString.prefix(6)).mov"
                let url = folder.appending(path: name)
                // Set the movie transform once. Preview rotation never touches this connection.
                connection.videoRotationAngle = angle
                self.taking = CameraTake(url: url, startedAt: now)
                self.stopRequested = false
                self.startConfirmed = false
                self.movie.startRecording(to: url, recordingDelegate: self)
            } catch {
                self.notify(.finished(nil, "The recording couldn't be saved. Check your available storage."))
            }
        }
    }

    func stopTake() { queue.async { self.requestStop() } }

    private func requestStop() {
        stopRequested = true
        if startConfirmed, movie.isRecording { movie.stopRecording() }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        let time = CACurrentMediaTime()
        queue.async {
            guard self.taking?.url == fileURL else { return }
            self.startConfirmed = true
            self.notify(.started(time))
            if self.stopRequested { self.requestStop() }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo fileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        let completed = error == nil || ((error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true)
        queue.async {
            guard let take = self.taking, take.url == fileURL else { return }
            self.taking = nil
            if completed {
                self.wantsSession = false
                if self.session.isRunning { self.session.stopRunning() }
                self.notify(.finished(take, error == nil ? nil : "Recording stopped early. Review the saved video before continuing."))
            } else {
                try? FileManager.default.removeItem(at: fileURL)
                if !self.wantsSession, self.session.isRunning { self.session.stopRunning() }
                self.notify(.finished(nil, "The video couldn't be saved. Check your storage and try again."))
            }
        }
    }
}

private final class LiveDetector: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let notify: @Sendable (CaptureWorker.Event) -> Void
    private var detector: Detector?
    private var failed = false
    private var last = -Double.infinity

    init(notify: @escaping @Sendable (CaptureWorker.Event) -> Void) { self.notify = notify }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        let setting = enabled.snapshot
        guard setting.on, !failed, now - last >= 0.20, let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
        last = now
        do {
            if detector == nil {
                guard let model = Bundle.main.url(forResource: "VantageDetector", withExtension: "mlmodelc") else {
                    throw AnalysisError.message("No tracking model")
                }
                detector = try Detector(url: model)
            }
            let image = CIImage(cvPixelBuffer: buffer)
            let width = image.extent.width, height = image.extent.height
            // Don't feed sideways players to the model in portrait. Bring oriented detections back
            // to raw buffer space for the preview layer. Device orientation is sampled on main.
            let rotation = currentRotation.value
            let orientation: CGImagePropertyOrientation = switch rotation {
            case 90: .right
            case 180: .down
            case 270: .left
            default: .up
            }
            let rotated = image.oriented(orientation)
            let w = rotation == 90 || rotation == 270 ? height : width
            let h = rotation == 90 || rotation == 270 ? width : height
            let boxes: [LiveBox] = try (detector?.detect(rotated) ?? []).compactMap { detection in
                guard detection.classID == DetectionClass.ball || detection.classID == DetectionClass.player else { return nil }
                let r = detection.rect
                let x = r.minX / w, y = r.minY / h, bw = r.width / w, bh = r.height / h
                let rect: CGRect = switch rotation {
                case 90: CGRect(x: y, y: 1 - x - bw, width: bh, height: bw)
                case 180: CGRect(x: 1 - x - bw, y: 1 - y - bh, width: bw, height: bh)
                case 270: CGRect(x: 1 - y - bh, y: x, width: bh, height: bw)
                default: CGRect(x: x, y: y, width: bw, height: bh)
                }
                return LiveBox(rect: rect, isBall: detection.classID == DetectionClass.ball)
            }
            if enabled.snapshot.revision == setting.revision, CACurrentMediaTime() - now < 0.6 {
                notify(.boxes(boxes))
            }
        } catch {
            failed = true
            notify(.trackingUnavailable)
        }
    }

    let currentRotation = LockedAngle()
    let enabled = TrackingSwitch()
}

private final class TrackingSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var setting = (on: false, revision: 0)
    var snapshot: (on: Bool, revision: Int) { lock.withLock { setting } }
    var value: Bool {
        get { snapshot.on }
        set { lock.withLock { if setting.on != newValue { setting = (newValue, setting.revision &+ 1) } } }
    }
}

/// The main-thread preview writes the interface angle; the inference queue only reads it.
private final class LockedAngle: @unchecked Sendable {
    private let lock = NSLock()
    private var angle: CGFloat = 90
    var value: CGFloat {
        get { lock.withLock { angle } }
        set { lock.withLock { angle = newValue } }
    }
}

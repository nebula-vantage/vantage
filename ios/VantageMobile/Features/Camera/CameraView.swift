import AVKit
import Combine
import SwiftUI

struct CameraView: View {
    let onUse: (CameraTake) -> Void
    @State private var camera = CameraSession()
    @State private var grid = false
    @State private var confirmingRetake = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            VStack(spacing: 8) {
                header
                if let take = camera.take {
                    layout(wide) { TakePlayer(url: take.url).id(take.id) } controls: { review(take, wide: wide) }
                } else {
                    layout(wide) { finder } controls: { captureControls(wide: wide) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onAppear { UsageReporter.shared.track("recording_opened") }
        .task { await camera.open() }
        .onDisappear { camera.leave() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            camera.setBackgrounded(phase == .background)
            if phase == .active, camera.phase == .permissionDenied { Task { await camera.open() } }
        }
        .confirmationDialog("Delete this take and start over?", isPresented: $confirmingRetake, titleVisibility: .visible) {
            Button("Delete and retake", role: .destructive) { Task { await camera.discardTake() } }
        }
    }

    private func layout<Finder: View, Controls: View>(_ wide: Bool, @ViewBuilder picture: () -> Finder,
                                                      @ViewBuilder controls: () -> Controls) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 10))
        return layout {
            picture().frame(maxWidth: .infinity, maxHeight: .infinity).layoutPriority(1)
            controls().frame(width: wide ? 128 : nil)
        }
    }

    private var header: some View {
        ZStack {
            if camera.take != nil {
                Text("Review take").font(.headline)
            } else {
                TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                    let seconds = Int(camera.started.map { max(0, CACurrentMediaTime() - $0) } ?? 0)
                    Text(String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60))
                        .font(.system(.callout, design: .monospaced).weight(.semibold))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(camera.inTake ? Color(red: 0.74, green: 0.12, blue: 0.20) : .clear, in: .rect(cornerRadius: 6))
                        .accessibilityLabel("Recording time")
                        .accessibilityValue(Format.duration(Double(seconds)))
                }
            }
            HStack {
                if !camera.inTake {
                    Button { dismiss() } label: {
                        // The whole 44 pt square takes the tap, not just the glyph.
                        Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(camera.take == nil ? "Close camera" : "Close and keep take in Files")
                } else {
                    Text("VIDEO").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
                if camera.take == nil {
                    Button { grid.toggle() } label: {
                        Image(systemName: "grid").frame(width: 44, height: 44)
                            .foregroundStyle(grid ? Theme.Colors.positiveOnDark : .white)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Composition grid")
                    .accessibilityAddTraits(grid ? [.isSelected] : [])
                }
            }
        }
        .frame(height: 44)
    }

    private var finder: some View {
        CameraPreview(camera: camera, grid: grid)
            .background(Color(white: 0.04))
            .clipShape(.rect(cornerRadius: 8))
            .overlay {
                if let text = finderMessage {
                    VStack(spacing: 10) {
                        if camera.phase == .opening || camera.phase == .finishing {
                            ProgressView().tint(.white)
                        }
                        Text(text).font(.callout).multilineTextAlignment(.center)
                        if camera.phase == .permissionDenied {
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(16)
                    .background(.black.opacity(0.84), in: .rect(cornerRadius: 12))
                    .padding(8)
                }
            }
    }

    private var finderMessage: String? {
        switch camera.phase {
        case .opening: return "Opening camera…"
        case .permissionDenied: return "Allow camera access in Settings to record a match."
        case .interrupted: return camera.message ?? "Camera temporarily unavailable."
        case .unavailable: return camera.message ?? "The camera is unavailable."
        case .finishing: return "Saving recording…"
        default: return camera.message
        }
    }

    private func captureControls(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            Button { camera.toggleTracking() } label: {
                VStack(spacing: 3) {
                    Image(systemName: "viewfinder")
                        .foregroundStyle(camera.tracking && camera.trackingAvailable ? Theme.Colors.positiveOnDark : .secondary)
                    Text(camera.trackingAvailable ? (camera.tracking ? "Tracking on" : "Tracking off") : "Tracking unavailable")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(2)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(.white.opacity(0.1), in: .rect(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .disabled(!camera.trackingAvailable || (camera.phase != .ready && camera.phase != .recording))
            .accessibilityLabel("Live tracking")
            .accessibilityValue(camera.trackingAvailable ? (camera.tracking ? "On" : "Off") : "Unavailable")
            shutter
                .padding(.horizontal, wide ? 0 : 10)
            VStack(spacing: 3) {
                Image(systemName: camera.hasAudio ? "mic" : "mic.slash")
                    .accessibilityHidden(true)
                Text(camera.hasAudio ? "Sound on" : "No sound").font(.caption2)
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 32)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var shutter: some View {
        Button(action: camera.shutter) {
            VStack(spacing: 5) {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 3).frame(width: 70, height: 70)
                    RoundedRectangle(cornerRadius: camera.inTake ? 6 : 30)
                        .fill(Color(red: 1, green: 0.25, blue: 0.32))
                        .frame(width: camera.inTake ? 28 : 58, height: camera.inTake ? 28 : 58)
                }
                Text(camera.inTake ? "Stop" : "Record").font(.system(.caption, design: .monospaced))
            }
        }
        .buttonStyle(.plain)
        .disabled(camera.phase != .ready && camera.phase != .recording)
        .opacity(camera.phase == .ready || camera.inTake ? 1 : 0.4)
        .accessibilityLabel(camera.inTake ? "Stop recording" : "Record")
        .accessibilityIdentifier("camera-shutter")
    }

    private func review(_ take: CameraTake, wide: Bool) -> some View {
        VStack(spacing: 8) {
            if let message = camera.message {
                Text(message).font(.caption2).multilineTextAlignment(.center)
            }
            let layout = wide ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button("Retake", systemImage: "arrow.counterclockwise") { confirmingRetake = true }
                    .buttonStyle(.bordered)
                ShareLink(item: take.url) {
                    Image(systemName: "square.and.arrow.up").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                    .accessibilityLabel("Share recording")
                Button("Use Video") { onUse(take) }
                    .buttonStyle(.borderedProminent)
                    .tint(.white)
                    .foregroundStyle(.black)
            }
            .controlSize(.large)
        }
    }
}

private struct TakePlayer: View {
    let url: URL
    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .background(.black)
            .task { player = AVPlayer(url: url) }
            .onDisappear { player?.pause() }
    }
}

struct CameraPreview: UIViewRepresentable {
    let camera: CameraSession
    let grid: Bool

    func makeUIView(context: Context) -> PreviewSurface {
        let view = PreviewSurface(camera: camera)
        view.angleChanged = { [weak camera] in camera?.updatePreviewAngle($0) }
        camera.readPreviewAngle = { [weak view] in cameraAngle(in: view?.window?.windowScene) }
        view.subscription = camera.detections.sink { [weak view] in view?.setBoxes($0) }
        context.coordinator.observe(view)
        return view
    }

    func updateUIView(_ view: PreviewSurface, context: Context) {
        view.gridEnabled = grid
        // The preview connection can arrive after the first layout, when capture is configured.
        view.setNeedsLayout()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ view: PreviewSurface, coordinator: Coordinator) {
        coordinator.stopObserving()
        view.dismantle()
    }

    @MainActor final class Coordinator {
        private var observation: AnyCancellable?
        func observe(_ view: PreviewSurface) {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            observation = NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)
                .receive(on: DispatchQueue.main)
                .sink { [weak view] _ in view?.setNeedsLayout() }
        }

        func stopObserving() {
            guard observation != nil else { return }
            observation = nil
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
    }
}

/// The UIKit layer owns its bounds; detection updates only change a path, not SwiftUI layout.
final class PreviewSurface: UIView {
    private let preview: AVCaptureVideoPreviewLayer
    private var disconnect: (() -> Void)?
    var subscription: AnyCancellable?
    var angleChanged: ((CGFloat) -> Void)?
    var gridEnabled = false { didSet { if oldValue != gridEnabled { draw() } } }
    private let boxesLayer = CAShapeLayer()
    private let ballsLayer = CAShapeLayer()
    private let gridLayer = CAShapeLayer()
    private var boxes: [LiveBox] = []
    private var expiration: Task<Void, Never>?

    init(camera: CameraSession, preview: AVCaptureVideoPreviewLayer = AVCaptureVideoPreviewLayer()) {
        self.preview = preview
        super.init(frame: .zero)
        preview.videoGravity = .resizeAspect
        for overlay in [gridLayer, boxesLayer, ballsLayer] {
            overlay.fillColor = UIColor.clear.cgColor
            layer.addSublayer(overlay)
        }
        gridLayer.strokeColor = UIColor.white.withAlphaComponent(0.5).cgColor
        gridLayer.lineWidth = 1 / max(1, traitCollection.displayScale)
        boxesLayer.strokeColor = UIColor(red: 0.54, green: 1, blue: 0.81, alpha: 1).cgColor
        ballsLayer.strokeColor = UIColor(red: 0.89, green: 1, blue: 0.52, alpha: 1).cgColor
        boxesLayer.lineWidth = 1.5
        ballsLayer.lineWidth = 2
        isAccessibilityElement = false
        disconnect = camera.connectPreview(preview) { [weak self] in
            // Dismissal can finish while the capture queue is still opening the session.
            guard let self, disconnect != nil else { return }
            layer.insertSublayer(preview, at: 0)
            setNeedsLayout()
        }
        camera.unmountPreview = { [weak self] in self?.dismantle() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard preview.superlayer != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        preview.frame = bounds
        CATransaction.commit()
        let angle = cameraAngle(in: window?.windowScene)
        if let connection = preview.connection, connection.isVideoRotationAngleSupported(angle), connection.videoRotationAngle != angle {
            connection.videoRotationAngle = angle
        }
        angleChanged?(angle)
        draw()
    }

    func dismantle() {
        subscription = nil
        expiration?.cancel()
        preview.removeFromSuperlayer()
        disconnect?()
        disconnect = nil
    }

    func setBoxes(_ boxes: [LiveBox]) {
        self.boxes = boxes
        draw()
        expiration?.cancel()
        guard !boxes.isEmpty else { return }
        expiration = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            self?.setBoxes([])
        }
    }

    private func draw() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard preview.superlayer != nil, preview.connection != nil else {
            for overlay in [boxesLayer, ballsLayer, gridLayer] { overlay.path = nil }
            return
        }
        for overlay in [boxesLayer, ballsLayer, gridLayer] { overlay.frame = bounds }
        let world = preview.layerRectConverted(fromMetadataOutputRect: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !world.isEmpty, world.width.isFinite, world.height.isFinite else { return }
        let players = CGMutablePath(), balls = CGMutablePath(), grid = CGMutablePath()
        for box in boxes {
            let rect = preview.layerRectConverted(fromMetadataOutputRect: box.rect).intersection(world)
            guard !rect.isEmpty else { continue }
            if box.isBall {
                let circle = CGRect(x: rect.midX - 5, y: rect.midY - 5, width: 10, height: 10)
                balls.addEllipse(in: circle)
            } else { players.addRoundedRect(in: rect, cornerWidth: 3, cornerHeight: 3) }
        }
        if gridEnabled {
            for i in 1...2 {
                let x = world.minX + world.width * CGFloat(i) / 3
                let y = world.minY + world.height * CGFloat(i) / 3
                grid.move(to: CGPoint(x: x, y: world.minY)); grid.addLine(to: CGPoint(x: x, y: world.maxY))
                grid.move(to: CGPoint(x: world.minX, y: y)); grid.addLine(to: CGPoint(x: world.maxX, y: y))
            }
        }
        ballsLayer.path = balls; boxesLayer.path = players; gridLayer.path = grid
    }
}

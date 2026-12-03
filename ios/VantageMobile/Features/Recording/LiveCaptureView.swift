import AVFoundation
import SwiftUI
import VantageKit

struct LiveCaptureView: View {
  let importer: RunImporter
  @State private var camera = LiveCaptureController()
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack {
      GeometryReader { geometry in
        if geometry.size.width > geometry.size.height {
          HStack(spacing: 16) {
            preview
            ScrollView { controls }.frame(width: min(340, geometry.size.width * 0.4))
          }
        } else {
          VStack(spacing: 16) {
            preview
            ScrollView { controls }.frame(maxHeight: 360)
          }
        }
      }
      .padding()
      .navigationTitle("Record")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { dismiss() }.disabled(camera.isBusy)
        }
      }
      .interactiveDismissDisabled(camera.isBusy)
      .task {
        camera.onRecordingReady = { url in
          importer.startRecordedVideo(url)
          dismiss()
        }
        await camera.open()
      }
      .onReceive(
        NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)
      ) { _ in
        camera.orientationChanged()
      }
      .onChange(of: scenePhase) { _, phase in
        if phase == .background || (phase == .inactive && camera.isBusy) {
          camera.sceneBecameInactive()
        }
      }
      .onDisappear { camera.close() }
    }
  }

  private var preview: some View {
    ZStack {
      // Don't attach an unauthorized/unconfigured session to a preview layer. In
      // Simulator that can emit spurious runtime errors which hide our useful message.
      if camera.state == .ready || camera.state == .recording || camera.state == .finishing {
        CameraPreview(session: camera.session, rotation: camera.rotation)
      } else {
        Color.black
      }
      TimelineView(.periodic(from: .now, by: 0.2)) { context in
        // Never leave a stale detection painted over a moving camera preview.
        if let snapshot = camera.snapshot,
          context.date.timeIntervalSince(snapshot.capturedAt) < 0.6
        {
          LiveBoxes(snapshot: snapshot)
        }
      }
    }
    .background(.black)
    .clipShape(RoundedRectangle(cornerRadius: 16))
    .accessibilityLabel("Rear camera preview with experimental detection overlay")
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var liveFeedback: some View {
    TimelineView(.periodic(from: .now, by: 0.2)) { context in
      let snapshot = camera.snapshot
      let status = LiveTrackingFeedback.evaluate(
        enabled: camera.liveEnabled && camera.liveAvailable,
        capturedAt: snapshot?.capturedAt, now: context.date, hasTrack: snapshot?.ball != nil,
        candidateCount: snapshot?.frame.balls.count ?? 0)
      let hot =
        ProcessInfo.processInfo.thermalState == .serious
        || ProcessInfo.processInfo.thermalState == .critical
      VStack(alignment: .leading, spacing: 6) {
        Label(
          hot ? "Live tracking paused for heat" : status.rawValue,
          systemImage: status == .tracked && !hot ? "viewfinder.circle.fill" : "viewfinder"
        )
        .font(.headline)
        if !hot, status == .tracked || status == .candidate || status == .searching,
          let snapshot
        {
          Text(
            "\(snapshot.frame.detections.filter { $0.classID == DetectionClass.player }.count) player detections · \(snapshot.counts.admitted) sampled frames"
          )
          .font(.caption.monospaced())
        }
      }
      .accessibilityElement(children: .combine)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(10)
      .background(.thinMaterial, in: .rect(cornerRadius: 10))
    }
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(camera.message).font(.callout)
      liveFeedback
      Text(camera.liveStatus).font(.footnote).foregroundStyle(.secondary)
      Toggle(
        "Experimental live detections (up to 10 fps)",
        isOn: Binding(
          get: { camera.liveEnabled }, set: { camera.setLiveEnabled($0) })
      )
      .font(.callout)
      .disabled(!camera.liveAvailable)
      if camera.state == .ready || camera.state == .recording {
        Label(
          camera.hasAudio ? "Microphone on" : "Silent video",
          systemImage: camera.hasAudio ? "mic" : "mic.slash"
        )
        .font(.caption).foregroundStyle(.secondary)
      }
      Text(
        "Use landscape, a fixed camera and good light. Keep the phone orientation fixed during a take. Leaving the app stops the camera and saves the clip. Full analysis runs after recording; live detections are incomplete and are not match stats."
      )
      .font(.footnote).foregroundStyle(.secondary)
      if camera.state == .recording, let start = camera.startedAt {
        HStack {
          Label("Recording", systemImage: "record.circle.fill").foregroundStyle(.red)
          Text(start, style: .timer).monospacedDigit()
        }
      }
      if camera.state == .recording {
        Button("Finish & analyze", systemImage: "stop.fill") { camera.finish() }
          .buttonStyle(.borderedProminent).tint(.red)
      } else if camera.state == .finishing || camera.state == .opening {
        ProgressView(camera.state == .opening ? "Preparing camera…" : "Saving…")
      } else {
        Button("Start recording", systemImage: "record.circle") { camera.record() }
          .buttonStyle(.borderedProminent).tint(.red)
          .disabled(camera.state != .ready)
      }
      if camera.needsSettings {
        Button("Open Settings") {
          if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct CameraPreview: UIViewRepresentable {
  let session: AVCaptureSession
  let rotation: CGFloat

  func makeUIView(context: Context) -> PreviewSurface {
    let view = PreviewSurface()
    view.layerView.videoGravity = .resizeAspect
    view.layerView.session = session
    return view
  }

  func updateUIView(_ view: PreviewSurface, context: Context) {
    if let connection = view.layerView.connection,
      connection.isVideoRotationAngleSupported(rotation)
    {
      connection.videoRotationAngle = rotation
    }
  }
}

private final class PreviewSurface: UIView {
  override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
  var layerView: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

private struct LiveBoxes: View {
  let snapshot: LiveSnapshot

  var body: some View {
    Canvas { context, size in
      let frame = snapshot.frame
      let bounds = AVMakeRect(
        aspectRatio: CGSize(width: frame.width, height: frame.height),
        insideRect: CGRect(origin: .zero, size: size))
      let scale = bounds.width / frame.width
      func map(_ rect: CGRect) -> CGRect {
        CGRect(
          x: bounds.minX + rect.minX * scale, y: bounds.minY + rect.minY * scale,
          width: rect.width * scale, height: rect.height * scale)
      }
      for detection in frame.detections {
        if detection.classID == DetectionClass.player || detection.classID == DetectionClass.paddle
        {
          context.stroke(
            Path(map(detection.rect)),
            with: .color(detection.classID == DetectionClass.player ? .green : .cyan),
            lineWidth: 1.5)
        }
      }
      if let ball = snapshot.ball {
        let center = CGPoint(
          x: bounds.minX + ball.center.x * scale, y: bounds.minY + ball.center.y * scale)
        context.stroke(
          Path(ellipseIn: CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16)),
          with: .color(.yellow), lineWidth: 2)
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

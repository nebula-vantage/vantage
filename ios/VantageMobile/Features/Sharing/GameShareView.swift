import Photos
import SwiftUI
import UniformTypeIdentifiers
import VantageKit

struct GameShareView: View {
  let run: AnalysisRun
  let stats: GameStats?
  let video: URL
  let detections: URL
  var initialTab = Tab.video
  var initialOptions = AnnotatedVideoExport.Options()

  enum Tab: String, CaseIterable {
    case video = "Video"
    case stats = "Stats image"
  }

  @Environment(\.dismiss) private var dismiss
  @State private var tab: Tab = .video
  @State private var options = AnnotatedVideoExport.Options()
  @State private var style = ShareCardStyle.card
  @State private var artwork: ShareArtwork?
  @State private var movie: URL?
  @State private var progress = 0.0
  @State private var work: Task<Void, Never>?
  @State private var savingImage = false
  @State private var message: String?
  @State private var error: String?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Picker("Share format", selection: $tab) {
            ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
          }
          .pickerStyle(.segmented)
          .disabled(work != nil)
          if tab == .video { videoControls } else { statsControls }
        }
        .padding(20)
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
      }
      .background(Theme.Colors.background)
      .navigationTitle("Share game")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") { dismiss() }.disabled(work != nil)
        }
      }
      .alert(
        "Couldn't share",
        isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })
      ) {
        Button("OK", role: .cancel) { error = nil }
      } message: {
        Text(error ?? "")
      }
    }
    .interactiveDismissDisabled(work != nil)
    .onAppear {
      tab = initialTab
      options = initialOptions
      ShareFiles.clearOldExports()
      #if DEBUG
        if LaunchHooks.take("-previewShareSticker") { style = .sticker }
        if LaunchHooks.take("-previewShareStory") { style = .story }
        if LaunchHooks.take("-exportShareVideo") { exportVideo() }
      #endif
    }
    .task(id: tab == .stats ? style : nil) {
      if tab == .stats { renderStats() }
    }
    .onChange(of: options) { _, _ in movie = nil }
    .onDisappear { work?.cancel() }
  }

  private var videoControls: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("Annotated video", systemImage: "film").font(.title2.bold())
      Text(
        "Make an MP4 with tracking overlays wherever the app found detections. Exporting does not change the original."
      )
      .foregroundStyle(.secondary)
      Group {
        Toggle("Ball and trail", isOn: $options.ball)
        Toggle("Players", isOn: $options.players)
        Toggle("Paddles", isOn: $options.paddles)
        Toggle("Include original sound", isOn: $options.includesAudio)
      }
      .disabled(work != nil)
      Text(
        "Yellow shows observed ball positions. Dashed orange marks estimated positions across short gaps."
      )
      .font(.footnote).foregroundStyle(.secondary)
      if let movie {
        ShareLink(item: movie) {
          Label("Share annotated video", systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.borderedProminent)
      } else if let work {
        ProgressView(value: progress) {
          Text("Preparing video…")
        } currentValueLabel: {
          Text(Format.percent(progress)).monospacedDigit()
        }
        Text("Keep Vantage open while the video exports. Long clips can take a while.")
          .font(.footnote).foregroundStyle(.secondary)
        Button("Cancel export", role: .cancel) { work.cancel() }
          .buttonStyle(.bordered)
      } else {
        Button("Prepare annotated video", systemImage: "film.stack") { exportVideo() }
          .buttonStyle(.borderedProminent)
          .disabled(!options.hasOverlays)
      }
      if work == nil, FileManager.default.fileExists(atPath: video.path) {
        ShareLink(item: video) { Label("Share original video", systemImage: "square.and.arrow.up") }
          .buttonStyle(.bordered)
        Text(
          "The original includes any sound recorded with it. Only share footage with the permission of the people in it."
        )
        .font(.footnote).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private var statsControls: some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker("Image style", selection: $style) {
        ForEach(ShareCardStyle.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
      .pickerStyle(.segmented)
      if let artwork, artwork.style == style {
        Image(uiImage: artwork.image)
          .resizable().scaledToFit()
          .frame(maxWidth: .infinity, maxHeight: style == .story ? 440 : 320)
          .background {
            if style == .sticker { Checkerboard().clipShape(.rect(cornerRadius: 12)) }
          }
          .accessibilityLabel(
            "Preview of \(style.rawValue.lowercased()) with \(shareMetrics.summary)")
        ShareLink(item: artwork.file) { Label("Share image", systemImage: "square.and.arrow.up") }
          .buttonStyle(.borderedProminent)
        HStack {
          Button("Save image", systemImage: "arrow.down.to.line") { save(artwork) }
            .disabled(savingImage)
          Button("Copy image", systemImage: "document.on.document") {
            UIPasteboard.general.setData(artwork.png, forPasteboardType: UTType.png.identifier)
            message = "Image copied."
          }
        }
        .buttonStyle(.bordered)
      } else {
        ProgressView("Preparing image…")
      }
      if let message {
        Text(message).font(.callout).foregroundStyle(.secondary)
      }
      Text(
        shareMetrics.estimates.isEmpty
          ? "This clip has no supported match estimates yet. The image shows duration and tracking instead."
          : "The card labels rally counts and net crossings as estimates. It does not include your clip name, account or a photo."
      )
      .font(.footnote).foregroundStyle(.secondary)
    }
  }

  private var shareMetrics: ShareMetrics { ShareMetrics(run: run, stats: stats) }

  private func renderStats() {
    guard artwork?.style != style else { return }
    message = nil
    do {
      let renderer = ImageRenderer(
        content: StatsShareCard(metrics: shareMetrics, style: style)
          .environment(\.dynamicTypeSize, .large))
      renderer.scale = style == .story ? 3 : 2
      renderer.isOpaque = style != .sticker
      guard let image = renderer.uiImage, let png = image.pngData() else {
        throw AnalysisError.message("Couldn't render this stats image.")
      }
      let file = try ShareFiles.destination(named: "Vantage-\(style.rawValue.lowercased()).png")
      try png.write(to: file, options: .atomic)
      artwork = ShareArtwork(style: style, image: image, png: png, file: file)
    } catch { self.error = error.localizedDescription }
  }

  private func save(_ artwork: ShareArtwork) {
    savingImage = true
    Task {
      defer { savingImage = false }
      let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
      guard access == .authorized || access == .limited else {
        error = "Allow Vantage to add photos in Settings, or use Share image to save to Files."
        return
      }
      do {
        let file = artwork.file
        try await PHPhotoLibrary.shared().performChanges {
          let request = PHAssetCreationRequest.forAsset()
          request.addResource(with: .photo, fileURL: file, options: nil)
        }
        message = "Saved to Photos."
      } catch { self.error = error.localizedDescription }
    }
  }

  private func exportVideo() {
    guard work == nil else { return }
    movie = nil
    progress = 0
    let video = video
    let detections = detections
    let options = options
    work = Task {
      defer { work = nil }
      do {
        let file = try ShareFiles.destination(named: "Vantage-annotated.mp4")
        do {
          let task = Task.detached(priority: .userInitiated) {
            let capacity = try? file.deletingLastPathComponent().resourceValues(forKeys: [
              .volumeAvailableCapacityForImportantUsageKey
            ])
            let bytes = try video.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            // Export size is not known in advance. This only rejects obviously tight storage.
            try VideoInput.checkSpace(
              requiredBytes: Int64(bytes),
              availableBytes: capacity?.volumeAvailableCapacityForImportantUsage)
            try await AnnotatedVideoExport.write(
              video: video, detections: detections, to: file, options: options
            ) { value in
              await MainActor.run { progress = max(progress, value) }
            }
          }
          try await withTaskCancellationHandler(
            operation: { try await task.value }, onCancel: { task.cancel() })
          try Task.checkCancellation()
          movie = file
        } catch {
          try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
          throw error
        }
      } catch is CancellationError {
        progress = 0
      } catch {
        if !Task.isCancelled { self.error = error.localizedDescription }
      }
    }
  }
}

private struct ShareArtwork {
  let style: ShareCardStyle
  let image: UIImage
  let png: Data
  let file: URL
}

private enum ShareFiles {
  private static var root: URL {
    URL.cachesDirectory.appending(path: "GameShareExports", directoryHint: .isDirectory)
  }

  static func destination(named name: String) throws -> URL {
    let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appending(path: name)
  }

  static func clearOldExports() {
    let keys: Set<URLResourceKey> = [
      .contentModificationDateKey, .isDirectoryKey, .isSymbolicLinkKey,
    ]
    let cutoff = Date.now.addingTimeInterval(-86_400)
    for folder
      in (try? FileManager.default.contentsOfDirectory(
        at: root, includingPropertiesForKeys: Array(keys))) ?? [] {
      guard UUID(uuidString: folder.lastPathComponent) != nil,
        let values = try? folder.resourceValues(forKeys: keys), values.isDirectory == true,
        values.isSymbolicLink == false, let date = values.contentModificationDate, date < cutoff
      else { continue }
      try? FileManager.default.removeItem(at: folder)
    }
  }
}

private struct Checkerboard: View {
  var body: some View {
    Canvas { context, size in
      let square: CGFloat = 16
      for row in 0..<Int(ceil(size.height / square)) {
        for col in 0..<Int(ceil(size.width / square)) {
          context.fill(
            Path(
              CGRect(
                x: CGFloat(col) * square, y: CGFloat(row) * square,
                width: square, height: square)),
            with: .color(.gray.opacity((row + col).isMultiple(of: 2) ? 0.6 : 0.4)))
        }
      }
    }
    .accessibilityHidden(true)
  }
}

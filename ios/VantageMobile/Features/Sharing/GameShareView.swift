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
  @Environment(\.dynamicTypeSize) private var typeSize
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
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
          SegmentedControl(title: "Share format", options: Tab.allCases, selection: $tab) { $0.rawValue }
            .disabled(work != nil)
          if tab == .video { videoControls } else { statsControls }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.xl)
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
    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
      videoOptions
      VStack(alignment: .leading, spacing: Theme.Spacing.s) {
        videoActions
        if work == nil, FileManager.default.fileExists(atPath: video.path) {
          ShareLink(item: video) {
            Label("Share original video", systemImage: "square.and.arrow.up")
              .frame(maxWidth: .infinity)
          }
          .buttonStyle(.secondary)
          Text("The original includes its recorded sound. Share footage with the permission of the people in it.")
            .font(Theme.Fonts.footnote).foregroundStyle(Theme.Colors.inkSecondary)
        }
      }
    }
  }

  private var videoOptions: some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
      VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
        Text("Annotated video")
          .font(Theme.Fonts.title)
          .accessibilityAddTraits(.isHeader)
        Text("Choose the tracking overlays and sound for your exported MP4. The original stays intact.")
          .font(Theme.Fonts.callout)
          .foregroundStyle(Theme.Colors.inkSecondary)
      }
      Rectangle().fill(Theme.Colors.hairline).frame(height: Theme.Size.hairline)
      VStack(spacing: Theme.Spacing.xs) {
        Group {
          Toggle("Ball and trail", isOn: $options.ball)
          Toggle("Players", isOn: $options.players)
          Toggle("Paddles", isOn: $options.paddles)
        }
        .frame(minHeight: Theme.Size.minTouch)
        Rectangle().fill(Theme.Colors.hairline).frame(height: Theme.Size.hairline)
        Toggle("Original sound", isOn: $options.includesAudio)
          .frame(minHeight: Theme.Size.minTouch)
      }
      .font(Theme.Fonts.body)
      .tint(Theme.Colors.accent)
      .disabled(work != nil)
      Text("Yellow marks tracked ball positions. Dashed orange marks estimates between detections.")
        .font(Theme.Fonts.footnote)
        .foregroundStyle(Theme.Colors.inkSecondary)
    }
    .foregroundStyle(Theme.Colors.ink)
    .card()
  }

  @ViewBuilder
  private var videoActions: some View {
    if let movie {
      ShareLink(item: movie) {
        Label("Share annotated video", systemImage: "square.and.arrow.up")
      }
      .buttonStyle(.primary)
    } else if let work {
      ProgressView(value: progress) {
        Text("Preparing video…").font(Theme.Fonts.headline).foregroundStyle(Theme.Colors.ink)
      } currentValueLabel: {
        Text(Format.percent(progress)).font(Theme.Fonts.footnote).monospacedDigit()
      }
      .tint(Theme.Colors.accent)
      Text("Keep Vantage open while the video exports. Long clips can take a while.")
        .font(Theme.Fonts.footnote).foregroundStyle(Theme.Colors.inkSecondary)
      Button("Cancel export", role: .cancel) { work.cancel() }
        .buttonStyle(.secondary)
    } else {
      Button("Prepare annotated video", systemImage: "film.stack") { exportVideo() }
        .buttonStyle(.primary)
        .disabled(!options.hasOverlays)
      if !options.hasOverlays {
        Text("Turn on an overlay to prepare an annotated video.")
          .font(Theme.Fonts.footnote).foregroundStyle(Theme.Colors.inkSecondary)
      }
    }
  }

  private var statsControls: some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.l) {
      statsPreview
      if let artwork, artwork.style == style {
        statsActions(artwork)
      }
      Text(
        shareMetrics.hasEstimates
          ? "The card marks its numbers as estimates from tracking, not an official score. "
            + "It doesn't include the game's name, your account or a photo."
          : stats == nil
            ? "This clip has no match estimates yet: mark the court to measure them. "
              + "The image shows its length and tracking instead."
            : "Vantage didn't measure rallies or ball speed in this clip. "
              + "The image shows its length and tracking instead."
      )
      .font(Theme.Fonts.footnote).foregroundStyle(Theme.Colors.inkSecondary)
    }
  }

  private var statsPreview: some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
      Text("Image preview")
        .font(Theme.Fonts.title)
        .foregroundStyle(Theme.Colors.ink)
        .accessibilityAddTraits(.isHeader)
      SegmentedControl(title: "Image style", options: ShareCardStyle.allCases, selection: $style) { $0.rawValue }
      if let artwork, artwork.style == style {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        Image(uiImage: artwork.image)
          .resizable()
          .scaledToFit()
          .background {
            if style == .sticker { Checkerboard() }
          }
          .clipShape(shape)
          .frame(maxWidth: .infinity, maxHeight: style == .story ? 440 : 320)
          .accessibilityLabel(
            "Preview of \(style.rawValue.lowercased()) with \(shareMetrics.summary)")
      } else {
        ProgressView("Preparing image…")
          .font(Theme.Fonts.callout)
          .foregroundStyle(Theme.Colors.inkSecondary)
      }
    }
    .card()
  }

  private func statsActions(_ artwork: ShareArtwork) -> some View {
    VStack(alignment: .leading, spacing: Theme.Spacing.s) {
      ShareLink(item: artwork.file) { Label("Share image", systemImage: "square.and.arrow.up") }
        .buttonStyle(.primary)
      let layout = typeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(spacing: Theme.Spacing.s))
        : AnyLayout(HStackLayout(spacing: Theme.Spacing.s))
      layout {
        Button {
          save(artwork)
        } label: {
          Label("Save image", systemImage: "arrow.down.to.line").frame(maxWidth: .infinity)
        }
        .disabled(savingImage)
        Button {
          UIPasteboard.general.setData(artwork.png, forPasteboardType: UTType.png.identifier)
          message = "Image copied."
        } label: {
          Label("Copy image", systemImage: "document.on.document").frame(maxWidth: .infinity)
        }
      }
      .buttonStyle(.secondary)
      if let message { StatusNote(message) }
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
      do {
        try await PhotoLibrary.add(artwork.file, as: .photo)
        message = "Saved to Photos."
      } catch is PhotoLibrary.NotAllowed {
        error = "Allow Vantage to add photos in Settings, or use Share image to save to Files."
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

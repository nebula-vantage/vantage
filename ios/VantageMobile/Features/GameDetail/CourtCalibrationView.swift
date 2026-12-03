import AVFoundation
import SwiftUI
import VantageKit

/// Works for both new imports and old runs. Points use the oriented source image,
/// not screen pixels or the thumbnail (which may be resized or cropped).
struct CourtCalibrationView: View {
    let run: AnalysisRun
    let store: RunStore
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var points: [PixelPoint] = []
    @State private var message: String?
    @State private var computing = false
    private let names = ["near-left", "near-right", "far-right", "far-left"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(points.count < 4 ? "Tap the \(names[points.count]) outer court corner" : "Check the court outline")
                        .font(.headline)
                    Text("Mark the outer court corners in order: near-left, near-right, far-right, far-left. Use a fixed-camera pickleball video with all four corners visible. Near is the end closest to the camera.")
                        .font(.callout)
                    if let image {
                        GeometryReader { geometry in
                            let scale = min(geometry.size.width / image.size.width, geometry.size.height / image.size.height)
                            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                            ZStack(alignment: .topLeading) {
                                Image(uiImage: image).resizable().frame(width: size.width, height: size.height)
                                Path { path in
                                    for (i, point) in points.enumerated() {
                                        let p = CGPoint(x: point.x * scale, y: point.y * scale)
                                        if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                                    }
                                    if points.count == 4 { path.closeSubpath() }
                                }.stroke(.orange, lineWidth: 2)
                                ForEach(points.indices, id: \.self) { i in
                                    Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.white)
                                        .frame(width: 26, height: 26).background(.orange, in: Circle())
                                        .position(x: points[i].x * scale, y: points[i].y * scale)
                                }
                            }
                            .frame(width: size.width, height: size.height)
                            .contentShape(Rectangle())
                            .gesture(SpatialTapGesture().onEnded { value in
                                guard points.count < 4, !computing else { return }
                                let x = value.location.x / scale, y = value.location.y / scale
                                guard x >= 0, y >= 0, x < image.size.width, y < image.size.height else { return }
                                points.append(PixelPoint(x: x, y: y)); message = nil
                            })
                            .accessibilityLabel("Court calibration image. Tap the four court corners in the specified order.")
                        }
                        .aspectRatio(image.size, contentMode: .fit)
                        HStack {
                            Button("Undo last corner") { if !points.isEmpty { points.removeLast(); message = nil } }
                                .disabled(points.isEmpty || computing)
                            Spacer()
                            Button("Reset") { points = []; message = nil }.disabled(computing)
                        }
                    } else if message == nil { ProgressView("Loading video frame…") }
                    if let message { Text(message).foregroundStyle(.red).font(.callout) }
                    if computing { ProgressView("Calculating stats from saved detections…") }
                    Button("Calculate match stats") { calculate() }
                        .buttonStyle(.borderedProminent).tint(Theme.Colors.accent)
                        .disabled(points.count != 4 || image == nil || computing)
                    Text("Results are heuristic estimates. Single-camera bounce markers are not verified line calls. Per-player stats remain unavailable. No video leaves this iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding()
            }
            .navigationTitle("Mark the court")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(computing) } }
            .interactiveDismissDisabled(computing)
            .task { await loadImage() }
        }
    }

    private func loadImage() async {
        do {
            let asset = AVURLAsset(url: store.videoURL(for: run))
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let result = try await generator.image(at: .zero)
            let loaded = UIImage(cgImage: result.image)
            guard Int(loaded.size.width) == Int(run.width), Int(loaded.size.height) == Int(run.height) else {
                throw AnalysisError.message("The video frame does not match the saved detections. Import the video again.")
            }
            image = loaded
            let url = store.folder(for: run.id).appending(path: CourtCalibration.fileName)
            if let data = try? Data(contentsOf: url), let saved = try? GameStats.decoder.decode(CourtCalibration.self, from: data),
               saved.width == Int(run.width), saved.height == Int(run.height), (try? CourtProjection(calibration: saved)) != nil {
                points = saved.corners
            }
        } catch { message = "Could not load the calibration frame: \(error.localizedDescription)" }
    }

    private func calculate() {
        computing = true; message = nil
        let calibration = CourtCalibration(width: Int(run.width), height: Int(run.height), corners: points)
        Task {
            defer { computing = false }
            do {
                try await store.computeStats(for: run, calibration: calibration)
                dismiss()
            } catch { message = error.localizedDescription }
        }
    }
}

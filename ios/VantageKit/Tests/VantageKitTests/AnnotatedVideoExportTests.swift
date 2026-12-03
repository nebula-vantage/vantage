import AVFoundation
import CoreImage
import Foundation
import XCTest

@testable import VantageKit

final class AnnotatedVideoExportTests: XCTestCase {
  private let player = Detection(
    classID: DetectionClass.player, confidence: 0.9, box: [18, 18, 46, 44])

  // CI bounds are y-up. The test box is intentionally well above the vertical midpoint.
  private func pixel(_ image: CIImage, x: Int, y: Int) -> [UInt8] {
    var value = [UInt8](repeating: 0, count: 4)
    CIContext(options: [.useSoftwareRenderer: true]).render(
      image, toBitmap: &value, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1),
      format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
    return value
  }

  func testOverlayUsesOrientedTopLeftCoordinatesAndSkipsUnanalyzedTime() throws {
    let frame = FrameDetections(
      timeSeconds: 0, width: 96, height: 160, inferenceMilliseconds: 0, detections: [player])
    let timeline = DetectionTimeline(frames: [frame])
    let image = CIImage(color: .black).cropped(to: CGRect(x: 8, y: 12, width: 96, height: 160))
    let annotated = try AnnotatedVideoExport.annotated(
      image, at: 0, timeline: timeline, options: .init())
    XCTAssertEqual(annotated.extent, image.extent)
    XCTAssertGreaterThan(pixel(annotated, x: 26, y: 144)[1], 170)
    XCTAssertLessThan(pixel(annotated, x: 26, y: 40)[1], 20)
    let missing = try AnnotatedVideoExport.annotated(
      image, at: 1, timeline: timeline, options: .init())
    XCTAssertLessThan(pixel(missing, x: 26, y: 144)[1], 20)
    var disabled = AnnotatedVideoExport.Options()
    disabled.players = false
    let hidden = try AnnotatedVideoExport.annotated(
      image, at: 0, timeline: timeline, options: disabled)
    XCTAssertLessThan(pixel(hidden, x: 26, y: 144)[1], 20)
  }

  func testMP4BurnsInOverlaysOnRotatedVideoAndCanStripAudio() async throws {
    let video = try XCTUnwrap(
      Bundle.module.url(
        forResource: "share-rotated-audio", withExtension: "mov", subdirectory: "Fixtures"))
    let original = try Data(contentsOf: video)
    let folder = FileManager.default.temporaryDirectory.appending(
      path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let detections = folder.appending(path: "detections.jsonl")
    let encoder = JSONEncoder()
    var data = Data()
    for i in 0..<10 {
      let frame = FrameDetections(
        timeSeconds: Double(i) / 10, width: 96, height: 160,
        inferenceMilliseconds: 0, detections: [player])
      data.append(try encoder.encode(frame))
      data.append(10)
    }
    try data.write(to: detections)
    for sound in [true, false] {
      let output = folder.appending(path: "annotated-\(sound).mp4")
      var options = AnnotatedVideoExport.Options()
      options.includesAudio = sound
      try await AnnotatedVideoExport.write(
        video: video, detections: detections, to: output, options: options
      ) { _ in }
      let exported = AVURLAsset(url: output)
      let tracks = try await exported.loadTracks(withMediaType: .audio)
      XCTAssertEqual(tracks.count, sound ? 1 : 0)
      let duration = try await exported.load(.duration)
      XCTAssertEqual(duration.seconds, 1, accuracy: 0.12)
      let generator = AVAssetImageGenerator(asset: exported)
      generator.appliesPreferredTrackTransform = true
      let result = try await generator.image(at: CMTime(seconds: 0.4, preferredTimescale: 600))
      XCTAssertEqual(result.image.width, 96)
      XCTAssertEqual(result.image.height, 160)
      let frame = CIImage(cgImage: result.image)
      let green = pixel(frame, x: 18, y: 132)
      XCTAssertGreaterThan(
        green[1], 100, "Export must contain the actual green overlay, not metadata")
      XCTAssertGreaterThan(green[1], green[0])
      XCTAssertLessThan(pixel(frame, x: 18, y: 28)[1], 30)
    }
    XCTAssertEqual(try Data(contentsOf: video), original)
    XCTAssertEqual(try Data(contentsOf: detections), data)
  }

  func testExistingDestinationCannotBeReplaced() async throws {
    let original = try XCTUnwrap(
      Bundle.module.url(
        forResource: "share-rotated-audio", withExtension: "mov", subdirectory: "Fixtures"))
    let bytes = try Data(contentsOf: original)
    do {
      try await AnnotatedVideoExport.write(video: original, detections: original, to: original) {
        _ in
      }
      XCTFail("Expected an error for an existing destination")
    } catch let error as AnalysisError {
      XCTAssertTrue(error.localizedDescription.contains("new destination"))
    }
    XCTAssertEqual(try Data(contentsOf: original), bytes)
  }
}

import AVFoundation
import Foundation
import XCTest

@testable import VantageKit

final class TrainedRallyAudioTests: XCTestCase {
  func testAllColumnsMatchPythonAtClipEdgesAndInterior() throws {
    let columns = try TrainedRallyAudio.columns(samples: Self.pcm(), cellCount: 77)
    XCTAssertEqual(Set(columns.keys), Set(Self.reference.keys))
    for (name, expected) in Self.reference {
      let values = try XCTUnwrap(columns[name])
      XCTAssertEqual(values.count, 77, name)
      for (i, value) in zip([0, 37, 76], expected) {
        XCTAssertEqual(values[i], value, accuracy: 0.000_03, "\(name) at cell \(i)")
      }
    }
  }

  func testSilenceAndPartialHopHaveNeutralValues() throws {
    let silence = try TrainedRallyAudio.columns(samples: [Float](repeating: 0, count: 1600), cellCount: 3)
    let partial = try TrainedRallyAudio.columns(samples: [Float](repeating: 1, count: 79), cellCount: 3)
    XCTAssertEqual(silence, partial)
    XCTAssertEqual(silence.count, 61)
    for (name, column) in silence {
      let isGap = ["_since", "_until", "_gapspan"].contains { name.hasSuffix($0) }
      XCTAssertEqual(column, isGap ? [10, 10, 10] : [0, 0, 0], name)
    }
  }

  func testDecodeResamplesAudioAndReturnsNilForUnreadableURL() async throws {
    let video = try XCTUnwrap(Bundle.module.url(
      forResource: "share-rotated-audio", withExtension: "mov", subdirectory: "Fixtures"))
    let decoded = try await TrainedRallyAudio.columns(url: video, cellCount: 10)
    let columns = try XCTUnwrap(decoded)
    XCTAssertEqual(columns.count, 61)
    XCTAssertTrue(columns.values.allSatisfy { $0.count == 10 && $0.allSatisfy(\.isFinite) })
    XCTAssertGreaterThan(columns["maxrise_c2"]?.max() ?? 0, 0)
    let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mov")
    let missingColumns = try await TrainedRallyAudio.columns(url: missing, cellCount: 10)
    XCTAssertNil(missingColumns)
  }

  func testSilentTrackIsNoUsableAudio() async throws {
    let silent = try Self.audioFile(seconds: 2) { _ in 0 }
    defer { try? FileManager.default.removeItem(at: silent) }
    let silentColumns = try await TrainedRallyAudio.columns(url: silent, cellCount: 20)
    XCTAssertNil(silentColumns)
    // Quiet but real sound (noise peaking near −40 dBFS) is still read.
    var state: UInt32 = 7
    let quiet = try Self.audioFile(seconds: 2) { _ in
      state = state &* 1_664_525 &+ 1_013_904_223
      return Float(Int(state >> 16) - 32_768) / 32_768 * 0.01
    }
    defer { try? FileManager.default.removeItem(at: quiet) }
    let quietColumns = try await TrainedRallyAudio.columns(url: quiet, cellCount: 20)
    XCTAssertNotNil(quietColumns)
  }

  /// Recent iPhones store a disabled spatial-audio track beside the one that plays, in no set order.
  /// The audio read is the enabled track's: in this fixture a 1 kHz tone, after a silent disabled one.
  func testReadsTheTrackThatPlays() async throws {
    let video = try XCTUnwrap(Bundle.module.url(
      forResource: "disabled-first-audio", withExtension: "mov", subdirectory: "Fixtures"))
    let tracks = try await AVURLAsset(url: video).loadTracks(withMediaType: .audio)
    XCTAssertEqual(tracks.count, 2)
    let firstEnabled = try await XCTUnwrap(tracks.first).load(.isEnabled)
    XCTAssertFalse(firstEnabled)
    let columns = try await TrainedRallyAudio.columns(url: video, cellCount: 10)
    XCTAssertNotNil(columns)
  }

  /// A game filmed with its sound muted keeps the net-crossing rallies a video without sound gets,
  /// rather than none from the trained model scoring silence.
  func testSilentTrackKeepsNetCrossingRallies() async throws {
    let fixture = try XCTUnwrap(StatsEngineParityTests.fixtures().first { !$0.expected.stats.rallies.isEmpty })
    let silent = try Self.audioFile(seconds: Double(fixture.frames.count) / fixture.fps) { _ in 0 }
    defer { try? FileManager.default.removeItem(at: silent) }
    let withoutSound = try GameStats.compute(frames: fixture.frameDetections, calibration: fixture.calibration)
    let muted = try await GameStats.compute(frames: fixture.frameDetections, calibration: fixture.calibration,
                                            video: silent, rallyModel: Self.rallyModel())
    XCTAssertFalse(withoutSound.rallies.isEmpty)
    XCTAssertEqual(muted.rallies, withoutSound.rallies)
  }

  /// A mono 16 kHz, 16-bit WAV file `seconds` long, each sample from `sample(index)`.
  private static func audioFile(seconds: Double, sample: (Int) -> Float) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".wav")
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let count = AVAudioFrameCount(seconds * 16_000)
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
    buffer.frameLength = count
    let channel = try XCTUnwrap(buffer.floatChannelData?[0])
    for index in 0..<Int(count) { channel[index] = sample(index) }
    let file = try AVAudioFile(forWriting: url, settings: [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
      AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
    ])
    try file.write(from: buffer)
    return url
  }

  /// The model the app ships (VantageMobile/trained-rally-model.json).
  private static func rallyModel() throws -> Data {
    try Data(contentsOf: URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()  // VantageKitTests
      .deletingLastPathComponent()  // Tests
      .deletingLastPathComponent()  // VantageKit
      .deletingLastPathComponent()  // ios
      .appending(path: "VantageMobile/trained-rally-model.json"))
  }

  private static func pcm() -> [Float] {
    let bursts: Set<Int> = [12, 52, 92, 170, 330, 484, 591, 736, 820, 941, 1050, 1202, 1363]
    var state: UInt32 = 42
    // The audio spans 68 complete cells, plus incomplete hops, on a 77-cell video grid.
    return (0..<(1373 * 80 + 17)).map { i in
      state = state &* 1_664_525 &+ 1_013_904_223
      let hop = i / 80
      let background = hop < 400 ? 32 : (hop < 800 ? 64 : 128)
      let scale = bursts.contains(hop) ? 2 : background
      return Float((Int(state >> 16) - 32_768) / scale) / 32_768
    }
  }

  // Stage-4 Python features.py, NumPy 2.3.5, rows 0, 37 and 76 from the deterministic PCM above.
  private static let reference: [String: [Double]] = [
    "flux_c2": [0.492883110, 0.334475935, -0.022774952],
    "flux_c8": [0.362433749, 0.303201491, 0.261241873],
    "fluxmax_c2": [7.815565205, 4.130963230, -0.205492800],
    "fluxmax_c8": [4.519095778, 3.916863302, 3.532802227],
    "lvl_b0_1k_c2": [12.691979313, 4.236718655, 0.055537657],
    "lvl_b0_1k_c8": [9.371030521, 4.962480471, 0.817946992],
    "lvl_b1_2k_c2": [12.625020838, 4.173367929, 0.269716575],
    "lvl_b1_2k_c8": [9.334460223, 4.959140278, 0.827757128],
    "lvl_b1_6k_c2": [12.629478291, 4.160781264, 0.025201971],
    "lvl_b1_6k_c8": [9.334859856, 4.953012012, 0.811679014],
    "lvl_b2_4k_c2": [12.873761988, 4.320750093, 0.058628117],
    "lvl_b2_4k_c8": [9.529416823, 5.133108161, 0.973791760],
    "lvl_b4_8k_c2": [12.564824915, 4.179550338, 0.107065114],
    "lvl_b4_8k_c2m8": [3.261787552, -0.748655316, -0.690893132],
    "lvl_b4_8k_c8": [9.303037363, 4.928205654, 0.797958246],
    "maxrise_c2": [10.389694834, 6.228906846, 1.249248938],
    "maxrise_c8": [6.608795428, 6.007964654, 5.681339473],
    "on11_c1": [3.000000000, 2.000000000, 0.000000000],
    "on11_c16": [13.000000000, 13.000000000, 13.000000000],
    "on11_c2": [4.000000000, 3.000000000, 1.000000000],
    "on11_c2m8": [1.000000000, -0.125000000, -0.250000000],
    "on11_c4": [5.000000000, 6.000000000, 2.000000000],
    "on11_c4m16": [0.437500000, 0.687500000, -0.312500000],
    "on11_c8": [8.000000000, 13.000000000, 6.000000000],
    "on11_gapspan": [10.000000000, 0.420000000, 10.000000000],
    "on11_l2": [5.000000000, 3.000000000, 0.000000000],
    "on11_l4": [8.000000000, 5.000000000, 0.000000000],
    "on11_since": [10.000000000, 0.070000000, 0.835000000],
    "on11_t2": [1.000000000, 3.000000000, 2.000000000],
    "on11_t4": [1.000000000, 8.000000000, 5.000000000],
    "on11_until": [0.010000000, 0.350000000, 10.000000000],
    "on14_c1": [3.000000000, 2.000000000, 0.000000000],
    "on14_c2": [4.000000000, 3.000000000, 1.000000000],
    "on14_c4": [5.000000000, 6.000000000, 2.000000000],
    "on14_c8": [8.000000000, 13.000000000, 6.000000000],
    "on6_c1": [3.000000000, 2.000000000, 0.000000000],
    "on6_c2": [4.000000000, 3.000000000, 1.000000000],
    "on6_c4": [5.000000000, 6.000000000, 2.000000000],
    "on6_c8": [8.000000000, 13.000000000, 6.000000000],
    "on8_c1": [3.000000000, 2.000000000, 0.000000000],
    "on8_c16": [13.000000000, 13.000000000, 13.000000000],
    "on8_c2": [4.000000000, 3.000000000, 1.000000000],
    "on8_c2m8": [1.000000000, -0.125000000, -0.250000000],
    "on8_c4": [5.000000000, 6.000000000, 2.000000000],
    "on8_c4m16": [0.437500000, 0.687500000, -0.312500000],
    "on8_c8": [8.000000000, 13.000000000, 6.000000000],
    "on8_gapspan": [10.000000000, 0.420000000, 10.000000000],
    "on8_l2": [5.000000000, 3.000000000, 0.000000000],
    "on8_l4": [8.000000000, 5.000000000, 0.000000000],
    "on8_since": [10.000000000, 0.070000000, 0.835000000],
    "on8_t2": [1.000000000, 3.000000000, 2.000000000],
    "on8_t4": [1.000000000, 8.000000000, 5.000000000],
    "on8_until": [0.010000000, 0.350000000, 10.000000000],
    "on9_b1_2k_c2": [4.000000000, 3.000000000, 1.000000000],
    "on9_b1_2k_c4": [5.000000000, 6.000000000, 2.000000000],
    "on9_b2_8k_c2": [4.000000000, 3.000000000, 1.000000000],
    "on9_b2_8k_c4": [5.000000000, 6.000000000, 2.000000000],
    "on9_b4_8k_c2": [4.000000000, 3.000000000, 1.000000000],
    "on9_b4_8k_c4": [5.000000000, 6.000000000, 2.000000000],
    "rhythm8_c4": [1.000000000, 5.000000000, 2.000000000],
    "rhythm8_c8": [4.000000000, 8.000000000, 5.000000000],
  ]
}

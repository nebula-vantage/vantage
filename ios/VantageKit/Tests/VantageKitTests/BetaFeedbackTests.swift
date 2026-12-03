import Foundation
import XCTest

@testable import VantageKit

final class BetaFeedbackTests: XCTestCase {
  func testCoverageRejectsInvalidCountsAndDoesNotTreatMissingAsZero() {
    for (frames, tracked) in [(0, 0), (-1, 0), (10, -1), (10, 11)] {
      XCTAssertNil(AnalysisFeedback(frames: frames, trackedFrames: tracked).trackedFraction)
    }
    let none = AnalysisFeedback(frames: 10, trackedFrames: 0)
    XCTAssertEqual(none.trackedFraction, 0)
    XCTAssertTrue(none.headline.contains("No ball track"))
    XCTAssertEqual(AnalysisFeedback(frames: 100, trackedFrames: 60).trackedFraction, 0.6)
  }

  func testLiveFeedbackExpiresAndNeverPromotesRawCandidates() {
    let now = Date(timeIntervalSince1970: 100)
    XCTAssertEqual(
      LiveTrackingFeedback.evaluate(
        enabled: false, capturedAt: now, now: now, hasTrack: true, candidateCount: 1), .off)
    XCTAssertEqual(
      LiveTrackingFeedback.evaluate(
        enabled: true, capturedAt: nil, now: now, hasTrack: true, candidateCount: 1), .waiting)
    XCTAssertEqual(
      LiveTrackingFeedback.evaluate(
        enabled: true, capturedAt: now.addingTimeInterval(-1), now: now, hasTrack: true,
        candidateCount: 1), .waiting)
    XCTAssertEqual(
      LiveTrackingFeedback.evaluate(
        enabled: true, capturedAt: now.addingTimeInterval(1), now: now, hasTrack: true,
        candidateCount: 1), .waiting)
    XCTAssertEqual(
      LiveTrackingFeedback.evaluate(
        enabled: true, capturedAt: now, now: now, hasTrack: false, candidateCount: 1), .candidate)
    XCTAssertEqual(
      LiveTrackingFeedback.evaluate(
        enabled: true, capturedAt: now, now: now, hasTrack: false, candidateCount: 0), .searching)
    XCTAssertEqual(
      LiveTrackingFeedback.evaluate(
        enabled: true, capturedAt: now, now: now, hasTrack: true, candidateCount: 0), .tracked)
  }

  func testStorageChecksWithoutIntegerOverflow() {
    XCTAssertThrowsError(try VideoInput.checkSpace(requiredBytes: 0, availableBytes: nil))
    XCTAssertThrowsError(try VideoInput.checkSpace(requiredBytes: 1, availableBytes: 0))
    XCTAssertThrowsError(
      try VideoInput.checkSpace(requiredBytes: Int64.max, availableBytes: Int64.max))
    XCTAssertNoThrow(
      try VideoInput.checkSpace(requiredBytes: 1, availableBytes: VideoInput.minimumFreeBytes + 1))
    XCTAssertNoThrow(try VideoInput.checkSpace(requiredBytes: 1, availableBytes: nil))
  }

  func testImportOwnsCopyAndPreservesOriginal() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = folder.appending(path: "court clip.mov")
    let bytes = Data("input preserved".utf8)
    try bytes.write(to: source)
    let copy = try VideoInput.coordinatedTemporaryCopy(of: source)
    defer { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
    XCTAssertNotEqual(source, copy)
    XCTAssertEqual(try Data(contentsOf: copy), bytes)
    try FileManager.default.removeItem(at: copy)
    XCTAssertEqual(try Data(contentsOf: source), bytes)
    let link = folder.appending(path: "link.mov")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
    XCTAssertThrowsError(try VideoInput.temporaryCopy(of: link))
    let empty = folder.appending(path: "empty.mov")
    try Data().write(to: empty)
    XCTAssertThrowsError(try VideoInput.temporaryCopy(of: empty))
    XCTAssertThrowsError(try VideoInput.temporaryCopy(of: folder))
  }
}

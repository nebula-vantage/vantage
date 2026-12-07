import AVFoundation
import CoreImage
import Foundation
import XCTest

@testable import VantageKit

final class BackgroundAnalysisTests: XCTestCase {
  private func folder() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    addTeardownBlock { try? FileManager.default.removeItem(at: root) }
    return root
  }

  private var identity: DetectionJournal.Identity {
    .init(
      videoBytes: 42, videoModified: Date(timeIntervalSince1970: 1_700_000_000),
      modelDigest: "model-a")
  }

  private func frame(_ time: Double) -> FrameDetections {
    FrameDetections(
      timeSeconds: time, width: 100, height: 100,
      inferenceMilliseconds: 2, detections: [])
  }

  func testJobRoundTripRetainsManualPauseAndRejectsUnsafePaths() throws {
    let root = try folder()
    let id = UUID()
    let target = root.appending(path: id.uuidString)
    var job = AnalysisJob(
      id: id, sourceName: "My game", videoFileName: "video.mov", state: .paused, progress: 0.4)
    job.autoResume = false
    try job.save(in: target)
    let restored = try AnalysisJob.load(in: target)
    XCTAssertEqual(restored.id, id)
    XCTAssertEqual(restored.progress, 0.4)
    XCTAssertEqual(restored.state, .paused)
    XCTAssertFalse(try XCTUnwrap(restored.autoResume))
    let unsafe = AnalysisJob(id: id, sourceName: "game", videoFileName: "../other.mov")
    XCTAssertThrowsError(try unsafe.save(in: target))
    XCTAssertThrowsError(try job.save(in: root.appending(path: UUID().uuidString)))
  }

  func testJobRemembersACameraTakeAndOlderJobsReadAsImports() throws {
    let root = try folder()
    let id = UUID()
    let target = root.appending(path: id.uuidString)
    var take = AnalysisJob(id: id, sourceName: "Match-2026-12-07T091530-1A2B3C.mov", videoFileName: "video.mov")
    take.cameraTake = true
    try take.save(in: target)
    XCTAssertTrue(try XCTUnwrap(AnalysisJob.load(in: target).cameraTake))
    // A job saved before the flag existed has no key: an import, whose original is never touched.
    let older = #"{"id":"\#(id.uuidString)","createdAt":"2026-12-07T10:00:05Z","sourceName":"IMG_4021.MOV","#
      + #""videoFileName":"video.mov","state":"paused"}"#
    try Data(older.utf8).write(to: target.appending(path: AnalysisJob.fileName))
    XCTAssertNil(try AnalysisJob.load(in: target).cameraTake)
  }

  func testJournalResumesAndTrimsOnlyTornFinalAppend() throws {
    let destination = try folder().appending(path: "detections.jsonl")
    let first = try DetectionJournal(destination: destination, identity: identity, resume: true)
    try first.append(frame(0))
    try first.append(frame(0.1))
    try first.close()
    let partial = destination.appendingPathExtension("partial")
    let file = try FileHandle(forWritingTo: partial)
    try file.seekToEnd()
    try file.write(contentsOf: Data("{torn-json".utf8))
    try file.close()
    let resumed = try DetectionJournal(destination: destination, identity: identity, resume: true)
    XCTAssertEqual(resumed.records.map(\.timeSeconds), [0, 0.1])
    XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    try resumed.append(frame(0.2))
    try resumed.finish()
    XCTAssertFalse(FileManager.default.fileExists(atPath: partial.path))
    let done = try DetectionJournal(destination: destination, identity: identity, resume: true)
    XCTAssertTrue(done.reusedCompletedOutput)
    XCTAssertEqual(done.records.map(\.timeSeconds), [0, 0.1, 0.2])
  }

  func testMalformedCommittedRecordIsNotSilentlySkipped() throws {
    let destination = try folder().appending(path: "detections.jsonl")
    let journal = try DetectionJournal(destination: destination, identity: identity, resume: true)
    try journal.append(frame(0))
    try journal.close()
    let partial = destination.appendingPathExtension("partial")
    let file = try FileHandle(forWritingTo: partial)
    try file.seekToEnd()
    try file.write(contentsOf: Data("{bad}\n".utf8))
    try file.close()
    XCTAssertThrowsError(
      try DetectionJournal(destination: destination, identity: identity, resume: true))
    XCTAssertTrue(FileManager.default.fileExists(atPath: partial.path))
  }

  func testModelChangeInvalidatesOnlyDerivedArtifacts() throws {
    let root = try folder()
    let video = root.appending(path: "video.mov")
    try Data("original recording".utf8).write(to: video)
    let destination = root.appending(path: "detections.jsonl")
    let journal = try DetectionJournal(destination: destination, identity: identity, resume: true)
    try journal.append(frame(0))
    try journal.finish()
    let newIdentity = DetectionJournal.Identity(
      videoBytes: 42, videoModified: identity.videoModified,
      modelDigest: "model-b")
    let replacement = try DetectionJournal(
      destination: destination, identity: newIdentity, resume: true)
    XCTAssertTrue(replacement.records.isEmpty)
    XCTAssertFalse(replacement.reusedCompletedOutput)
    XCTAssertEqual(try String(contentsOf: video, encoding: .utf8), "original recording")
  }

  func testIdentityDetectsChangedBytesEvenWithSameSizeAndTimestamp() throws {
    let root = try folder()
    let video = root.appending(path: "video.mov")
    let model = root.appending(path: "model")
    try Data("first".utf8).write(to: video)
    try Data("model".utf8).write(to: model)
    let initial = try DetectionJournal.Identity.inspect(video: video, model: model)
    try Data("other".utf8).write(to: video)
    try FileManager.default.setAttributes(
      [.modificationDate: initial.videoModified], ofItemAtPath: video.path)
    let changed = try DetectionJournal.Identity.inspect(video: video, model: model)
    XCTAssertEqual(initial.videoBytes, changed.videoBytes)
    XCTAssertEqual(initial.modelDigest, changed.modelDigest)
    XCTAssertNotEqual(initial.videoDigest, changed.videoDigest)
  }

  func testJournalRejectsDuplicatesDimensionsAndInvalidBoxes() throws {
    let journal = try DetectionJournal(
      destination: folder().appending(path: "detections.jsonl"),
      identity: identity, resume: true)
    try journal.append(frame(0))
    XCTAssertThrowsError(try journal.append(frame(0)))
    XCTAssertThrowsError(
      try journal.append(
        FrameDetections(
          timeSeconds: 1, width: 200, height: 100,
          inferenceMilliseconds: 0, detections: [])))
    let bad = Detection(classID: 32, confidence: 0.9, box: [1])
    XCTAssertThrowsError(
      try journal.append(
        FrameDetections(
          timeSeconds: 1, width: 100, height: 100,
          inferenceMilliseconds: 0, detections: [bad])))
  }

  private final class FakeDetector: FrameDetecting, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    var count: Int {
      lock.lock()
      defer { lock.unlock() }
      return calls
    }
    func detect(_ image: CIImage) -> [Detection] {
      lock.lock()
      calls += 1
      lock.unlock()
      return [Detection(classID: 32, confidence: 0.9, box: [5, 5, 10, 10])]
    }
  }

  private func makeVideo(at url: URL) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 32, AVVideoHeightKey: 32,
      ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: 32, kCVPixelBufferHeightKey as String: 32,
      ])
    writer.add(input)
    XCTAssertTrue(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    for index in 0..<30 {
      while !input.isReadyForMoreMediaData {
        if writer.status == .failed { throw writer.error! }
        try await Task.sleep(for: .milliseconds(2))
      }
      var buffer: CVPixelBuffer?
      XCTAssertEqual(
        CVPixelBufferCreate(
          kCFAllocatorDefault, 32, 32, kCVPixelFormatType_32BGRA,
          nil, &buffer), kCVReturnSuccess)
      let pixel = try XCTUnwrap(buffer)
      CVPixelBufferLockBaseAddress(pixel, [])
      memset(CVPixelBufferGetBaseAddress(pixel), 128, CVPixelBufferGetDataSize(pixel))
      CVPixelBufferUnlockBaseAddress(pixel, [])
      XCTAssertTrue(
        adaptor.append(pixel, withPresentationTime: CMTime(value: Int64(index), timescale: 30)))
    }
    input.markAsFinished()
    await writer.finishWriting()
    if writer.status != .completed {
      throw writer.error ?? AnalysisError.message("Test video encoding failed")
    }
  }

  func testAnalyzerResumesWithoutRepeatingInferenceOrBoundaryFrame() async throws {
    let root = try folder()
    let video = root.appending(path: "video.mov")
    try await makeVideo(at: video)
    let model = root.appending(path: "fake-model")
    try Data("test model".utf8).write(to: model)
    let destination = root.appending(path: "detections.jsonl")
    let detector = FakeDetector()
    let analyzer = VideoAnalyzer(makeDetector: { _, _ in detector })
    let playback = root.appending(path: PlaybackTrack.fileName)
    let interrupted = Task {
      try await analyzer.analyze(video: video, model: model, destination: destination, resume: true) { progress in
        if progress >= 0.25 { withUnsafeCurrentTask { $0?.cancel() } }
      }
    }
    do {
      _ = try await interrupted.value
      XCTFail("Expected cancellation")
    } catch is CancellationError {} catch { throw error }
    XCTAssertEqual(detector.count, 10)
    XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    let result = try await analyzer.analyze(
      video: video, model: model, destination: destination,
      playbackDestination: playback, resume: true
    ) { _ in }
    XCTAssertEqual(result.frames, 30)
    XCTAssertEqual(PlaybackTrack.load(playback)?.frames.count, 30)
    XCTAssertEqual(result.ballFrames, 30)
    XCTAssertEqual(detector.count, 30, "Committed frames must not rerun inference")
    let lines = try String(contentsOf: destination, encoding: .utf8).split(separator: "\n")
    let times = try lines.map {
      try JSONDecoder().decode(FrameDetections.self, from: Data($0.utf8)).timeSeconds
    }
    XCTAssertEqual(times.count, Set(times).count)
    XCTAssertEqual(times.first!, 0, accuracy: 1e-8)
    XCTAssertEqual(times.last!, 29.0 / 30, accuracy: 1e-8)
    try FileManager.default.removeItem(at: playback)
    let cached = try await analyzer.analyze(
      video: video, model: model, destination: destination,
      playbackDestination: playback, resume: true
    ) { _ in }
    XCTAssertEqual(cached.frames, 30)
    XCTAssertEqual(PlaybackTrack.load(playback)?.frames.count, 30)
    XCTAssertEqual(detector.count, 30)
  }

  func testFreshAnalyzerCancellationDoesNotRetainADraft() async throws {
    let root = try folder()
    let video = root.appending(path: "video.mov")
    try await makeVideo(at: video)
    let model = root.appending(path: "model")
    try Data("fake".utf8).write(to: model)
    let destination = root.appending(path: "detections.jsonl")
    let detector = FakeDetector()
    let analyzer = VideoAnalyzer(makeDetector: { _, _ in detector })
    let task = Task {
      try await analyzer.analyze(video: video, model: model, destination: destination) { progress in
        if progress >= 0.25 { withUnsafeCurrentTask { $0?.cancel() } }
      }
    }
    do {
      _ = try await task.value
      XCTFail("Expected cancellation")
    } catch is CancellationError {} catch { throw error }
    XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
    XCTAssertFalse(
      FileManager.default.fileExists(atPath: destination.appendingPathExtension("partial").path))
  }
}

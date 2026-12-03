import CryptoKit
import Foundation

/// Resumable detections. Only newline-terminated records are committed; a torn final
/// append is trimmed on recovery. Completed output is published only after EOF.
public final class DetectionJournal {
  public struct Identity: Codable, Equatable, Sendable {
    public let schema: Int
    public let videoBytes: Int64
    public let videoModified: Date
    public let videoDigest: String
    public let modelDigest: String

    public init(
      videoBytes: Int64, videoModified: Date, modelDigest: String, videoDigest: String = ""
    ) {
      schema = 1
      self.videoBytes = videoBytes
      self.videoModified = videoModified
      self.videoDigest = videoDigest
      self.modelDigest = modelDigest
    }

    public static func inspect(video: URL, model: URL, analyzer: String = "") throws -> Identity {
      let attrs = try FileManager.default.attributesOfItem(atPath: video.path)
      guard let size = attrs[.size] as? NSNumber, let date = attrs[.modificationDate] as? Date
      else {
        throw AnalysisError.message("Cannot inspect the saved video.")
      }
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: model.path, isDirectory: &isDirectory) else {
        throw AnalysisError.message("The analysis model is missing.")
      }
      let files: [URL]
      if isDirectory.boolValue {
        guard
          let enumerator = FileManager.default.enumerator(
            at: model,
            includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        else {
          throw AnalysisError.message("Cannot inspect the analysis model.")
        }
        files = try enumerator.compactMap { $0 as? URL }.filter {
          try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        }.sorted { $0.path < $1.path }
      } else {
        files = [model]
      }
      guard !files.isEmpty else { throw AnalysisError.message("The analysis model is empty.") }
      var hash = SHA256()
      hash.update(data: Data(analyzer.utf8))
      for file in files {
        hash.update(data: Data(file.path.replacingOccurrences(of: model.path, with: "").utf8))
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
          hash.update(data: chunk)
        }
      }
      let source = try FileHandle(forReadingFrom: video)
      defer { try? source.close() }
      var videoHash = SHA256()
      while let chunk = try source.read(upToCount: 1_048_576), !chunk.isEmpty {
        try Task.checkCancellation()
        videoHash.update(data: chunk)
      }
      return Identity(
        videoBytes: size.int64Value, videoModified: date,
        modelDigest: hash.finalize().map { String(format: "%02x", $0) }.joined(),
        videoDigest: videoHash.finalize().map { String(format: "%02x", $0) }.joined())
    }
  }

  public private(set) var records: [FrameDetections] = []
  public let reusedCompletedOutput: Bool
  private let destination: URL
  private let partial: URL
  private let manifest: URL
  private var file: FileHandle?
  private let encoder = JSONEncoder()

  public init(destination: URL, identity: Identity, resume: Bool) throws {
    self.destination = destination
    partial = destination.appendingPathExtension("partial")
    manifest = destination.appendingPathExtension("checkpoint.json")
    let manager = FileManager.default
    let sameIdentity =
      (try? JSONDecoder().decode(Identity.self, from: Data(contentsOf: manifest))) == identity
    reusedCompletedOutput = resume && sameIdentity && manager.fileExists(atPath: destination.path)
    if resume && sameIdentity {
      let url = reusedCompletedOutput ? destination : partial
      if manager.fileExists(atPath: url.path) {
        let data = try Data(contentsOf: url)
        let end = data.lastIndex(of: 10).map { data.index(after: $0) } ?? data.startIndex
        if reusedCompletedOutput && end != data.endIndex {
          throw AnalysisError.message("Completed detections are truncated. Restart this analysis.")
        }
        for line in data[..<end].split(separator: 10) {
          let record = try JSONDecoder().decode(FrameDetections.self, from: Data(line))
          try Self.validate(record, previous: records.last)
          records.append(record)
        }
        if !reusedCompletedOutput {
          let handle = try FileHandle(forWritingTo: partial)
          try handle.truncate(atOffset: UInt64(end))
          try handle.close()
        }
      }
    } else {
      // Only derived artifacts are reset when the source/model identity changes.
      for url in [destination, partial, manifest] where manager.fileExists(atPath: url.path) {
        try manager.removeItem(at: url)
      }
    }
    if reusedCompletedOutput {
      guard !records.isEmpty else { throw AnalysisError.message("Completed detections are empty.") }
      return
    }
    try AnalysisJob.write(JSONEncoder().encode(identity), to: manifest)
    if !manager.fileExists(atPath: partial.path) {
      guard manager.createFile(atPath: partial.path, contents: nil) else {
        throw AnalysisError.message("Cannot create the analysis checkpoint.")
      }
    }
    #if os(iOS)
      try manager.setAttributes(
        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
        ofItemAtPath: partial.path)
    #endif
    file = try FileHandle(forWritingTo: partial)
    try file?.seekToEnd()
  }

  public func append(_ record: FrameDetections) throws {
    try Self.validate(record, previous: records.last)
    guard let file else { throw AnalysisError.message("The analysis journal is closed.") }
    var data = try encoder.encode(record)
    data.append(10)
    try file.write(contentsOf: data)
    records.append(record)
    if records.count.isMultiple(of: 30) { try file.synchronize() }
  }

  public func finish() throws {
    guard !records.isEmpty else { throw AnalysisError.message("No frames decoded.") }
    try close()
    if !reusedCompletedOutput { try FileManager.default.moveItem(at: partial, to: destination) }
  }

  public func close() throws {
    try file?.synchronize()
    try file?.close()
    file = nil
  }

  public func discard() {
    try? close()
    for url in [partial, manifest] { try? FileManager.default.removeItem(at: url) }
  }

  private static func validate(_ frame: FrameDetections, previous: FrameDetections?) throws {
    guard frame.timeSeconds.isFinite, frame.timeSeconds >= 0,
      frame.width.isFinite, frame.height.isFinite, frame.width > 0, frame.height > 0,
      frame.inferenceMilliseconds.isFinite, frame.inferenceMilliseconds >= 0,
      previous.map({
        frame.timeSeconds > $0.timeSeconds && frame.width == $0.width && frame.height == $0.height
      }) ?? true,
      frame.detections.allSatisfy({
        $0.box.count == 4 && $0.box.allSatisfy(\.isFinite)
          && $0.box[2] > $0.box[0] && $0.box[3] > $0.box[1]
          && $0.confidence.isFinite && (0...1).contains($0.confidence)
      })
    else {
      throw AnalysisError.message(
        "Invalid or non-increasing checkpoint detections. Restart this analysis.")
    }
  }

  deinit { try? file?.close() }
}

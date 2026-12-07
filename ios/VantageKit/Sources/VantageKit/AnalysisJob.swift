import Foundation

/// Durable import/analysis intent. A job marker preserves its video across suspension or
/// termination; run.json remains the separate completion marker owned by the app.
public struct AnalysisJob: Codable, Sendable, Equatable, Identifiable {
  public static let fileName = "analysis-job.json"
  public enum State: String, Codable, Sendable { case importing, ready, running, paused, failed }
  public let id: UUID
  public let createdAt: Date
  public let sourceName: String
  public let videoFileName: String
  public var recordedAt: Date?
  public var state: State
  public var progress: Double?
  public var message: String?
  /// Nil is treated as true for older saved jobs. Manual pause/failure disables auto-resume.
  public var autoResume: Bool? = true
  /// Recorded with Vantage's camera, so its original waits in Recordings until the game is saved.
  /// Nil for imports, including a take brought back in through Files, and for older saved jobs.
  public var cameraTake: Bool?

  public init(
    id: UUID = UUID(), createdAt: Date = .now, sourceName: String,
    videoFileName: String, state: State = .ready, progress: Double? = nil,
    message: String? = nil
  ) {
    self.id = id
    self.createdAt = createdAt
    self.sourceName = sourceName
    self.videoFileName = videoFileName
    self.state = state
    self.progress = progress
    self.message = message
  }

  public func save(in folder: URL) throws {
    try validate(folder: folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    #if os(iOS)
      try FileManager.default.setAttributes(
        [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
        ofItemAtPath: folder.path)
    #endif
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    try Self.write(encoder.encode(self), to: folder.appending(path: Self.fileName))
  }

  public static func load(in folder: URL) throws -> AnalysisJob {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let job = try decoder.decode(
      Self.self, from: Data(contentsOf: folder.appending(path: fileName)))
    try job.validate(folder: folder)
    return job
  }

  private func validate(folder: URL) throws {
    guard UUID(uuidString: folder.lastPathComponent) == id,
      !sourceName.isEmpty, !videoFileName.isEmpty,
      videoFileName != ".", videoFileName != "..", !videoFileName.contains("/"),
      !videoFileName.contains("\\"),
      progress.map({ $0.isFinite && (0...1).contains($0) }) ?? true
    else {
      throw AnalysisError.message("Invalid saved analysis job. Its files have been kept.")
    }
  }

  static func write(_ data: Data, to url: URL) throws {
    #if os(iOS)
      try data.write(
        to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    #else
      try data.write(to: url, options: .atomic)
    #endif
  }
}

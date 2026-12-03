import Foundation

/// Imports always copy external/provider-owned files. Only this owned copy may be moved
/// into a durable analysis job; the user's original must never be removed.
public enum VideoInput {
  public static let minimumFreeBytes: Int64 = 200 * 1_024 * 1_024

  public static func checkSpace(requiredBytes: Int64, availableBytes: Int64?) throws {
    guard requiredBytes > 0 else { throw AnalysisError.message("This video file is empty.") }
    if let availableBytes,
      availableBytes < minimumFreeBytes || requiredBytes > availableBytes - minimumFreeBytes
    {
      throw AnalysisError.message(
        "Not enough free storage. Free some space and try a shorter clip.")
    }
  }

  /// File providers may need to materialize or coordinate the selected document first.
  /// Keep the security scope alive outside this synchronous, off-main operation.
  public static func coordinatedTemporaryCopy(of source: URL) throws -> URL {
    guard source.isFileURL else {
      throw AnalysisError.message("Choose a video file on this device or in Files.")
    }
    var coordinationError: NSError?
    var result: Result<URL, Error>?
    NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) {
      url in
      result = Result { try temporaryCopy(of: url) }
    }
    if let coordinationError {
      if case .success(let copy) = result {
        try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
      }
      throw coordinationError
    }
    guard let result else {
      throw AnalysisError.message(
        "The file provider could not open this video. Download it in Files and try again.")
    }
    return try result.get()
  }

  /// Call off the main actor. The caller holds any security-scoped provider access.
  public static func temporaryCopy(of source: URL) throws -> URL {
    guard source.isFileURL else {
      throw AnalysisError.message("Choose a video file on this device or in Files.")
    }
    let values = try source.resourceValues(forKeys: [
      .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
    ])
    guard values.isRegularFile == true, values.isSymbolicLink != true else {
      throw AnalysisError.message("Choose a regular video file, not a folder or link.")
    }
    let root = FileManager.default.temporaryDirectory
    let available = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]
    )
    .volumeAvailableCapacityForImportantUsage
    try checkSpace(requiredBytes: Int64(values.fileSize ?? 0), availableBytes: available)
    let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let destination = folder.appending(path: source.lastPathComponent)
    do {
      try FileManager.default.copyItem(at: source, to: destination)
      return destination
    } catch {
      try? FileManager.default.removeItem(at: folder)
      throw error
    }
  }
}

import Foundation

/// A bounded live pipeline: at most one inference in flight, with no queued frame backlog.
/// Use source clock timestamps (not a recording-relative clock that resets on each take).
public final class LiveFrameGate: @unchecked Sendable {
  public struct Counts: Sendable, Equatable {
    public let admitted: Int
    public let skipped: Int
  }
  private let lock = NSLock()
  private var busy = false
  private var lastTime: Double?
  private var admitted = 0
  private var skipped = 0
  public let minimumInterval: Double

  public init(maximumFramesPerSecond: Double = 10) {
    minimumInterval = 1 / max(1, maximumFramesPerSecond.isFinite ? maximumFramesPerSecond : 10)
  }

  public func admit(time: Double) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard time.isFinite, !busy,
      lastTime.map({ time - $0 >= minimumInterval }) ?? true
    else {
      skipped += 1
      return false
    }
    busy = true
    lastTime = time
    admitted += 1
    return true
  }

  public func finish() {
    lock.lock()
    defer { lock.unlock() }
    busy = false
  }

  public var counts: Counts {
    lock.lock()
    defer { lock.unlock() }
    return Counts(admitted: admitted, skipped: skipped)
  }
}

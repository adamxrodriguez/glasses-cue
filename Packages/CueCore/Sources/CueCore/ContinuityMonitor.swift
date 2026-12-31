import Foundation

/// Finds stretches where the microphone stopped delivering audio, such as iOS suspending
/// the app while the phone is locked. Times are seconds since the session started.
public struct ContinuityMonitor: Sendable {
  public struct Gap: Equatable, Sendable {
    public let start: TimeInterval
    public let end: TimeInterval
    public var duration: TimeInterval { end - start }
  }

  public let threshold: TimeInterval
  public private(set) var gaps: [Gap] = []
  public private(set) var audioSeconds: TimeInterval = 0
  private var lastArrival: TimeInterval = 0

  public init(threshold: TimeInterval = 2) {
    self.threshold = threshold
  }

  /// Call when a buffer arrives. Returns the gap it ended, if there was one.
  @discardableResult
  public mutating func bufferArrived(at time: TimeInterval, duration: TimeInterval) -> Gap? {
    audioSeconds += duration
    return close(at: time)
  }

  /// Call when the session ends, so silence at the very end still counts.
  @discardableResult
  public mutating func finish(at time: TimeInterval) -> Gap? {
    close(at: time)
  }

  private mutating func close(at time: TimeInterval) -> Gap? {
    defer { lastArrival = max(lastArrival, time) }
    guard time - lastArrival > threshold else { return nil }
    let gap = Gap(start: lastArrival, end: time)
    gaps.append(gap)
    return gap
  }
}

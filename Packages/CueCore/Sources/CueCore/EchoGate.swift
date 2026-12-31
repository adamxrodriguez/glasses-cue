import Foundation

/// Decides when microphone audio should be silenced because the app itself is talking.
/// Stays closed briefly after speech ends, since Bluetooth playback lags.
public struct EchoGate: Sendable {
  public var isEnabled: Bool
  public let tail: TimeInterval
  private var isSpeaking = false
  private var closedUntil: TimeInterval = -.infinity

  public init(isEnabled: Bool = true, tail: TimeInterval = 0.5) {
    self.isEnabled = isEnabled
    self.tail = tail
  }

  public mutating func speechStarted() {
    isSpeaking = true
  }

  public mutating func speechEnded(at time: TimeInterval) {
    guard isSpeaking else { return }
    isSpeaking = false
    closedUntil = time + tail
  }

  public func shouldSilence(at time: TimeInterval) -> Bool {
    isEnabled && (isSpeaking || time < closedUntil)
  }
}

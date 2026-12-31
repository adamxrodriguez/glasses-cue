import AVFoundation

/// Speaks short cues through whatever output the current audio session has.
final class CueSpeaker: NSObject, AVSpeechSynthesizerDelegate {
  private let synthesizer = AVSpeechSynthesizer()
  private let onStart: () -> Void
  private let onEnd: () -> Void

  init(onStart: @escaping () -> Void, onEnd: @escaping () -> Void) {
    self.onStart = onStart
    self.onEnd = onEnd
    super.init()
    synthesizer.delegate = self
  }

  func speak(_ text: String) {
    guard !synthesizer.isSpeaking else { return }
    // Close the gate before the first sound, not when the delegate gets around to it.
    onStart()
    synthesizer.speak(AVSpeechUtterance(string: text))
  }

  func stop() {
    synthesizer.stopSpeaking(at: .immediate)
  }

  func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    onEnd()
  }

  func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    onEnd()
  }
}

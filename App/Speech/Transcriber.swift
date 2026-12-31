import AVFoundation
import Speech

enum TranscriberError: LocalizedError {
  case unavailable
  case unsupportedLanguage
  case noAudioFormat

  var errorDescription: String? {
    switch self {
    case .unavailable: "This iPhone doesn't support Apple's on-device transcription."
    case .unsupportedLanguage: "On-device transcription doesn't support this phone's language."
    case .noAudioFormat: "The transcription model isn't ready. Check your connection and try again."
    }
  }
}

/// Live on-device transcription. Feed it buffers in any format from one audio thread.
final class Transcriber: @unchecked Sendable {
  private var analyzer: SpeechAnalyzer?
  private var resultsTask: Task<Void, Never>?
  private var continuation: AsyncStream<AnalyzerInput>.Continuation?
  private var targetFormat: AVAudioFormat?
  // Rebuilt whenever the mic's format changes. Only the audio thread touches it.
  private var converter: AVAudioConverter?

  /// Downloads Apple's speech model the first time, which can take a while.
  func start(
    onResult: @escaping @MainActor (_ text: String, _ isFinal: Bool) -> Void,
    onFailure: @escaping @MainActor (Error) -> Void
  ) async throws {
    guard SpeechTranscriber.isAvailable else { throw TranscriberError.unavailable }
    guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
      throw TranscriberError.unsupportedLanguage
    }
    let transcriber = SpeechTranscriber(
      locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults],
      attributeOptions: [])
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
      try await request.downloadAndInstall()
    }
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
    else { throw TranscriberError.noAudioFormat }

    let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    resultsTask = Task {
      do {
        for try await result in transcriber.results {
          await onResult(String(result.text.characters), result.isFinal)
        }
      } catch {
        await onFailure(error)
      }
    }
    do {
      try await analyzer.start(inputSequence: stream)
    } catch {
      resultsTask?.cancel()
      throw error
    }
    self.targetFormat = format
    self.analyzer = analyzer
    self.continuation = continuation
  }

  func append(_ buffer: AVAudioPCMBuffer) {
    guard let continuation, let targetFormat, buffer.frameLength > 0 else { return }
    if converter?.inputFormat != buffer.format {
      converter = AVAudioConverter(from: buffer.format, to: targetFormat)
      converter?.primeMethod = .none
    }
    guard let converter else { return }

    let ratio = targetFormat.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
    guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
      return
    }
    var supplied = false
    var error: NSError?
    let status = converter.convert(to: output, error: &error) { _, inputStatus in
      if supplied {
        inputStatus.pointee = .noDataNow
        return nil
      }
      supplied = true
      inputStatus.pointee = .haveData
      return buffer
    }
    guard status != .error, output.frameLength > 0 else { return }
    continuation.yield(AnalyzerInput(buffer: output))
  }

  /// Waits for the last words to be finalized.
  func finish() async {
    continuation?.finish()
    do {
      try await analyzer?.finalizeAndFinishThroughEndOfInput()
    } catch {
      await analyzer?.cancelAndFinishNow()
    }
    await resultsTask?.value
  }
}

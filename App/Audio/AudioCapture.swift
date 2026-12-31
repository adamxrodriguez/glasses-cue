import AVFoundation
import CueCore
import os

enum MicChoice: String, CaseIterable, Identifiable {
  case glasses = "Glasses mic"
  case phone = "Phone mic"

  var id: String { rawValue }
  var portType: AVAudioSession.Port { self == .glasses ? .bluetoothHFP : .builtInMic }
}

enum CaptureError: LocalizedError {
  case micNotFound(MicChoice)
  case routeDidNotSwitch(MicChoice, actual: String)
  case noInputFormat

  var errorDescription: String? {
    switch self {
    case .micNotFound(.glasses):
      "No Bluetooth headset mic found. Open the glasses, check they're connected in iOS Bluetooth settings, and try again."
    case .micNotFound(.phone):
      "The phone's microphone isn't available."
    case .routeDidNotSwitch(let mic, let actual):
      "Asked for the \(mic.rawValue.lowercased()) but iOS is using \(actual)."
    case .noInputFormat:
      "The microphone reported no usable audio format."
    }
  }
}

/// Captures from exactly one chosen microphone. If that mic goes away, capture stops and
/// `onLost` fires. It never falls back to a different mic.
///
/// `start`, `stop` and the notification handlers run on the main thread. The tap runs on an
/// audio thread and only touches what `shared` protects, plus the writer and converter it owns.
final class AudioCapture: @unchecked Sendable {
  struct Shared {
    var gate = EchoGate()
    var continuity = ContinuityMonitor()
    var levelDB: Float = -80
    var writeFailed = false
  }

  private let shared = OSAllocatedUnfairLock(initialState: Shared())
  private let clock: @Sendable () -> TimeInterval
  private let onBuffer: @Sendable (AVAudioPCMBuffer) -> Void
  private var engine: AVAudioEngine?
  private var observers: [NSObjectProtocol] = []
  private var mic: MicChoice = .glasses
  private var isRunning = false

  /// Called on the main thread with a plain-language reason.
  var onLost: ((String) -> Void)?
  /// Called on the main thread when it may be worth trying to start again.
  var onMayResume: (() -> Void)?

  init(
    clock: @escaping @Sendable () -> TimeInterval,
    onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void
  ) {
    self.clock = clock
    self.onBuffer = onBuffer
    observe()
  }

  deinit {
    observers.forEach(NotificationCenter.default.removeObserver)
  }

  var levelDB: Float { shared.withLock { $0.levelDB } }
  var continuity: ContinuityMonitor { shared.withLock { $0.continuity } }
  var writeFailed: Bool { shared.withLock { $0.writeFailed } }

  func setGateEnabled(_ on: Bool) { shared.withLock { $0.gate.isEnabled = on } }
  func cueStarted() { shared.withLock { $0.gate.speechStarted() } }
  func cueEnded() {
    let now = clock()
    shared.withLock { $0.gate.speechEnded(at: now) }
  }

  /// Returns a description of the route iOS actually gave us.
  @MainActor
  func start(mic: MicChoice, recordingTo url: URL) async throws -> String {
    stopEngine()
    self.mic = mic

    let session = AVAudioSession.sharedInstance()
    // Glasses: the headset profile carries mic and speaker together.
    // Phone: the media profile leaves the phone's mic open and plays cues to the glasses.
    try session.setCategory(
      .playAndRecord, mode: .default,
      options: mic == .glasses ? [.allowBluetoothHFP] : [.allowBluetoothA2DP])
    try session.setActive(true)

    guard let port = session.availableInputs?.first(where: { $0.portType == mic.portType }) else {
      throw CaptureError.micNotFound(mic)
    }
    try session.setPreferredInput(port)

    // Bluetooth takes a moment to switch into headset mode.
    for _ in 0..<30 where !routeMatches(mic) {
      try await Task.sleep(for: .milliseconds(100))
    }
    guard routeMatches(mic) else {
      throw CaptureError.routeDidNotSwitch(mic, actual: Self.routeDescription())
    }

    let engine = AVAudioEngine()
    let format = engine.inputNode.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.noInputFormat }

    // 16-bit CAF: readable even if the app is killed partway through.
    let file = try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: format.sampleRate,
        AVNumberOfChannelsKey: format.channelCount,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
      ],
      commonFormat: format.commonFormat,
      interleaved: format.isInterleaved)
    installTap(on: engine.inputNode, format: format, file: file)

    engine.prepare()
    do {
      try engine.start()
    } catch {
      engine.inputNode.removeTap(onBus: 0)
      throw error
    }
    self.engine = engine
    isRunning = true
    return "\(Self.routeDescription()), \(Int(format.sampleRate)) Hz"
  }

  func stop() {
    stopEngine()
    let now = clock()
    shared.withLock { _ = $0.continuity.finish(at: now) }
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  static func routeDescription() -> String {
    let route = AVAudioSession.sharedInstance().currentRoute
    let input = route.inputs.first?.portName ?? "no mic"
    let output = route.outputs.first?.portName ?? "no speaker"
    return "mic: \(input), speaker: \(output)"
  }

  // MARK: - Private

  private func installTap(on node: AVAudioInputNode, format: AVAudioFormat, file: AVAudioFile) {
    let shared = shared
    let clock = clock
    let onBuffer = onBuffer
    node.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
      let now = clock()
      let level = Self.level(of: buffer)
      let duration = Double(buffer.frameLength) / buffer.format.sampleRate
      let silence = shared.withLock { state in
        state.continuity.bufferArrived(at: now, duration: duration)
        state.levelDB = level
        return state.gate.shouldSilence(at: now)
      }
      // Record the untouched audio first, so echo can be judged by ear afterwards.
      do {
        try file.write(from: buffer)
      } catch {
        shared.withLock { $0.writeFailed = true }
      }
      if silence { Self.zero(buffer) }
      onBuffer(buffer)
    }
  }

  private func stopEngine() {
    isRunning = false
    engine?.inputNode.removeTap(onBus: 0)
    engine?.stop()
    engine = nil
    shared.withLock { $0.levelDB = -80 }
  }

  private func lose(_ reason: String) {
    guard isRunning else { return }
    stopEngine()
    onLost?(reason)
  }

  private func routeMatches(_ mic: MicChoice) -> Bool {
    AVAudioSession.sharedInstance().currentRoute.inputs.contains { $0.portType == mic.portType }
  }

  private func observe() {
    func on(_ name: Notification.Name, _ handler: @escaping (AudioCapture, Notification) -> Void) {
      observers.append(
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
          [weak self] note in
          guard let self else { return }
          handler(self, note)
        })
    }

    on(AVAudioSession.routeChangeNotification) { capture, note in
      let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
      let reason = raw.flatMap(AVAudioSession.RouteChangeReason.init)
      if capture.isRunning, !capture.routeMatches(capture.mic) {
        capture.lose("\(capture.mic.rawValue) disconnected")
      } else if !capture.isRunning, reason == .newDeviceAvailable {
        // Only for new hardware: our own setup also changes the route, and reacting to that
        // would retry forever.
        capture.onMayResume?()
      }
    }
    on(AVAudioSession.interruptionNotification) { capture, note in
      let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
      switch raw.flatMap(AVAudioSession.InterruptionType.init) {
      case .began: capture.lose("Interrupted by a call or another app")
      case .ended: capture.onMayResume?()
      default: break
      }
    }
    on(AVAudioSession.mediaServicesWereResetNotification) { capture, _ in
      capture.lose("iOS restarted its audio system")
      capture.onMayResume?()
    }
    on(.AVAudioEngineConfigurationChange) { capture, note in
      // The engine stops itself when the hardware format changes.
      guard let engine = capture.engine, note.object as? AVAudioEngine === engine,
        !engine.isRunning
      else { return }
      capture.lose("Audio format changed")
      capture.onMayResume?()
    }
  }

  private static func level(of buffer: AVAudioPCMBuffer) -> Float {
    guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return -80 }
    var sum: Float = 0
    for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
    let rms = (sum / Float(buffer.frameLength)).squareRoot()
    return max(-80, 20 * log10(max(rms, 0.0001)))
  }

  private static func zero(_ buffer: AVAudioPCMBuffer) {
    for audio in UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList) {
      if let data = audio.mData { memset(data, 0, Int(audio.mDataByteSize)) }
    }
  }
}

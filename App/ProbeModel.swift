import AVFoundation
import CueCore
import Observation
import UIKit

/// Runs one audio test: start, watch, stop, save a report.
@MainActor
@Observable
final class ProbeModel {
  enum Phase: Equatable { case idle, starting, listening, paused(String), stopping }

  private(set) var phase: Phase = .idle
  private(set) var finals: [SessionReport.Line] = []
  private(set) var partial = ""
  private(set) var route = ""
  private(set) var levelDB: Float = -80
  private(set) var elapsed: TimeInterval = 0
  private(set) var gapCount = 0
  private(set) var lastReport: URL?
  var errorMessage: String?

  var mic: MicChoice = .glasses
  var muteWhileCueing = true {
    didSet { capture?.setGateEnabled(muteWhileCueing) }
  }
  var cueEveryFiveMinutes = false

  private var capture: AudioCapture?
  private var transcriber: Transcriber?
  private var speaker: CueSpeaker?
  private var ticker: Task<Void, Never>?
  private var report = SessionReport(title: "")
  private var folder: URL?
  private var part = 0
  // ContinuousClock keeps counting while the phone sleeps. systemUptime doesn't, which
  // would hide exactly the gaps this test exists to find.
  private var startedAt = ContinuousClock.now
  private var lastCueAt: TimeInterval = 0
  private var isResuming = false

  var isActive: Bool { phase != .idle }
  private var now: TimeInterval { (ContinuousClock.now - startedAt) / .seconds(1) }

  func start() async {
    guard phase == .idle else { return }
    phase = .starting
    errorMessage = nil
    guard await AVAudioApplication.requestRecordPermission() else {
      errorMessage = "Microphone access is off. Turn it on in Settings > Apps > Glasses Cue."
      phase = .idle
      return
    }

    do {
      let transcriber = Transcriber()
      try await transcriber.start(
        onResult: { [weak self] in self?.heard($0, isFinal: $1) },
        onFailure: { [weak self] in self?.note("Transcription stopped: \($0.localizedDescription)") })
      self.transcriber = transcriber

      let stamp = Date.now.formatted(
        .verbatim(
          "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
          timeZone: .current, calendar: .current))
      let folder = URL.documentsDirectory.appending(path: "\(stamp) \(mic.rawValue)")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      self.folder = folder

      report = SessionReport(title: "Audio test \(stamp), \(mic.rawValue)")
      finals = []
      partial = ""
      gapCount = 0
      part = 0
      lastCueAt = 0
      elapsed = 0
      startedAt = .now

      let base = startedAt
      let capture = AudioCapture(
        clock: { (ContinuousClock.now - base) / .seconds(1) },
        onBuffer: { transcriber.append($0) })
      capture.setGateEnabled(muteWhileCueing)
      capture.onLost = { [weak self] reason in MainActor.assumeIsolated { self?.lost(reason) } }
      capture.onMayResume = { [weak self] in MainActor.assumeIsolated { self?.tryResume() } }
      self.capture = capture
      speaker = CueSpeaker(onStart: { capture.cueStarted() }, onEnd: { capture.cueEnded() })

      UIDevice.current.isBatteryMonitoringEnabled = true
      try await openMic()
      note("Phone battery \(battery)")
      phase = .listening
      startTicker()
    } catch {
      errorMessage = error.localizedDescription
      capture?.stop()
      await transcriber?.finish()
      clearSession()
    }
  }

  func stop() async {
    guard isActive, phase != .stopping, phase != .starting else { return }
    phase = .stopping
    ticker?.cancel()
    speaker?.stop()
    let end = now
    capture?.stop()
    await transcriber?.finish()
    keepPartial(at: end)
    report.add(.event, "Phone battery \(battery)", at: end)
    if capture?.writeFailed == true {
      report.add(.event, "Some audio could not be saved", at: end)
    }
    elapsed = end
    gapCount = capture?.continuity.gaps.count ?? 0
    lastReport = saveReport(duration: end)
    clearSession()
  }

  func speakTestCue() {
    guard phase == .listening else { return }
    let cue = "Ask who owns the budget."
    lastCueAt = now
    report.add(.cue, cue, at: now)
    speaker?.speak(cue)
  }

  // MARK: - Private

  private func openMic() async throws {
    guard let capture, let folder else { return }
    part += 1
    route = try await capture.start(mic: mic, recordingTo: folder.appending(path: "audio-\(part).caf"))
    note("Listening on \(route)")
  }

  private func lost(_ reason: String) {
    keepPartial(at: now)
    note("Stopped listening: \(reason)")
    phase = .paused(reason)
  }

  private func tryResume() {
    guard case .paused = phase, !isResuming else { return }
    isResuming = true
    Task {
      defer { isResuming = false }
      do {
        try await openMic()
        if case .paused = phase {
          phase = .listening
        } else {
          // The test was ended while the mic was reopening.
          capture?.stop()
        }
      } catch {
        if case .paused = phase {
          note("Could not resume yet: \(error.localizedDescription)")
        }
      }
    }
  }

  private func heard(_ text: String, isFinal: Bool) {
    guard isFinal else {
      partial = text
      return
    }
    partial = ""
    report.add(.speech, text, at: now)
    finals = report.lines
  }

  private func keepPartial(at time: TimeInterval) {
    report.add(.speech, partial, at: time)
    partial = ""
    finals = report.lines
  }

  private func note(_ text: String) {
    report.add(.event, text, at: now)
    finals = report.lines
  }

  private func startTicker() {
    ticker = Task { [weak self] in
      var ticks = 0
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(200))
        guard let self, !Task.isCancelled else { return }
        elapsed = now
        levelDB = capture?.levelDB ?? -80
        gapCount = capture?.continuity.gaps.count ?? 0
        if cueEveryFiveMinutes, now - lastCueAt >= 300 { speakTestCue() }
        ticks += 1
        // Save every 30 seconds so a crash doesn't lose the run.
        if ticks % 150 == 0 { _ = saveReport(duration: now) }
      }
    }
  }

  private func saveReport(duration: TimeInterval) -> URL? {
    guard let folder, let capture else { return nil }
    let url = folder.appending(path: "report.txt")
    do {
      try report.text(duration: duration, continuity: capture.continuity)
        .write(to: url, atomically: true, encoding: .utf8)
      return url
    } catch {
      errorMessage = "Couldn't save the report: \(error.localizedDescription)"
      return nil
    }
  }

  private func clearSession() {
    ticker?.cancel()
    ticker = nil
    capture = nil
    transcriber = nil
    speaker = nil
    folder = nil
    levelDB = -80
    phase = .idle
  }

  private var battery: String {
    let level = UIDevice.current.batteryLevel
    return level < 0 ? "unknown" : "\(Int((level * 100).rounded()))%"
  }
}

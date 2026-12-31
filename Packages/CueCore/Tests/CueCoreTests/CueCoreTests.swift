import Testing
@testable import CueCore

@Suite struct ContinuityMonitorTests {
  @Test func steadyAudioHasNoGaps() {
    var m = ContinuityMonitor(threshold: 2)
    for i in 1...100 { m.bufferArrived(at: Double(i) * 0.1, duration: 0.1) }
    m.finish(at: 10.5)
    #expect(m.gaps.isEmpty)
    #expect(abs(m.audioSeconds - 10) < 0.001)
  }

  @Test func reportsGapInTheMiddle() {
    var m = ContinuityMonitor(threshold: 2)
    m.bufferArrived(at: 1, duration: 0.1)
    let gap = m.bufferArrived(at: 31, duration: 0.1)
    #expect(gap == .init(start: 1, end: 31))
    #expect(m.gaps.count == 1)
  }

  @Test func catchesAudioThatNeverStartsOrDiesAtTheEnd() {
    var never = ContinuityMonitor(threshold: 2)
    never.finish(at: 60)
    #expect(never.gaps == [.init(start: 0, end: 60)])

    var died = ContinuityMonitor(threshold: 2)
    died.bufferArrived(at: 1, duration: 0.1)
    died.finish(at: 20)
    #expect(died.gaps == [.init(start: 1, end: 20)])
  }

  @Test func outOfOrderTimesDoNotInventGaps() {
    var m = ContinuityMonitor(threshold: 2)
    m.bufferArrived(at: 1, duration: 0.1)
    m.bufferArrived(at: 0.9, duration: 0.1)
    m.bufferArrived(at: 2.95, duration: 0.1)
    #expect(m.gaps.isEmpty)
  }
}

@Suite struct EchoGateTests {
  @Test func silencesDuringSpeechAndTail() {
    var g = EchoGate(tail: 0.5)
    #expect(!g.shouldSilence(at: 0))
    g.speechStarted()
    #expect(g.shouldSilence(at: 100))
    g.speechEnded(at: 101)
    #expect(g.shouldSilence(at: 101.4))
    #expect(!g.shouldSilence(at: 101.6))
  }

  @Test func disabledGateNeverSilences() {
    var g = EchoGate(isEnabled: false)
    g.speechStarted()
    #expect(!g.shouldSilence(at: 1))
  }

  @Test func strayEndDoesNotCloseTheGate() {
    var g = EchoGate(tail: 0.5)
    g.speechEnded(at: 5)
    #expect(!g.shouldSilence(at: 5.1))
  }
}

@Suite struct SessionReportTests {
  @Test func formatsLinesAndGaps() {
    var r = SessionReport(title: "Test")
    r.add(.speech, "  hello there ", at: 5)
    r.add(.cue, "Ask about budget", at: 65)
    r.add(.speech, "   ", at: 70)
    var m = ContinuityMonitor(threshold: 2)
    m.bufferArrived(at: 1, duration: 1)
    m.bufferArrived(at: 11, duration: 1)
    let text = r.text(duration: 3661, continuity: m)
    #expect(r.lines.count == 2)
    #expect(text.contains("Length: 1:01:01"))
    #expect(text.contains("Audio gaps: 1 (10 s total)"))
    #expect(text.contains("00:05  hello there"))
    #expect(text.contains("01:05  [cue] Ask about budget"))
  }
}

import Foundation

/// Everything one test run needs to hand back: settings, events, transcript and gaps.
public struct SessionReport: Sendable {
  public struct Line: Equatable, Sendable {
    public enum Kind: String, Sendable { case speech, cue, event }
    public let time: TimeInterval
    public let kind: Kind
    public let text: String
  }

  public let title: String
  public private(set) var lines: [Line] = []

  public init(title: String) {
    self.title = title
  }

  public mutating func add(_ kind: Line.Kind, _ text: String, at time: TimeInterval) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    lines.append(Line(time: time, kind: kind, text: trimmed))
  }

  public func text(duration: TimeInterval, continuity: ContinuityMonitor) -> String {
    let missing = continuity.gaps.reduce(0) { $0 + $1.duration }
    var out = [
      title,
      "Length: \(Self.clock(duration))",
      "Audio received: \(Self.clock(continuity.audioSeconds))",
      "Audio gaps: \(continuity.gaps.count) (\(Int(missing.rounded())) s total)",
    ]
    out += continuity.gaps.map { "  \(Self.clock($0.start)) to \(Self.clock($0.end))" }
    out.append("")
    out += lines.map { line in
      let label = line.kind == .speech ? "" : "[\(line.kind.rawValue)] "
      return "\(Self.clock(line.time))  \(label)\(line.text)"
    }
    return out.joined(separator: "\n") + "\n"
  }

  public static func clock(_ time: TimeInterval) -> String {
    let total = max(0, Int(time))
    let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
    func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    return h > 0 ? "\(h):\(pad(m)):\(pad(s))" : "\(pad(m)):\(pad(s))"
  }
}

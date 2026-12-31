import CueCore
import SwiftUI

struct ProbeView: View {
  @Bindable var model: ProbeModel

  var body: some View {
    NavigationStack {
      List {
        Section {
          Picker("Microphone", selection: $model.mic) {
            ForEach(MicChoice.allCases) { Text($0.rawValue).tag($0) }
          }
          .pickerStyle(.segmented)
          .disabled(model.isActive)

          Toggle("Ignore mic while a cue plays", isOn: $model.muteWhileCueing)
          Toggle("Speak a test cue every 5 minutes", isOn: $model.cueEveryFiveMinutes)
        }

        Section("Status") {
          LabeledContent("State", value: status)
          if model.isActive {
            if !model.route.isEmpty { Text(model.route).font(.footnote).foregroundStyle(.secondary) }
            ProgressView(value: Double(model.levelDB + 80), total: 80) { Text("Mic level") }
          }
          LabeledContent("Time", value: SessionReport.clock(model.elapsed))
          LabeledContent("Audio gaps", value: "\(model.gapCount)")
          if let error = model.errorMessage {
            Text(error).foregroundStyle(.red)
          }
        }

        Section("Transcript") {
          if model.finals.isEmpty && model.partial.isEmpty {
            Text("Nothing heard yet.").foregroundStyle(.secondary)
          }
          if !model.partial.isEmpty {
            Text(model.partial).foregroundStyle(.secondary)
          }
          ForEach(Array(model.finals.enumerated().reversed()), id: \.offset) { _, line in
            VStack(alignment: .leading) {
              Text(SessionReport.clock(line.time)).font(.caption).foregroundStyle(.secondary)
              Text(line.text).italic(line.kind != .speech)
            }
          }
        }
      }
      .navigationTitle("Audio test")
      .toolbar {
        if let url = model.lastReport, !model.isActive {
          ShareLink("Share report", item: url)
        }
      }
      .safeAreaInset(edge: .bottom) { controls }
    }
  }

  private var controls: some View {
    HStack {
      Button(model.isActive ? "Stop" : "Start") {
        Task { model.isActive ? await model.stop() : await model.start() }
      }
      .buttonStyle(.borderedProminent)
      .tint(model.isActive ? .red : .accentColor)
      .disabled(model.phase == .starting || model.phase == .stopping)

      Button("Speak test cue") { model.speakTestCue() }
        .buttonStyle(.bordered)
        .disabled(model.phase != .listening)
    }
    .controlSize(.large)
    .padding()
    .frame(maxWidth: .infinity)
    .background(.bar)
  }

  private var status: String {
    switch model.phase {
    case .idle: "Ready"
    case .starting: "Starting. The first run downloads Apple's speech model."
    case .listening: "Listening"
    case .paused(let reason): "Paused: \(reason)"
    case .stopping: "Saving"
    }
  }
}

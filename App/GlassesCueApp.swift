import SwiftUI

@main
struct GlassesCueApp: App {
  @State private var model = ProbeModel()

  var body: some Scene {
    WindowGroup {
      ProbeView(model: model)
    }
  }
}

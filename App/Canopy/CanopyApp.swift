import SwiftUI

@main
struct CanopyApp: App {
    @State private var model = CanopyModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            DiagnosticView(model: model)
                .preferredColorScheme(.dark)
                .task { model.start() }
        }
        .onChange(of: phase) { _, new in model.appPhase("\(new)") }
    }
}

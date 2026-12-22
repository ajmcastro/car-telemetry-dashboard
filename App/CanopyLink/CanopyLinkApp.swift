import SwiftUI

@main
struct CanopyLinkApp: App {
    @State private var model = LinkModel()

    var body: some Scene {
        WindowGroup { LinkView(model: model).preferredColorScheme(.dark).task { model.start() } }
    }
}

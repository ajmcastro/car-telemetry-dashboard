import Geo
import SwiftUI

@main
struct CanopyApp: App {
    @State private var cockpit = Cockpit(links: CanopyModel())
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            FrameView(model: cockpit.links)
                .environment(cockpit)
                .task {
                    // For screenshots and tests: -page nav
                    if let p = UserDefaults.standard.string(forKey: "page").flatMap(Page.init) { cockpit.page = p }
                    if let p = UserDefaults.standard.string(forKey: "panel").flatMap(Panel.init) { cockpit.companion = p }
                    cockpit.start()
                    // -hangAfter 15 -hangFor 60
                    let hang = UserDefaults.standard.integer(forKey: "hangAfter")
                    if hang > 0 {
                        Task {
                            try? await Task.sleep(for: .seconds(hang)); cockpit.links.isHung = true
                            try? await Task.sleep(for: .seconds(max(1, UserDefaults.standard.integer(forKey: "hangFor")))); cockpit.links.isHung = false
                        }
                    }
                    // -destination 38.697,-9.42
                    if let d = UserDefaults.standard.string(forKey: "destination")?.split(separator: ",").compactMap({ Double($0) }), d.count == 2 {
                        try? await Task.sleep(for: .seconds(4))
                        await cockpit.route.go(to: Place(name: UserDefaults.standard.string(forKey: "destinationName") ?? "Destination", latitude: d[0], longitude: d[1]), from: cockpit.position?.place ?? .init(38.7139, -9.1334))
                    }
                }
        }
        .onChange(of: phase) { _, new in cockpit.links.appPhase("\(new)") }
    }
}

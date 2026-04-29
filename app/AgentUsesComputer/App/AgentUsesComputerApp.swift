import SwiftUI

@main
struct AgentUsesComputerApp: App {
    @StateObject private var model = AgentPanelModel()

    var body: some Scene {
        MenuBarExtra("Agent", systemImage: "sparkles") {
            AgentPanelView(model: model)
                .frame(width: 440)
        }
        .menuBarExtraStyle(.window)
    }
}

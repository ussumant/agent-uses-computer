import AppKit
import SwiftUI

@main
struct AgentUsesComputerApp: App {
    @StateObject private var model = AgentPanelModel()

    var body: some Scene {
        MenuBarExtra("Agent", systemImage: "sparkles") {
            MenuBarAgentPanelView(model: model)
                .frame(width: 440)
        }
        .menuBarExtraStyle(.window)

        WindowGroup("Agent Uses Computer", id: "agent-panel") {
            AgentPanelView(model: model)
                .frame(width: 460, height: 680)
        }
        .defaultSize(width: 460, height: 680)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit Agent Uses Computer") {
                    NSApp.terminate(nil)
                }
                .keyboardShortcut("q")
            }
        }
    }
}

private struct MenuBarAgentPanelView: View {
    @ObservedObject var model: AgentPanelModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        AgentPanelView(
            model: model,
            openDetachedWindow: {
                openWindow(id: "agent-panel")
                NSApp.activate(ignoringOtherApps: true)
            }
        )
    }
}

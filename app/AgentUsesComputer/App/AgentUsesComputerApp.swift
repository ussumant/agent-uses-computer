import AppKit
import SwiftUI

@main
struct AgentUsesComputerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtra("Agent", systemImage: "sparkles") {
            MenuBarAgentPanelView(model: appDelegate.model)
                .frame(width: 440)
        }
        .menuBarExtraStyle(.window)

        WindowGroup("Agent Uses Computer", id: "agent-panel") {
            AgentPanelView(model: appDelegate.model)
                .frame(width: 460, height: 680)
        }
        .defaultSize(width: 460, height: 680)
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

// MARK: - App delegate (owns floating bar + hotkey)

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    let model: AgentPanelModel
    let bar: BarStateMachine
    private var window: FloatingBarWindow?

    override init() {
        let m = AgentPanelModel()
        self.model = m
        self.bar = BarStateMachine(model: m)
        super.init()
    }

    nonisolated func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            self.installFloatingBar()
        }
    }

    private func installFloatingBar() {
        guard window == nil else { return }
        let view = FloatingBarView(bar: bar) { [weak self] url in
            self?.model.reveal(url)
        }
        let hosted = AnyView(view)
        let win = FloatingBarWindow(rootView: hosted)
        self.window = win

        HotkeyManager.shared.register(onPress: { [weak self] in
            self?.toggleBar()
        })
    }

    private func toggleBar() {
        guard let window else { return }
        window.toggle()
        if window.isVisible {
            bar.show()
        } else {
            bar.hide()
        }
    }
}

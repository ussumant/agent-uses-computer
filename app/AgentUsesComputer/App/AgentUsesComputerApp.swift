import AppKit
import Combine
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

        WindowGroup("auc", id: "agent-panel") {
            AgentPanelView(model: appDelegate.model)
                .frame(width: 460, height: 680)
        }
        .defaultSize(width: 460, height: 680)
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("Quit auc") {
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

// MARK: - App delegate (owns floating bar + hotkey)

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    let model: AgentPanelModel
    let bar: BarStateMachine
    private var window: FloatingBarWindow?
    private var detachedPanelWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    override init() {
        FontRegistrar.registerBundledFonts()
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
        let view = FloatingBarView(
            bar: bar,
            onReveal: { [weak self] url in
                self?.model.reveal(url)
            },
            onOpenPanel: { [weak self] in
                self?.openFullPanel()
            },
            onContentSizeChange: { [weak self] _ in
                self?.window?.refitToContentSoon()
            }
        )
        let hosted = AnyView(view)
        let win = FloatingBarWindow(rootView: hosted)
        self.window = win

        bar.$state
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.window?.refitToContentSoon()
            }
            .store(in: &cancellables)

        let didRegisterHotkey = HotkeyManager.shared.register(onPress: { [weak self] in
            self?.toggleBar()
        })
        if !didRegisterHotkey {
            NSLog("AgentUsesComputer: Ctrl-Space hotkey was unavailable; floating bar remains available from the app session only.")
        }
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

    private func openFullPanel() {
        if detachedPanelWindow == nil {
            let root = AgentPanelView(model: model)
                .frame(width: 460, height: 680)
            let hostingView = NSHostingView(rootView: root)
            let panelWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 680),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            panelWindow.title = "auc"
            panelWindow.contentView = hostingView
            panelWindow.isReleasedWhenClosed = false
            panelWindow.center()
            detachedPanelWindow = panelWindow
        }

        detachedPanelWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

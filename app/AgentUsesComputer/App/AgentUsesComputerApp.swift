import AppKit
import Combine
import SwiftUI

@main
struct AgentUsesComputerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtra("Agent", systemImage: "sparkles") {
            MenuBarAgentPanelView(model: appDelegate.model)
        }
        .menuBarExtraStyle(.menu)
        .commands {
            CommandGroup(replacing: .pasteboard) {
                Button("Cut") {
                    NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("x")

                Button("Copy") {
                    NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("c")

                Button("Paste") {
                    NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("v")

                Button("Select All") {
                    NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("a")
            }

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

    var body: some View {
        Button("Open launcher") {
            NotificationCenter.default.post(name: .openAucLauncher, object: nil)
        }

        Button("Open auc") {
            openPanel()
        }

        Button("Settings") {
            model.isShowingSettings = true
            openPanel()
        }

        Button("Run Onboarding") {
            NotificationCenter.default.post(name: .openAucOnboarding, object: nil)
        }

        Divider()

        Button("Quit auc") {
            NSApp.terminate(nil)
        }
    }

    private func openPanel() {
        NotificationCenter.default.post(name: .openAucPanelWindow, object: nil)
    }
}

private enum AgentWindowMetrics {
    static let width: CGFloat = 1080
    static let height: CGFloat = 720
}

private extension Notification.Name {
    static let openAucPanelWindow = Notification.Name("openAucPanelWindow")
    static let openAucLauncher = Notification.Name("openAucLauncher")
    static let openAucOnboarding = Notification.Name("openAucOnboarding")
}

// MARK: - App delegate (owns launcher, status notch, and hotkey)

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    let model: AgentPanelModel
    let bar: BarStateMachine
    private let demoConfig: DemoReleaseConfig?
    private var window: AUCLauncherWindow?
    private var statusNotch: AUCLauncherWindow?
    private var detachedPanelWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var statusNotchDismissTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    override init() {
        FontRegistrar.registerBundledFonts()
        let config = DemoReleaseConfig.load()
        let m = AgentPanelModel()
        m.configureDemoRelease(config)
        self.model = m
        self.bar = BarStateMachine(model: m)
        self.demoConfig = config
        super.init()
    }

    nonisolated func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            NSApp.setActivationPolicy(.regular)
            self.installLauncherHost()
            self.model.applySeededDemoKeyIfNeeded(self.demoConfig)
            if self.model.shouldPresentOnboarding {
                self.openOnboarding()
            } else {
                self.hideLauncherChrome()
            }
        }
    }

    private func installLauncherHost() {
        guard window == nil else { return }
        self.window = makeLauncherWindow()
        self.statusNotch = makeStatusNotch()

        bar.$state
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.window?.refitToContentSoon()
                self?.syncStatusNotch()
            }
            .store(in: &cancellables)

        let didRegisterHotkey = HotkeyManager.shared.register(onPress: { [weak self] in
            self?.toggleBar()
        })
        if !didRegisterHotkey {
            NSLog("AgentUsesComputer: Ctrl-Space hotkey was unavailable; floating bar remains available from the app session only.")
        }

        NotificationCenter.default.publisher(for: .openAucPanelWindow)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.openFullPanel()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .openAucLauncher)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.toggleBar()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .aucNotchSettingsChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reinstallLauncherHost()
            }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenConfigurationDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        NotificationCenter.default.publisher(for: .openAucOnboarding)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.model.resetOnboardingForCurrentVersion()
                self?.openOnboarding()
            }
            .store(in: &cancellables)
    }

    private func makeLauncherWindow() -> AUCLauncherWindow {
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
        return FloatingBarWindow(rootView: AnyView(view))
    }

    private func makeStatusNotch() -> AUCLauncherWindow? {
        guard model.isNotchLauncherEnabled else { return nil }
        let view = AUCNotchHostView(
            bar: bar,
            onReveal: { [weak self] url in
                self?.model.reveal(url)
            },
            onOpenPanel: { [weak self] in
                self?.openFullPanel()
            }
        )
        return AUCNotchCoordinator(rootView: AnyView(view), displayMode: model.notchDisplayMode)
    }

    private func reinstallLauncherHost() {
        let wasVisible = window?.isVisible == true
        let wasStatusVisible = statusNotch?.isVisible == true
        window?.closeHost()
        statusNotch?.closeHost()
        window = makeLauncherWindow()
        statusNotch = makeStatusNotch()
        if wasVisible {
            showLauncher()
        }
        if wasStatusVisible {
            syncStatusNotch()
        }
    }

    @objc private func screenConfigurationDidChange() {
        window?.refreshPlacement()
        window?.refitToContentSoon()
        statusNotch?.refreshPlacement()
    }

    private func toggleBar() {
        guard let window else { return }
        if shouldRouteHotkeyToNotch {
            window.dismiss()
            statusNotch?.showWithoutActivating()
            NotificationCenter.default.post(name: .expandAucNotch, object: nil)
            statusNotch?.focusForInput()
            return
        }
        if bar.isMinimised {
            bar.show()
            window.showWithoutActivating()
        } else {
            bar.hide()
            window.dismiss()
        }
    }

    private func showLauncher() {
        guard let window else { return }
        bar.show()
        window.showWithoutActivating()
    }

    private func hideLauncherChrome() {
        guard let window else { return }
        bar.hide()
        window.dismiss()
        statusNotch?.showWithoutActivating()
    }

    private func syncStatusNotch() {
        statusNotchDismissTask?.cancel()
        guard let statusNotch else { return }

        switch bar.state {
        case .understanding, .running:
            window?.dismiss()
            statusNotch.showWithoutActivating()
        case .done, .previewReady:
            window?.dismiss()
            statusNotch.showWithoutActivating()
        case .refused:
            window?.dismiss()
            statusNotch.showWithoutActivating()
        case .permissionRequired:
            window?.dismiss()
            statusNotch.showWithoutActivating()
            NotificationCenter.default.post(name: .expandAucNotch, object: nil)
        case .minimised, .idle, .planned, .needsReview:
            statusNotch.showWithoutActivating()
        }
    }

    private var shouldRouteHotkeyToNotch: Bool {
        switch bar.state {
        case .understanding, .running, .permissionRequired, .previewReady, .done, .refused, .planned, .needsReview:
            return statusNotch != nil
        case .minimised, .idle:
            return false
        }
    }

    private func openOnboarding() {
        onboardingWindow?.close()

        let root = AUCOnboardingView(model: model) { [weak self] in
            guard let self else { return }
            self.onboardingWindow?.close()
            self.onboardingWindow = nil
            self.showLauncher()
        }
        let hostingView = NSHostingView(rootView: root)
        let panelWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 480),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panelWindow.title = "AUC setup"
        panelWindow.titleVisibility = .hidden
        panelWindow.titlebarAppearsTransparent = true
        panelWindow.contentView = hostingView
        panelWindow.isReleasedWhenClosed = false
        panelWindow.isMovableByWindowBackground = true
        panelWindow.backgroundColor = .clear
        panelWindow.isOpaque = false
        panelWindow.center()
        onboardingWindow = panelWindow
        panelWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func openFullPanel() {
        if detachedPanelWindow == nil {
            let root = AgentPanelView(model: model, usesFullSizeTitlebar: true)
                .frame(width: AgentWindowMetrics.width, height: AgentWindowMetrics.height)
            let hostingView = NSHostingView(rootView: root)
            let panelWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: AgentWindowMetrics.width, height: AgentWindowMetrics.height),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panelWindow.title = "auc"
            panelWindow.titleVisibility = .hidden
            panelWindow.titlebarAppearsTransparent = true
            panelWindow.contentView = hostingView
            panelWindow.minSize = NSSize(width: 980, height: 660)
            panelWindow.isReleasedWhenClosed = false
            panelWindow.isMovableByWindowBackground = true
            panelWindow.center()
            detachedPanelWindow = panelWindow
        }

        detachedPanelWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

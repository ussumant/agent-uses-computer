import AppKit
import SwiftUI

// Adapted from Boring Notch's fixed notch-window lifecycle.
// See THIRD_PARTY_NOTICES.md for attribution and GPL-3.0 notice.
/// Boring Notch-style lifecycle owner for the notch window.
/// The AppKit host stays fixed at the top of the display; SwiftUI animates inside it.
@MainActor
final class AUCNotchCoordinator: AUCLauncherWindow {
    private let rootView: AnyView
    private var displayMode: AUCNotchDisplayMode
    private var window: AUCNotchWindow?
    private var previousScreenSignature: Set<String> = []
    private var focusObserver: NSObjectProtocol?
    private var localOutsideClickMonitor: Any?
    private var globalOutsideClickMonitor: Any?

    init(rootView: AnyView, displayMode: AUCNotchDisplayMode) {
        self.rootView = rootView
        self.displayMode = displayMode
        self.focusObserver = NotificationCenter.default.addObserver(
            forName: .focusAucNotchWindow,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.focusForInput()
            }
        }
        installOutsideClickMonitors()
    }

    deinit {
        if let focusObserver {
            NotificationCenter.default.removeObserver(focusObserver)
        }
        if let localOutsideClickMonitor {
            NSEvent.removeMonitor(localOutsideClickMonitor)
        }
        if let globalOutsideClickMonitor {
            NSEvent.removeMonitor(globalOutsideClickMonitor)
        }
    }

    var isVisible: Bool {
        window?.isVisible == true
    }

    func updateDisplayMode(_ mode: AUCNotchDisplayMode) {
        displayMode = mode
        adjustWindowPosition(changeAlpha: true)
    }

    func showWithoutActivating() {
        adjustWindowPosition(orderFront: true)
        window?.orderFrontRegardless()
        window?.applyPrivateOverlayPreference()
    }

    func focusForInput() {
        adjustWindowPosition(orderFront: true)
        window?.focusForInput()
    }

    func dismiss() {
        window?.orderOut(nil)
    }

    func refitToContentSoon() {
        guard window?.isVisible == true else { return }
        adjustWindowPosition()
    }

    func refreshPlacement() {
        let signature = currentScreenSignature()
        let screensChanged = signature != previousScreenSignature
        previousScreenSignature = signature
        guard window != nil else { return }
        adjustWindowPosition(changeAlpha: screensChanged)
    }

    func closeHost() {
        window?.detachFromPrivateOverlay()
        window?.orderOut(nil)
        window?.close()
        window = nil
    }

    private func adjustWindowPosition(changeAlpha: Bool = false, orderFront: Bool = false) {
        guard let screen = AUCNotchGeometry.screen(for: displayMode) ?? NSScreen.main ?? NSScreen.screens.first else {
            return
        }

        if window == nil {
            window = createNotchWindow(for: screen)
        }

        guard let window else { return }
        positionWindow(window, on: screen, changeAlpha: changeAlpha)
        if orderFront {
            window.orderFrontRegardless()
        }
        window.applyPrivateOverlayPreference()
    }

    private func createNotchWindow(for screen: NSScreen) -> AUCNotchWindow {
        let notchWindow = AUCNotchWindow(rootView: rootView)
        notchWindow.applyPrivateOverlayPreference()
        positionWindow(notchWindow, on: screen, changeAlpha: true)
        previousScreenSignature = currentScreenSignature()
        return notchWindow
    }

    private func positionWindow(_ window: NSWindow, on screen: NSScreen, changeAlpha: Bool = false) {
        if changeAlpha {
            window.alphaValue = 0
        }

        let screenFrame = screen.frame
        window.setFrameOrigin(
            NSPoint(
                x: screenFrame.origin.x + (screenFrame.width / 2) - (window.frame.width / 2),
                y: screenFrame.origin.y + screenFrame.height - window.frame.height
            )
        )
        window.alphaValue = 1
    }

    private func currentScreenSignature() -> Set<String> {
        Set(
            NSScreen.screens.map { screen in
                let uuid = screen.aucDisplayUUID ?? screen.localizedName
                return "\(uuid)|\(screen.frame.debugDescription)"
            }
        )
    }

    private func installOutsideClickMonitors() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localOutsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            Task { @MainActor in
                self?.handleLocalMouseDown(event)
            }
            return event
        }
        globalOutsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            Task { @MainActor in
                self?.handleGlobalMouseDown()
            }
        }
    }

    private func handleLocalMouseDown(_ event: NSEvent) {
        guard let window, window.isVisible else { return }
        if event.window !== window {
            requestOutsideClickCollapse()
        }
    }

    private func handleGlobalMouseDown() {
        guard let window, window.isVisible else { return }
        if !window.frame.contains(NSEvent.mouseLocation) {
            requestOutsideClickCollapse()
        }
    }

    private func requestOutsideClickCollapse() {
        NotificationCenter.default.post(name: .collapseAucNotchFromOutsideClick, object: nil)
    }
}

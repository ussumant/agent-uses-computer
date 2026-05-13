//
//  FloatingBarWindow.swift
//  AgentUsesComputer
//
//  NSPanel that hosts the FloatingBarView. Non-activating so it doesn't steal
//  focus from the user's active app. Floating window level. Positioned at
//  bottom-center of the active screen.
//

import AppKit
import CoreGraphics
import SwiftUI

@MainActor
final class FloatingBarWindow: NSPanel {
    static let bottomMargin: CGFloat = 96
    private static let horizontalMargin: CGFloat = 16

    init(rootView: AnyView) {
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(x: 0, y: 0, width: 540, height: 80)
        hostingView.autoresizingMask = [.width, .height]

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Panel behavior: floats above other windows and never steals focus.
        self.level                    = .floating
        self.isFloatingPanel          = true
        self.becomesKeyOnlyIfNeeded   = true
        self.hidesOnDeactivate        = false
        self.collectionBehavior       = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque                 = false
        self.backgroundColor          = .clear
        self.hasShadow                = false   // SwiftUI view draws its own shadow
        self.isMovableByWindowBackground = false

        // Hosting view fills the panel
        self.contentView = hostingView

        // Initial position; show-time positioning re-runs this against the
        // frontmost app's display, after SwiftUI has produced a fitting size.
        positionAtBottomCenter(on: targetScreen())
    }

    /// Required for NSPanel: must be true so SwiftUI TextField can accept input.
    override var canBecomeKey: Bool { true }

    /// Don't steal focus on appearance
    override var canBecomeMain: Bool { false }

    /// Position the bar bottom-center of the best target screen.
    func positionAtBottomCenter(on requestedScreen: NSScreen? = nil) {
        let screen = requestedScreen ?? targetScreen()
        guard let screen else { return }

        let panelSize = self.frame.size
        self.setFrame(bottomCenteredFrame(size: panelSize, on: screen), display: true, animate: false)
    }

    func refreshPlacement() {
        positionAtBottomCenter(on: targetScreen())
    }

    /// Show the bar without stealing focus from the active app.
    func showWithoutActivating() {
        let screen = targetScreen()
        resizeToFitContent(recenterOn: screen, animated: false)
        positionAtBottomCenter(on: screen)
        self.orderFrontRegardless()
        // Make the panel key only if needed (so TextField can take input)
        self.makeKey()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resizeToFitContent(recenterOn: screen, animated: true)
        }
    }

    func dismiss() {
        self.orderOut(nil)
    }

    func closeHost() {
        orderOut(nil)
        close()
    }

    /// Toggle visibility.
    func toggle() {
        if self.isVisible {
            dismiss()
        } else {
            showWithoutActivating()
        }
    }

    /// Resize to fit content. Call after content size changes.
    func resizeToFitContent(recenterOn requestedScreen: NSScreen? = nil, animated: Bool = false) {
        guard let host = self.contentView as? NSHostingView<AnyView> else { return }
        let fitting = host.fittingSize
        guard fitting.width > 0, fitting.height > 0 else { return }

        var newFrame = self.frame
        newFrame.size = fitting
        if let screen = requestedScreen ?? targetScreen() {
            newFrame = bottomCenteredFrame(
                size: fitting,
                on: screen
            )
        }

        guard shouldApply(frame: newFrame) else { return }

        if animated, isVisible {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.allowsImplicitAnimation = true
                self.animator().setFrame(newFrame, display: true)
            }
        } else {
            self.setFrame(newFrame, display: true, animate: false)
        }
        contentView?.frame = NSRect(origin: .zero, size: newFrame.size)
    }

    /// SwiftUI can change intrinsic size after the state switch animation begins.
    /// Refit on the next layout turn so the small running pill is centered by the
    /// actual NSPanel frame, not left inside the old full-width search bar frame.
    func refitToContentSoon() {
        guard isVisible else { return }
        let screen = targetScreen()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.resizeToFitContent(recenterOn: screen, animated: true)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.resizeToFitContent(recenterOn: screen, animated: true)
            }
        }
    }

    private func shouldApply(frame newFrame: NSRect) -> Bool {
        abs(newFrame.origin.x - frame.origin.x) > 0.5 ||
            abs(newFrame.origin.y - frame.origin.y) > 0.5 ||
            abs(newFrame.size.width - frame.size.width) > 0.5 ||
            abs(newFrame.size.height - frame.size.height) > 0.5
    }

    private func bottomCenteredFrame(size: CGSize, on screen: NSScreen) -> NSRect {
        // Horizontal centering must use the full screen frame. `visibleFrame`
        // shifts when the Dock is pinned to a screen edge, which makes the bar
        // look visibly off-center even though it is centered in the usable area.
        let horizontalFrame = screen.frame
        let verticalFrame = screen.visibleFrame
        let centeredX = horizontalFrame.midX - size.width / 2
        let minX = horizontalFrame.minX + Self.horizontalMargin
        let maxX = horizontalFrame.maxX - size.width - Self.horizontalMargin
        let x = min(max(centeredX, minX), maxX)
        let y = verticalFrame.minY + Self.bottomMargin
        return NSRect(
            x: x.rounded(),
            y: y.rounded(),
            width: size.width.rounded(),
            height: size.height.rounded()
        )
    }

    private func targetScreen() -> NSScreen? {
        frontmostApplicationScreen()
            ?? screen(containing: NSEvent.mouseLocation)
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    private func frontmostApplicationScreen() -> NSScreen? {
        guard
            let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != NSRunningApplication.current.processIdentifier,
            let windowBounds = frontmostWindowBounds(for: app.processIdentifier),
            let displayID = displayID(containing: windowBounds)
        else {
            return nil
        }
        return NSScreen.screens.first { $0.displayID == displayID }
    }

    private func frontmostWindowBounds(for pid: pid_t) -> CGRect? {
        guard
            let windowInfo = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
            ) as? [[String: Any]]
        else {
            return nil
        }

        for window in windowInfo {
            guard
                (window[kCGWindowOwnerPID as String] as? pid_t) == pid,
                (window[kCGWindowLayer as String] as? Int) == 0,
                let boundsDictionary = window[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary),
                bounds.width > 1,
                bounds.height > 1
            else {
                continue
            }
            return bounds
        }
        return nil
    }

    private func displayID(containing rect: CGRect) -> CGDirectDisplayID? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return nil
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else {
            return nil
        }

        return displays.max { first, second in
            intersectionArea(CGDisplayBounds(first), rect) < intersectionArea(CGDisplayBounds(second), rect)
        }
    }

    private func intersectionArea(_ first: CGRect, _ second: CGRect) -> CGFloat {
        let intersection = first.intersection(second)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }
}

extension FloatingBarWindow: AUCLauncherWindow {}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }
}

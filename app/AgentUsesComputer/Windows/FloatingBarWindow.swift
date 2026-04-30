//
//  FloatingBarWindow.swift
//  AgentUsesComputer
//
//  NSPanel that hosts the FloatingBarView. Non-activating so it doesn't steal
//  focus from the user's active app. Floating window level. Positioned at
//  bottom-center of the active screen.
//

import AppKit
import SwiftUI

@MainActor
final class FloatingBarWindow: NSPanel {
    static let bottomMargin: CGFloat = 96

    init(rootView: AnyView) {
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.translatesAutoresizingMaskIntoConstraints = false

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 80),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Panel behavior — floats above other windows, never steals focus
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

        // Initial position
        positionAtBottomCenter()
    }

    /// Required for NSPanel — must be set true so SwiftUI TextField inside accepts input
    override var canBecomeKey: Bool { true }

    /// Don't steal focus on appearance
    override var canBecomeMain: Bool { false }

    /// Position the bar bottom-center of the screen the cursor is on (or main screen).
    func positionAtBottomCenter() {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return }

        // Use frame, not visibleFrame — we want true bottom of screen, not above dock
        let screenFrame = screen.visibleFrame
        let panelSize = self.frame.size

        let x = screenFrame.midX - panelSize.width / 2
        let y = screenFrame.minY + Self.bottomMargin

        self.setFrameOrigin(NSPoint(x: x, y: y))
    }

    /// Show the bar without stealing focus from the active app.
    func showWithoutActivating() {
        positionAtBottomCenter()
        self.orderFrontRegardless()
        // Make the panel key only if needed (so TextField can take input)
        self.makeKey()
    }

    func dismiss() {
        self.orderOut(nil)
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
    func resizeToFitContent() {
        guard let host = self.contentView as? NSHostingView<AnyView> else { return }
        let fitting = host.fittingSize
        var newFrame = self.frame
        let oldHeight = newFrame.size.height
        newFrame.size = fitting
        // Keep the bar pinned to the same bottom edge
        newFrame.origin.y -= (fitting.height - oldHeight)
        self.setFrame(newFrame, display: true, animate: false)
    }
}

import AppKit
import SwiftUI

// Adapted from Boring Notch's fixed top-center NSPanel host.
// See THIRD_PARTY_NOTICES.md for attribution and GPL-3.0 notice.
@MainActor
final class AUCNotchWindow: NSPanel {
    private let hostingView: NSHostingView<AnyView>
    private var isAttachedToPrivateSpace = false

    init(rootView: AnyView) {
        self.hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: AUCNotchGeometry.windowSize)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.isOpaque = false

        super.init(
            contentRect: NSRect(origin: .zero, size: AUCNotchGeometry.windowSize),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        isOpaque = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        backgroundColor = .clear
        isMovable = false
        level = .mainMenu + 3
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = [
            .fullScreenAuxiliary,
            .stationary,
            .canJoinAllSpaces,
            .ignoresCycle
        ]
        sharingType = .readWrite
        contentView = hostingView
        contentView?.wantsLayer = true
        contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        contentView?.layer?.isOpaque = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func focusForInput() {
        makeKey()
    }

    func applyPrivateOverlayPreference() {
        let shouldAttach = AUCNotchSettingsStore.isPrivateOverlayEnabled()
        if shouldAttach, !isAttachedToPrivateSpace {
            AUCNotchSpaceManager.shared.attach(self)
            isAttachedToPrivateSpace = true
        } else if !shouldAttach, isAttachedToPrivateSpace {
            AUCNotchSpaceManager.shared.detach(self)
            isAttachedToPrivateSpace = false
        }
    }

    func detachFromPrivateOverlay() {
        if isAttachedToPrivateSpace {
            AUCNotchSpaceManager.shared.detach(self)
            isAttachedToPrivateSpace = false
        }
    }
}

import AppKit
import CoreGraphics

extension NSScreen {
    /// Adapted from Boring Notch's NSScreen UUID helper.
    /// Source: https://github.com/TheBoredTeam/boring.notch
    var aucDisplayUUID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let displayID = CGDirectDisplayID(number.uint32Value)
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID) else {
            return nil
        }
        return CFUUIDCreateString(nil, uuid.takeRetainedValue()) as String
    }

    var aucDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }

    static var aucScreenWithMouse: NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
    }
}

enum AUCNotchGeometry {
    static let openSize = CGSize(width: 760, height: 380)
    static let shadowPadding: CGFloat = 24
    static let windowSize = CGSize(width: openSize.width, height: openSize.height + shadowPadding)
    static let closedFallbackHeight: CGFloat = 32
    static let closedFallbackWidth: CGFloat = 185
    static let imaginaryNotchWidth: CGFloat = 220
    static let imaginaryNotchHeight: CGFloat = 34
    static let horizontalMargin: CGFloat = 12

    struct Metrics: Equatable {
        let coreSize: CGSize
        let haloSize: CGSize
        let cornerRadius: CGFloat
        let hasHardwareNotch: Bool

        var compactHeight: CGFloat {
            haloSize.height + 8
        }
    }

    static func screen(for mode: AUCNotchDisplayMode) -> NSScreen? {
        switch mode {
        case .frontmost:
            return frontmostApplicationScreen()
                ?? NSScreen.aucScreenWithMouse
                ?? NSScreen.main
                ?? NSScreen.screens.first
        case .mouse:
            return NSScreen.aucScreenWithMouse
                ?? NSScreen.main
                ?? NSScreen.screens.first
        case .main:
            return NSScreen.main
                ?? NSScreen.screens.first
        }
    }

    static func closedSize(on screen: NSScreen?) -> CGSize {
        metrics(for: screen).coreSize
    }

    static func metrics(for screen: NSScreen?) -> Metrics {
        guard let screen else {
            return metrics(
                screenFrame: .zero,
                visibleFrame: .zero,
                safeAreaTop: 0,
                auxiliaryLeftWidth: nil,
                auxiliaryRightWidth: nil
            )
        }

        return metrics(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryLeftWidth: screen.auxiliaryTopLeftArea?.width,
            auxiliaryRightWidth: screen.auxiliaryTopRightArea?.width
        )
    }

    static func metrics(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryLeftWidth: CGFloat?,
        auxiliaryRightWidth: CGFloat?
    ) -> Metrics {
        let hasAuxiliaryAreas = auxiliaryLeftWidth != nil && auxiliaryRightWidth != nil
        let hasSafeAreaNotch = safeAreaTop > 0
        let hasHardwareNotch = hasAuxiliaryAreas || hasSafeAreaNotch

        let menuBarHeight: CGFloat
        if screenFrame == .zero && visibleFrame == .zero {
            menuBarHeight = 0
        } else {
            menuBarHeight = max(24, screenFrame.maxY - visibleFrame.maxY)
        }

        let inferredWidth: CGFloat
        if
            let left = auxiliaryLeftWidth,
            let right = auxiliaryRightWidth,
            screenFrame.width > 0
        {
            inferredWidth = screenFrame.width - left - right + 4
        } else {
            inferredWidth = imaginaryNotchWidth
        }

        let rawHeight = hasSafeAreaNotch ? max(safeAreaTop, 28) : min(max(menuBarHeight, imaginaryNotchHeight), 40)
        let coreWidth = min(max(inferredWidth, imaginaryNotchWidth), 260)
        let coreHeight = min(max(rawHeight, 30), 42)
        let coreSize = CGSize(width: coreWidth.rounded(), height: coreHeight.rounded())
        let haloInset: CGFloat = hasHardwareNotch ? 8 : 7
        let haloSize = CGSize(
            width: (coreSize.width + haloInset * 2).rounded(),
            height: (coreSize.height + haloInset * 2).rounded()
        )

        return Metrics(
            coreSize: coreSize,
            haloSize: haloSize,
            cornerRadius: min(coreSize.height * 0.46, 18),
            hasHardwareNotch: hasHardwareNotch
        )
    }

    static func topCenteredFrame(size: CGSize, on screen: NSScreen) -> NSRect {
        let screenFrame = screen.frame
        let clampedWidth = min(size.width, screenFrame.width - (horizontalMargin * 2))
        let x = min(
            max(screenFrame.midX - clampedWidth / 2, screenFrame.minX + horizontalMargin),
            screenFrame.maxX - clampedWidth - horizontalMargin
        )
        let y = screenFrame.maxY - size.height
        return NSRect(
            x: x.rounded(),
            y: y.rounded(),
            width: clampedWidth.rounded(),
            height: size.height.rounded()
        )
    }

    private static func frontmostApplicationScreen() -> NSScreen? {
        guard
            let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != NSRunningApplication.current.processIdentifier,
            let windowBounds = frontmostWindowBounds(for: app.processIdentifier),
            let displayID = displayID(containing: windowBounds)
        else {
            return nil
        }
        return NSScreen.screens.first { $0.aucDisplayID == displayID }
    }

    private static func frontmostWindowBounds(for pid: pid_t) -> CGRect? {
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

    private static func displayID(containing rect: CGRect) -> CGDirectDisplayID? {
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

    private static func intersectionArea(_ first: CGRect, _ second: CGRect) -> CGFloat {
        let intersection = first.intersection(second)
        guard !intersection.isNull else { return 0 }
        return intersection.width * intersection.height
    }
}

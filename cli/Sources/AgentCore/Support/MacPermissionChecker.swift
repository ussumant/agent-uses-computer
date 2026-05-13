import Foundation
#if os(macOS)
import ApplicationServices
import Contacts
import CoreGraphics
#endif

public protocol MacPermissionChecker: Sendable {
    var accessibilityTrusted: Bool { get }
    var screenCaptureTrusted: Bool { get }
    var contactsTrusted: Bool { get }
}

public struct LiveMacPermissionChecker: MacPermissionChecker {
    public init() {}

    public var accessibilityTrusted: Bool {
        #if os(macOS)
        AXIsProcessTrusted()
        #else
        false
        #endif
    }

    public var screenCaptureTrusted: Bool {
        #if os(macOS)
        CGPreflightScreenCaptureAccess()
        #else
        false
        #endif
    }

    public var contactsTrusted: Bool {
        #if os(macOS)
        CNContactStore.authorizationStatus(for: .contacts) == .authorized
        #else
        false
        #endif
    }
}

import Foundation

enum AUCNotchDisplayMode: String, CaseIterable, Identifiable {
    case frontmost
    case mouse
    case main

    var id: String { rawValue }

    var label: String {
        switch self {
        case .frontmost:
            return "Frontmost app"
        case .mouse:
            return "Mouse display"
        case .main:
            return "Main display"
        }
    }
}

enum AUCNotchSettingsStore {
    private static let notchEnabledKey = "AgentUsesComputer.notch.enabled.v1"
    private static let privateOverlayEnabledKey = "AgentUsesComputer.notch.privateOverlay.enabled.v1"
    private static let bottomFallbackEnabledKey = "AgentUsesComputer.notch.bottomFallback.enabled.v1"
    private static let displayModeKey = "AgentUsesComputer.notch.displayMode.v1"

    static func isNotchEnabled(defaults: UserDefaults = .standard) -> Bool {
        bool(defaults: defaults, key: notchEnabledKey, defaultValue: true)
    }

    static func setNotchEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: notchEnabledKey)
        NotificationCenter.default.post(name: .aucNotchSettingsChanged, object: nil)
    }

    static func isPrivateOverlayEnabled(defaults: UserDefaults = .standard) -> Bool {
        bool(defaults: defaults, key: privateOverlayEnabledKey, defaultValue: false)
    }

    static func setPrivateOverlayEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: privateOverlayEnabledKey)
        NotificationCenter.default.post(name: .aucNotchSettingsChanged, object: nil)
    }

    static func isBottomFallbackEnabled(defaults: UserDefaults = .standard) -> Bool {
        bool(defaults: defaults, key: bottomFallbackEnabledKey, defaultValue: false)
    }

    static func setBottomFallbackEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: bottomFallbackEnabledKey)
        NotificationCenter.default.post(name: .aucNotchSettingsChanged, object: nil)
    }

    static func displayMode(defaults: UserDefaults = .standard) -> AUCNotchDisplayMode {
        guard
            let rawValue = defaults.string(forKey: displayModeKey),
            let mode = AUCNotchDisplayMode(rawValue: rawValue)
        else {
            return .mouse
        }
        return mode
    }

    static func setDisplayMode(_ mode: AUCNotchDisplayMode, defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: displayModeKey)
        NotificationCenter.default.post(name: .aucNotchSettingsChanged, object: nil)
    }

    private static func bool(defaults: UserDefaults, key: String, defaultValue: Bool) -> Bool {
        guard defaults.object(forKey: key) != nil else { return defaultValue }
        return defaults.bool(forKey: key)
    }
}

extension Notification.Name {
    static let aucNotchSettingsChanged = Notification.Name("AgentUsesComputer.notchSettingsChanged")
}

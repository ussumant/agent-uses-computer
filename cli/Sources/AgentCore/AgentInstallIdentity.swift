import Foundation

public enum AgentInstallIdentity {
    private static let installIDKey = "AgentUsesComputer.installID.v1"

    public static func installID(defaults: UserDefaults = .standard) -> UUID {
        if let stored = defaults.string(forKey: installIDKey),
           let id = UUID(uuidString: stored) {
            return id
        }

        let id = UUID()
        defaults.set(id.uuidString, forKey: installIDKey)
        return id
    }
}

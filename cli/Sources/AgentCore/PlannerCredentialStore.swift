import Foundation
import Security

public enum PlannerCredentialStore {
    private static let service = "com.sumant.AgentUsesComputer.openai"
    private static let apiKeyAccount = "OPENAI_API_KEY"
    private static let demoAPIKey = "AgentUsesComputer.demoOpenAIAPIKey.v1"
    private static let modelKey = "AgentUsesComputer.openAIModel.v1"
    private static let reasoningEffortKey = "AgentUsesComputer.openAIReasoningEffort.v1"

    public static var defaultModel: String {
        "gpt-5.5"
    }

    public static var defaultReasoningEffort: String {
        "medium"
    }

    public static func configuredOpenAIAPIKey(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String? {
        if let environmentKey = environment["OPENAI_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !environmentKey.isEmpty {
            return environmentKey
        }
        if let demoKey = demoOpenAIAPIKey(), !demoKey.isEmpty {
            return demoKey
        }
        return savedOpenAIAPIKey()
    }

    public static func hasConfiguredOpenAIAPIKey(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        checkKeychain: Bool = true
    ) -> Bool {
        if let environmentKey = environment["OPENAI_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !environmentKey.isEmpty {
            return true
        }
        if demoOpenAIAPIKey()?.isEmpty == false {
            return true
        }
        return checkKeychain ? savedOpenAIAPIKey() != nil : false
    }

    public static func activateDemoOpenAIAPIKey(_ key: String, defaults: UserDefaults = .standard) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: demoAPIKey)
        } else {
            defaults.set(trimmed, forKey: demoAPIKey)
        }
    }

    public static func demoOpenAIAPIKey(defaults: UserDefaults = .standard) -> String? {
        let key = defaults.string(forKey: demoAPIKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    public static func resolvedModel(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) -> String {
        if let environmentModel = environment["OPENAI_MODEL"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !environmentModel.isEmpty {
            return environmentModel
        }
        if let storedModel = defaults.string(forKey: modelKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !storedModel.isEmpty {
            return storedModel
        }
        return defaultModel
    }

    public static func saveModel(_ model: String, defaults: UserDefaults = .standard) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == defaultModel {
            defaults.removeObject(forKey: modelKey)
        } else {
            defaults.set(trimmed, forKey: modelKey)
        }
    }

    public static func resolvedReasoningEffort(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) -> String {
        if let environmentReasoning = normalizedReasoningEffort(environment["OPENAI_REASONING_EFFORT"]) {
            return environmentReasoning
        }
        if let storedReasoning = normalizedReasoningEffort(defaults.string(forKey: reasoningEffortKey)) {
            return storedReasoning
        }
        return defaultReasoningEffort
    }

    public static func saveReasoningEffort(_ effort: String, defaults: UserDefaults = .standard) {
        guard let normalized = normalizedReasoningEffort(effort) else {
            defaults.removeObject(forKey: reasoningEffortKey)
            return
        }
        if normalized == defaultReasoningEffort {
            defaults.removeObject(forKey: reasoningEffortKey)
        } else {
            defaults.set(normalized, forKey: reasoningEffortKey)
        }
    }

    private static func normalizedReasoningEffort(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch trimmed {
        case "none", "minimal", "low", "medium", "high", "xhigh":
            return trimmed
        default:
            return nil
        }
    }

    public static func savedOpenAIAPIKey() -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else {
            return nil
        }
        return key
    }

    public static func saveOpenAIAPIKey(_ key: String) throws {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            try deleteOpenAIAPIKey()
            return
        }

        let data = Data(trimmed.utf8)
        var query = baseQuery()
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess {
            return
        }
        guard status == errSecItemNotFound else {
            throw AgentError.executionFailed("Could not update OpenAI key in Keychain: \(status)")
        }

        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(query as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw AgentError.executionFailed("Could not save OpenAI key in Keychain: \(addStatus)")
        }
    }

    public static func deleteOpenAIAPIKey() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AgentError.executionFailed("Could not remove OpenAI key from Keychain: \(status)")
        }
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: apiKeyAccount
        ]
    }
}

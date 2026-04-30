import Foundation

public enum SafetySettingsStore {
    private static let allowedReadRootsKey = "AgentUsesComputer.allowedReadRoots.v1"

    public static func allowedReadRoots(outputRoot: URL) -> [URL] {
        let stored = UserDefaults.standard.stringArray(forKey: allowedReadRootsKey) ?? []
        let roots = stored
            .map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).standardizedFileURL }
            .filter { FileManager.default.fileExists(atPath: $0.path) }

        if roots.isEmpty {
            return defaultAllowedReadRoots(outputRoot: outputRoot)
        }
        return normalized(roots)
    }

    public static func saveAllowedReadRoots(_ roots: [URL]) {
        let paths = normalized(roots).map(\.path)
        UserDefaults.standard.set(paths, forKey: allowedReadRootsKey)
    }

    public static func resetAllowedReadRoots(outputRoot: URL) -> [URL] {
        let roots = defaultAllowedReadRoots(outputRoot: outputRoot)
        saveAllowedReadRoots(roots)
        return roots
    }

    public static func defaultAllowedReadRoots(outputRoot: URL) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return normalized([
            home.appendingPathComponent("Desktop", isDirectory: true),
            home.appendingPathComponent("Documents", isDirectory: true),
            home.appendingPathComponent("Downloads", isDirectory: true),
            outputRoot
        ])
    }

    private static func normalized(_ roots: [URL]) -> [URL] {
        var seen: Set<String> = []
        var result: [URL] = []
        for root in roots.map(\.standardizedFileURL) {
            let path = root.path
            guard !seen.contains(path) else { continue }
            seen.insert(path)
            result.append(root)
        }
        return result
    }
}

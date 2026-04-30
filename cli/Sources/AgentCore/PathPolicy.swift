import Foundation

public struct PathPolicy {
    public let workspaceRoot: URL
    public let outputRoot: URL
    public let readableRoots: [URL]

    public init(workspaceRoot: URL, outputRoot: URL, readableRoots: [URL] = []) {
        self.workspaceRoot = workspaceRoot.standardizedFileURL
        self.outputRoot = outputRoot.standardizedFileURL
        self.readableRoots = readableRoots.map(\.standardizedFileURL)
    }

    public func expandUserPath(_ rawPath: String) -> URL {
        let cleaned = cleanPathToken(rawPath)
        let expanded = (cleaned as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded).standardizedFileURL
    }

    public func requireReadableFolder(_ rawPath: String) throws -> URL {
        let url = expandUserPath(rawPath)

        guard !isSystemPath(url) else {
            throw AgentError.pathNotAllowed("That folder is outside the allowed user workspace: \(url.path)")
        }

        guard isAllowedReadablePath(url) else {
            throw AgentError.pathNotAllowed("That folder is not in the allowed input folders. Add it in Settings > Safety Whitelist: \(url.path)")
        }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw AgentError.invalidPath("Folder does not exist: \(url.path)")
        }

        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw AgentError.invalidPath("Folder is not readable: \(url.path)")
        }

        return url
    }

    public func requireReadableItem(_ rawPath: String) throws -> URL {
        let url = expandUserPath(rawPath)

        guard !isSystemPath(url) else {
            throw AgentError.pathNotAllowed("That path is outside the allowed user workspace: \(url.path)")
        }

        guard isAllowedReadablePath(url) else {
            throw AgentError.pathNotAllowed("That path is not in the allowed input folders. Add it in Settings > Safety Whitelist: \(url.path)")
        }

        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AgentError.invalidPath("Path does not exist: \(url.path)")
        }

        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw AgentError.invalidPath("Path is not readable: \(url.path)")
        }

        return url
    }

    private func isAllowedReadablePath(_ url: URL) -> Bool {
        guard !readableRoots.isEmpty else {
            return true
        }

        let path = url.standardizedFileURL.path
        return readableRoots.contains { root in
            let rootPath = root.standardizedFileURL.path
            return path == rootPath || path.hasPrefix(rootPath + "/")
        }
    }

    public func ensureAllowedOutput(_ url: URL) throws {
        let standardized = url.standardizedFileURL.path
        let allowedRoots = [
            outputRoot.standardizedFileURL.path,
            workspaceRoot.standardizedFileURL.path
        ]

        guard allowedRoots.contains(where: { standardized == $0 || standardized.hasPrefix($0 + "/") }) else {
            throw AgentError.pathNotAllowed("Writes are only allowed under \(outputRoot.path) or \(workspaceRoot.path).")
        }
    }

    public func folderCandidate(in prompt: String) -> String? {
        let natural = prompt.lowercased()
        let patterns = [
            #"(?i)\bin\s+("[^"]+"|'[^']+'|[~\/][^\n]+?)(?=\s+(and|then|into|to|as|with|for|by)\b|\s*$)"#,
            #"(?i)\bfrom\s+("[^"]+"|'[^']+'|[~\/][^\n]+?)(?=\s+(and|then|into|to|as|with|for|by)\b|\s*$)"#
        ]

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
            guard
                let match = regex.firstMatch(in: prompt, range: range),
                let capture = Range(match.range(at: 1), in: prompt)
            else {
                continue
            }

            return cleanPathToken(String(prompt[capture]))
        }

        if let namedCommonFolderSubpath = namedFolderInCommonFolderCandidate(in: prompt) {
            return namedCommonFolderSubpath
        }

        if let commonFolderSubpath = commonFolderSubpathCandidate(in: prompt) {
            return commonFolderSubpath
        }

        if natural.range(of: #"\b((in|from|on)\s+)?(my\s+)?downloads?(\s+folder)?\b"#, options: .regularExpression) != nil {
            return "~/Downloads"
        }
        if natural.range(of: #"\b((in|from|on)\s+)?(my\s+)?desktop(\s+folder)?\b"#, options: .regularExpression) != nil {
            return "~/Desktop"
        }
        if natural.range(of: #"\b((in|from|on)\s+)(my\s+)?(documents|docs)(\s+folder)?\b"#, options: .regularExpression) != nil
            || natural.range(of: #"\bmy\s+(documents|docs)(\s+folder)?\b"#, options: .regularExpression) != nil {
            return "~/Documents"
        }

        return nil
    }

    private func namedFolderInCommonFolderCandidate(in prompt: String) -> String? {
        let patterns = [
            #"(?i)\b(?:in|from|inside|within)\s+(?:the\s+)?([^,\n;]+?)\s+(?:folder|directory)\s+(?:in|on|from)\s+(?:my\s+)?(downloads?|desktop|documents|docs)\b"#,
            #"(?i)\b(?:folder|directory)\s+(?:called|named)\s+(?:the\s+)?([^,\n;]+?)\s+(?:in|on|from)\s+(?:my\s+)?(downloads?|desktop|documents|docs)\b"#
        ]

        let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                continue
            }
            guard
                let match = regex.firstMatch(in: prompt, range: range),
                let folderNameRange = Range(match.range(at: 1), in: prompt),
                let rootRange = Range(match.range(at: 2), in: prompt)
            else {
                continue
            }

            let folderName = cleanRelativeFolderName(String(prompt[folderNameRange]))
            guard !folderName.isEmpty else {
                continue
            }

            return "\(commonFolderBase(for: String(prompt[rootRange])))/\(folderName)"
        }

        return nil
    }

    private func commonFolderSubpathCandidate(in prompt: String) -> String? {
        let pattern = #"(?i)\b(?:in|from|on)?\s*(?:my\s+)?(downloads?|desktop|documents|docs)\s*/\s*([^\n,;]+?)(?=\s+(and|then|into|to|as|with|for|by|zip|compress|archive)\b|[.!?]?\s*$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
        guard
            let match = regex.firstMatch(in: prompt, range: range),
            let rootRange = Range(match.range(at: 1), in: prompt),
            let subpathRange = Range(match.range(at: 2), in: prompt)
        else {
            return nil
        }

        let subpath = cleanPathToken(String(prompt[subpathRange]))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !subpath.isEmpty else {
            return nil
        }

        return "\(commonFolderBase(for: String(prompt[rootRange])))/\(subpath)"
    }

    private func commonFolderBase(for token: String) -> String {
        switch token.lowercased() {
        case "desktop":
            return "~/Desktop"
        case "documents", "docs":
            return "~/Documents"
        default:
            return "~/Downloads"
        }
    }

    private func cleanRelativeFolderName(_ raw: String) -> String {
        var value = cleanPathToken(raw)
        value = value.replacingOccurrences(
            of: #"(?i)^the\s+"#,
            with: "",
            options: .regularExpression
        )
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        return value
    }

    private func cleanPathToken(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        value = value.replacingOccurrences(of: #"(?i)\s+folder\.?$"#, with: "", options: .regularExpression)
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return value
    }

    private func isSystemPath(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let blockedRoots = [
            "/Applications",
            "/Library",
            "/System",
            "/bin",
            "/sbin",
            "/usr"
        ]
        return blockedRoots.contains { path == $0 || path.hasPrefix($0 + "/") }
    }
}

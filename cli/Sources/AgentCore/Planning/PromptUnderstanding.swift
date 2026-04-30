import Foundation

public struct PromptUnderstandingResult: Equatable {
    public let originalPrompt: String
    public let normalizedIntent: String?
    public let confidence: Double
    public let reasons: [String]
    public let resolvedSlots: [String: String]
    public let clarificationRequest: ClarificationRequest?

    public init(
        originalPrompt: String,
        normalizedIntent: String?,
        confidence: Double,
        reasons: [String],
        resolvedSlots: [String: String] = [:],
        clarificationRequest: ClarificationRequest? = nil
    ) {
        self.originalPrompt = originalPrompt
        self.normalizedIntent = normalizedIntent
        self.confidence = min(max(confidence, 0), 1)
        self.reasons = reasons
        self.resolvedSlots = resolvedSlots
        self.clarificationRequest = clarificationRequest
    }
}

public struct FolderSlotCandidate: Identifiable, Equatable {
    public let id: String
    public let url: URL
    public let label: String
    public let appendText: String
    public let confidence: Double
    public let isBroadCommonFolder: Bool

    public init(
        url: URL,
        label: String,
        appendText: String,
        confidence: Double,
        isBroadCommonFolder: Bool = false
    ) {
        self.id = url.standardizedFileURL.path
        self.url = url.standardizedFileURL
        self.label = label
        self.appendText = appendText
        self.confidence = min(max(confidence, 0), 1)
        self.isBroadCommonFolder = isBroadCommonFolder
    }
}

public struct FolderSlotResolution: Equatable {
    public let candidates: [FolderSlotCandidate]
    public let selected: FolderSlotCandidate?
    public let isAmbiguous: Bool

    public init(candidates: [FolderSlotCandidate]) {
        let unique = Self.unique(candidates)
            .sorted {
                if abs($0.confidence - $1.confidence) < 0.001 {
                    return $0.url.path.count > $1.url.path.count
                }
                return $0.confidence > $1.confidence
            }
        self.candidates = unique
        self.selected = unique.first

        if unique.count < 2 {
            self.isAmbiguous = false
        } else if let first = unique.first, let second = unique.dropFirst().first {
            let confidenceGap = first.confidence - second.confidence
            self.isAmbiguous = confidenceGap < 0.15 || (first.isBroadCommonFolder && !second.isBroadCommonFolder)
        } else {
            self.isAmbiguous = false
        }
    }

    private static func unique(_ candidates: [FolderSlotCandidate]) -> [FolderSlotCandidate] {
        var seen: Set<String> = []
        var result: [FolderSlotCandidate] = []
        for candidate in candidates {
            let path = candidate.url.standardizedFileURL.path
            guard !seen.contains(path) else { continue }
            seen.insert(path)
            result.append(candidate)
        }
        return result
    }
}

public struct FolderSlotResolver {
    private let pathPolicy: PathPolicy
    private let readableRoots: [URL]
    private let fileManager: FileManager

    public init(
        pathPolicy: PathPolicy,
        readableRoots: [URL] = [],
        fileManager: FileManager = .default
    ) {
        self.pathPolicy = pathPolicy
        self.readableRoots = readableRoots.map(\.standardizedFileURL)
        self.fileManager = fileManager
    }

    public func resolve(in prompt: String) -> FolderSlotResolution {
        var candidates: [FolderSlotCandidate] = []

        if let existingCandidate = pathPolicy.folderCandidate(in: prompt) {
            candidates.append(contentsOf: candidatesForPathPolicyMatch(existingCandidate))
        }

        candidates.append(contentsOf: commonFolderCandidates(in: prompt))
        candidates.append(contentsOf: bareNamedFolderCandidates(in: prompt))

        return FolderSlotResolution(candidates: candidates.filter {
            folderExists($0.url) && isAllowedReadableCandidate($0.url)
        })
    }

    public func commonFolderOptions() -> [ClarificationOption] {
        commonRoots().prefix(3).map { root in
            ClarificationOption(
                id: "folder-\(root.lastPathComponent.lowercased())",
                label: "Use \(root.lastPathComponent)",
                detail: root.path,
                appendText: appendText(for: root)
            )
        } + [
            ClarificationOption(
                id: "folder-choose",
                label: "Choose folder...",
                detail: "Pick a readable folder",
                appendText: nil,
                kind: .chooseFolder
            )
        ]
    }

    public func clarificationOptions(for resolution: FolderSlotResolution) -> [ClarificationOption] {
        var options = resolution.candidates.prefix(4).map { candidate in
            ClarificationOption(
                id: "folder-\(candidate.id)",
                label: candidate.label,
                detail: candidate.url.path,
                appendText: candidate.appendText
            )
        }
        options.append(ClarificationOption(
            id: "folder-choose",
            label: "Choose folder...",
            detail: "Pick a readable folder",
            appendText: nil,
            kind: .chooseFolder
        ))
        return options
    }

    private func commonFolderCandidates(in prompt: String) -> [FolderSlotCandidate] {
        let lowercased = prompt.lowercased()
        return commonRoots().compactMap { root in
            let name = root.lastPathComponent.lowercased()
            let aliases = name == "documents" ? ["documents", "docs"] : [name]
            guard aliases.contains(where: { alias in
                let escaped = NSRegularExpression.escapedPattern(for: alias)
                return lowercased.range(of: #"\b"# + escaped + #"\b"#, options: .regularExpression) != nil
            }) else {
                return nil
            }
            return FolderSlotCandidate(
                url: root,
                label: root.lastPathComponent,
                appendText: appendText(for: root),
                confidence: 0.72,
                isBroadCommonFolder: true
            )
        }
    }

    private func candidatesForPathPolicyMatch(_ rawCandidate: String) -> [FolderSlotCandidate] {
        let direct = pathPolicy.expandUserPath(rawCandidate)
        var urls = [direct]

        let mappedCommonRootURLs = mappedCommonRootCandidates(for: rawCandidate)
        urls.append(contentsOf: mappedCommonRootURLs)

        return urls.map { url in
            FolderSlotCandidate(
                url: url,
                label: displayLabel(for: url),
                appendText: appendText(for: url),
                confidence: rawCandidate.contains("/") ? 0.94 : 0.72,
                isBroadCommonFolder: isCommonFolder(url)
            )
        }
    }

    private func mappedCommonRootCandidates(for rawCandidate: String) -> [URL] {
        let normalized = rawCandidate.replacingOccurrences(of: "\\", with: "/")
        let commonPrefixes: [(name: String, prefixes: [String])] = [
            ("Desktop", ["~/Desktop", "Desktop"]),
            ("Documents", ["~/Documents", "Documents", "Docs"]),
            ("Downloads", ["~/Downloads", "Downloads"])
        ]

        for common in commonPrefixes {
            for prefix in common.prefixes {
                guard normalized == prefix || normalized.hasPrefix(prefix + "/") else {
                    continue
                }
                let suffix = normalized == prefix ? "" : String(normalized.dropFirst(prefix.count + 1))
                return commonRoots()
                    .filter { $0.lastPathComponent.caseInsensitiveCompare(common.name) == .orderedSame }
                    .map { root in
                        suffix.isEmpty ? root : root.appendingPathComponent(suffix, isDirectory: true)
                    }
            }
        }

        return []
    }

    private func bareNamedFolderCandidates(in prompt: String) -> [FolderSlotCandidate] {
        let names = folderNameHints(in: prompt)
        guard !names.isEmpty else {
            return []
        }

        var candidates: [FolderSlotCandidate] = []
        for root in commonRoots() {
            for name in names {
                let candidate = root.appendingPathComponent(name, isDirectory: true)
                guard folderExists(candidate) else { continue }
                candidates.append(FolderSlotCandidate(
                    url: candidate,
                    label: "\(root.lastPathComponent)/\(name)",
                    appendText: appendText(for: candidate),
                    confidence: 0.78
                ))
            }
        }
        return candidates
    }

    private func folderNameHints(in prompt: String) -> [String] {
        let patterns = [
            #"(?i)\b(?:in|from|inside|within|on)\s+(?:the\s+)?([A-Za-z0-9][A-Za-z0-9 _.-]{1,80})\s+(?:folder|directory)\b"#,
            #"(?i)\band\s+(?:the\s+)?([A-Za-z0-9][A-Za-z0-9 _.-]{1,80})\s+(?:folder|directory)\b"#,
            #"(?i)\b(?:folder|directory)\s+(?:called|named)\s+([A-Za-z0-9][A-Za-z0-9 _.-]{1,80})\b"#
        ]

        var names: [String] = []
        let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: prompt, range: range) {
                guard let capture = Range(match.range(at: 1), in: prompt) else { continue }
                let name = cleanFolderName(String(prompt[capture]))
                if !name.isEmpty {
                    names.append(name)
                }
            }
        }
        var seen: Set<String> = []
        return names.filter { seen.insert($0.lowercased()).inserted }
    }

    private func commonRoots() -> [URL] {
        if !readableRoots.isEmpty {
            let commonNames: Set<String> = ["Desktop", "Documents", "Downloads"]
            let commonRoots = readableRoots.filter { commonNames.contains($0.lastPathComponent) }
            return commonRoots.isEmpty ? readableRoots : commonRoots
        }
        let home = fileManager.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent("Desktop", isDirectory: true),
            home.appendingPathComponent("Documents", isDirectory: true),
            home.appendingPathComponent("Downloads", isDirectory: true)
        ]
    }

    private func folderExists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func isAllowedReadableCandidate(_ url: URL) -> Bool {
        guard !readableRoots.isEmpty else {
            return true
        }
        let path = url.standardizedFileURL.path
        return readableRoots.contains { root in
            let rootPath = root.standardizedFileURL.path
            return path == rootPath || path.hasPrefix(rootPath + "/")
        }
    }

    private func isCommonFolder(_ url: URL) -> Bool {
        commonRoots().contains { $0.standardizedFileURL.path == url.standardizedFileURL.path }
    }

    private func appendText(for url: URL) -> String {
        "in \"\(url.standardizedFileURL.path)\""
    }

    private func displayLabel(for url: URL) -> String {
        let roots = commonRoots()
        for root in roots {
            let rootPath = root.standardizedFileURL.path
            let path = url.standardizedFileURL.path
            if path == rootPath {
                return root.lastPathComponent
            }
            if path.hasPrefix(rootPath + "/") {
                return "\(root.lastPathComponent)/\(String(path.dropFirst(rootPath.count + 1)))"
            }
        }
        return url.lastPathComponent
    }

    private func cleanFolderName(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.replacingOccurrences(of: #"(?i)^the\s+"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"(?i)\s+folder$"#, with: "", options: .regularExpression)
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' /"))
        return value
    }
}

public struct PromptUnderstanding {
    private let folderResolver: FolderSlotResolver

    public init(context: AgentContext) {
        self.folderResolver = FolderSlotResolver(
            pathPolicy: context.pathPolicy,
            readableRoots: context.allowedReadRoots
        )
    }

    public func analyze(prompt: String) -> PromptUnderstandingResult {
        guard isFileWorkflow(prompt) else {
            return PromptUnderstandingResult(
                originalPrompt: prompt,
                normalizedIntent: nil,
                confidence: 0.2,
                reasons: []
            )
        }

        let folderResolution = folderResolver.resolve(in: prompt)
        var missingSlots: [String] = []
        var reasons: [String] = ["The prompt looks like a file workflow."]

        if folderResolution.candidates.isEmpty {
            missingSlots.append("folderPath")
        }
        if !hasFileAction(prompt) {
            missingSlots.append("action")
        }

        if folderResolution.isAmbiguous {
            let request = ClarificationRequest(
                id: "clarify-folder",
                title: "Which folder should I use?",
                message: "I found more than one plausible folder. Pick one before I touch files.",
                missingSlots: ["folderPath"],
                options: folderResolver.clarificationOptions(for: folderResolution)
            )
            return PromptUnderstandingResult(
                originalPrompt: prompt,
                normalizedIntent: "File workflow needs clarification",
                confidence: 0.74,
                reasons: reasons + ["Multiple folder matches were plausible."],
                clarificationRequest: request
            )
        }

        if !missingSlots.isEmpty {
            let request = ClarificationRequest(
                id: "clarify-\(missingSlots.joined(separator: "-"))",
                title: title(for: missingSlots),
                message: "I need one more detail before this can become a safe plan.",
                missingSlots: missingSlots,
                options: options(for: missingSlots)
            )
            return PromptUnderstandingResult(
                originalPrompt: prompt,
                normalizedIntent: "File workflow needs clarification",
                confidence: 0.72,
                reasons: reasons,
                clarificationRequest: request
            )
        }

        var slots: [String: String] = [:]
        if let selected = folderResolution.selected {
            slots["folderPath"] = selected.url.path
            reasons.append("Resolved folder: \(selected.label).")
        }
        return PromptUnderstandingResult(
            originalPrompt: prompt,
            normalizedIntent: "File workflow",
            confidence: 0.9,
            reasons: reasons,
            resolvedSlots: slots
        )
    }

    private func isFileWorkflow(_ prompt: String) -> Bool {
        let lowercased = prompt.lowercased()
        if lowercased.contains("hacker news")
            || lowercased.contains("hackernews")
            || lowercased.range(of: #"\bhn\b"#, options: .regularExpression) != nil {
            return false
        }

        let asksToOpenFolder = PromptParsing.containsAny(["open", "reveal", "show"], in: prompt)
            && PromptParsing.containsAny(["folder", "directory"], in: prompt)
            && !PromptParsing.containsAny(["zip", "archive", "compress", "convert", "pdf", "docx", "largest", "biggest", "heavy", "summarize", "summary"], in: prompt)
        if asksToOpenFolder {
            return false
        }

        return PromptParsing.containsAny(
            ["files", "folder", "directory", "zip", "archive", "compress", "pdf", "pdfs", "docx", "docs", "word documents", "word docs", "summarize", "summary", "extension", "large", "largest", "biggest", "heavy", "fattest", "over"],
            in: prompt
        )
    }

    private func hasFileAction(_ prompt: String) -> Bool {
        PromptParsing.containsAny(
            ["zip", "archive", "compress", "summarize", "summary", "convert", "write", "find", "list", "show", "save", "turn", "make", "export", "pdf", "pdfs"],
            in: prompt
        )
    }

    private func title(for missingSlots: [String]) -> String {
        if missingSlots.contains("folderPath") {
            return "Which folder should I use?"
        }
        if missingSlots.contains("action") {
            return "What should I do with those files?"
        }
        return "I need one more detail"
    }

    private func options(for missingSlots: [String]) -> [ClarificationOption] {
        if missingSlots.contains("folderPath") {
            return folderResolver.commonFolderOptions()
        }
        if missingSlots.contains("action") {
            return [
                ClarificationOption(id: "action-zip", label: "Zip files", appendText: "and zip them"),
                ClarificationOption(id: "action-summary", label: "Summarize files", appendText: "and summarize them"),
                ClarificationOption(id: "action-list", label: "List files", appendText: "and list them")
            ]
        }
        return []
    }
}

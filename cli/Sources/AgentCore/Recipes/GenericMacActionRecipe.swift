import Foundation

public struct GenericMacActionRecipe: Recipe {
    public let name = "GenericMacAction"
    public let descriptor = RecipeDescriptor(
        name: "GenericMacAction",
        displayName: "Generic Mac Action",
        summary: "open safe Mac targets like folders, URLs, web searches, or known apps",
        examples: [
            "open my Downloads folder",
            "open https://example.com",
            "search the web for Swift menu bar app",
            "open Notes"
        ],
        intentKeywords: ["open", "show", "reveal", "visit", "search", "google", "look up", "website", "url", "app", "folder"],
        missingParameterMessage: "Use an open/search request with a folder, URL, search query, or known app name."
    )

    private let knownApps: [String: String] = [
        "calculator": "Calculator",
        "calendar": "Calendar",
        "chrome": "Google Chrome",
        "finder": "Finder",
        "google chrome": "Google Chrome",
        "mail": "Mail",
        "notes": "Notes",
        "preview": "Preview",
        "safari": "Safari",
        "settings": "System Settings",
        "system settings": "System Settings",
        "terminal": "Terminal",
        "textedit": "TextEdit",
        "text edit": "TextEdit",
        "xcode": "Xcode"
    ]

    public init() {}

    public func prepare(prompt: String, context: AgentContext) throws -> PreparedTask? {
        let lowercased = prompt.lowercased()
        guard isGenericIntent(lowercased) else {
            return nil
        }

        if let query = searchQuery(in: prompt), let url = searchURL(for: query) {
            return makeTask(
                prompt: prompt,
                context: context,
                actionKind: "webSearch",
                displayTarget: query,
                targetURL: url,
                inputSummary: ["Search query: \(query)"],
                dryRunSummary: ["Open the default browser with a web search for `\(query)`."]
            )
        }

        if let url = explicitURL(in: prompt) ?? domainURL(in: prompt) {
            return makeTask(
                prompt: prompt,
                context: context,
                actionKind: "openURL",
                displayTarget: url.absoluteString,
                targetURL: url,
                inputSummary: ["URL: \(url.absoluteString)"],
                dryRunSummary: ["Ask macOS to open \(url.absoluteString)."]
            )
        }

        if refersToOutputsFolder(lowercased) {
            return makeTask(
                prompt: prompt,
                context: context,
                actionKind: "openFolder",
                displayTarget: context.outputRoot.path,
                targetURL: context.outputRoot,
                inputSummary: ["Folder: \(context.outputRoot.path)"],
                dryRunSummary: ["Ask Finder to open the managed output folder."]
            )
        }

        if let folderToken = context.pathPolicy.folderCandidate(in: prompt) {
            let folder = try context.pathPolicy.requireReadableFolder(folderToken)
            return makeTask(
                prompt: prompt,
                context: context,
                actionKind: "openFolder",
                displayTarget: folder.path,
                targetURL: folder,
                inputSummary: ["Folder: \(folder.path)"],
                dryRunSummary: ["Ask Finder to open \(folder.path)."]
            )
        }

        if let pathToken = explicitPathTarget(in: prompt) {
            let item = try context.pathPolicy.requireReadableItem(pathToken)
            return makeTask(
                prompt: prompt,
                context: context,
                actionKind: "openPath",
                displayTarget: item.path,
                targetURL: item,
                inputSummary: ["Path: \(item.path)"],
                dryRunSummary: ["Ask macOS to open \(item.path)."]
            )
        }

        if let appName = knownAppName(in: lowercased) {
            return makeTask(
                prompt: prompt,
                context: context,
                actionKind: "openApp",
                displayTarget: appName,
                targetURL: nil,
                appName: appName,
                inputSummary: ["App: \(appName)"],
                dryRunSummary: ["Ask macOS to open \(appName)."]
            )
        }

        throw AgentError.unsupportedPromptWithSuggestion(
            "I can do generic Mac actions when they are safe open/search tasks. Try: `open my Downloads folder`, `open https://example.com`, `search the web for Swift menu bar apps`, or `open Notes`."
        )
    }

    public func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL] {
        guard
            let actionKind = task.metadata["actionKind"],
            let displayTarget = task.metadata["displayTarget"]
        else {
            throw AgentError.executionFailed("Prepared task metadata is missing.")
        }

        emit(TaskEvent(kind: .stageChanged, stage: "Resolve target", message: "Resolved \(displayTarget)", progress: 0.25))
        emit(TaskEvent(kind: .stageChanged, stage: "Open target", message: "Asking macOS to open \(displayTarget)", progress: 0.65))

        if actionKind == "openApp" {
            guard let appName = task.metadata["appName"] else {
                throw AgentError.executionFailed("Prepared app task metadata is missing.")
            }

            let result = try ProcessRunner.run("/usr/bin/open", arguments: ["-a", appName])
            guard result.terminationStatus == 0 else {
                throw AgentError.executionFailed("Could not open \(appName): \(result.standardError)")
            }
        } else {
            guard let target = task.metadata["targetURL"].flatMap(URL.init(string:)) else {
                throw AgentError.executionFailed("Prepared URL task metadata is missing.")
            }
            try context.urlPresenter.open(target)
        }

        emit(TaskEvent(kind: .stageChanged, stage: "Confirm request", message: "macOS accepted the open request", progress: 0.9))
        emit(TaskEvent(
            kind: .verificationPassed,
            stage: "Confirm request",
            message: "macOS accepted the request for \(displayTarget). No files were written.",
            progress: 1.0
        ))
        return []
    }

    private func makeTask(
        prompt: String,
        context: AgentContext,
        actionKind: String,
        displayTarget: String,
        targetURL: URL?,
        appName: String? = nil,
        inputSummary: [String],
        dryRunSummary: [String]
    ) -> PreparedTask {
        var metadata = [
            "actionKind": actionKind,
            "displayTarget": displayTarget
        ]
        if let targetURL {
            metadata["targetURL"] = targetURL.absoluteString
        }
        if let appName {
            metadata["appName"] = appName
        }

        return PreparedTask(
            recipeName: name,
            prompt: prompt,
            inputSummary: inputSummary,
            outputPaths: [],
            dryRunSummary: dryRunSummary,
            safetyWarnings: [
                "Generic Mac action: no files will be written and no verifier-backed artifact will be created.",
                "Allowed generic actions are limited to opening folders, paths, URLs, web searches, and known apps."
            ],
            stageLabels: ["Resolve target", "Open target", "Confirm request"],
            metadata: metadata,
            createdAt: context.dateProvider()
        )
    }

    private func isGenericIntent(_ prompt: String) -> Bool {
        PromptParsing.containsAny(["open", "show", "reveal", "visit", "go to", "search", "google", "look up"], in: prompt)
    }

    private func refersToOutputsFolder(_ prompt: String) -> Bool {
        prompt.contains("output") || prompt.contains("outputs") || prompt.contains("result folder") || prompt.contains("results folder")
    }

    private func searchQuery(in prompt: String) -> String? {
        let patterns = [
            #"(?i)\bsearch\s+(?:the\s+)?(?:web|internet|google)\s+for\s+(.+)$"#,
            #"(?i)\bgoogle\s+(.+)$"#,
            #"(?i)\blook\s+up\s+(.+)$"#
        ]

        for pattern in patterns {
            guard let match = firstCapture(in: prompt, pattern: pattern) else { continue }
            let query = cleanTrailingPunctuation(match)
            if !query.isEmpty {
                return query
            }
        }
        return nil
    }

    private func searchURL(for query: String) -> URL? {
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        return components?.url
    }

    private func explicitURL(in prompt: String) -> URL? {
        guard let match = prompt.range(of: #"https?://[^\s<>"']+"#, options: .regularExpression) else {
            return nil
        }

        let raw = cleanTrailingPunctuation(String(prompt[match]))
        return URL(string: raw)
    }

    private func domainURL(in prompt: String) -> URL? {
        let patterns = [
            #"(?i)\b(?:open|show|visit|go\s+to)\s+([a-z0-9][a-z0-9.-]+\.[a-z]{2,}(?:/[^\s<>"']*)?)"#,
            #"(?i)\b(?:website|url)\s+([a-z0-9][a-z0-9.-]+\.[a-z]{2,}(?:/[^\s<>"']*)?)"#
        ]

        for pattern in patterns {
            guard let match = firstCapture(in: prompt, pattern: pattern) else { continue }
            let raw = cleanTrailingPunctuation(match)
            if let url = URL(string: "https://\(raw)") {
                return url
            }
        }
        return nil
    }

    private func explicitPathTarget(in prompt: String) -> String? {
        let patterns = [
            #"(?i)\b(?:open|show|reveal)\s+("[^"]+"|'[^']+'|[~\/][^\n]+?)(?=\s*$)"#,
            #"(?i)\b(?:open|show|reveal)\s+("[^"]+"|'[^']+'|[~\/]\S+)"#
        ]

        for pattern in patterns {
            guard let match = firstCapture(in: prompt, pattern: pattern) else { continue }
            return cleanTrailingPunctuation(match)
        }
        return nil
    }

    private func knownAppName(in prompt: String) -> String? {
        let cleanedPrompt = prompt
            .replacingOccurrences(of: #"(?i)\b(open|show|launch|start|app|application)\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[^a-z0-9\s]"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let exact = knownApps[cleanedPrompt] {
            return exact
        }

        for (alias, appName) in knownApps.sorted(by: { $0.key.count > $1.key.count }) {
            if prompt.range(of: #"\b\#(NSRegularExpression.escapedPattern(for: alias))\b"#, options: .regularExpression) != nil {
                return appName
            }
        }

        return nil
    }

    private func firstCapture(in prompt: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
        guard
            let match = regex.firstMatch(in: prompt, range: range),
            let capture = Range(match.range(at: 1), in: prompt)
        else {
            return nil
        }

        return String(prompt[capture])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }

    private func cleanTrailingPunctuation(_ value: String) -> String {
        value.trimmingCharacters(in: CharacterSet(charactersIn: " \n\t.,;!?)\"'"))
    }
}

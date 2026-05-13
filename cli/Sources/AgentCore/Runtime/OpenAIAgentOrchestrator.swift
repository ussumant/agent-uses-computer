import Foundation
import PDFKit

public enum AUCToolRisk: String, Codable, Equatable {
    case low
    case medium
    case high
    case confirmationRequired = "confirmation_required"
}

public struct ToolResult: Equatable {
    public let status: String
    public let displayMessage: String
    public let structuredData: [String: JSONValue]
    public let effects: [AgentEffect]
    public let evidence: [AgentEvidence]
    public let artifacts: [URL]
    public let contextItems: [RecentContextItem]
    public let requiresConfirmation: Bool
    public let confirmationPayload: [String: String]
    public let pendingApproval: AgentPendingApproval?

    public init(
        status: String = "ok",
        displayMessage: String,
        structuredData: [String: JSONValue] = [:],
        effects: [AgentEffect] = [],
        evidence: [AgentEvidence] = [],
        artifacts: [URL] = [],
        contextItems: [RecentContextItem] = [],
        requiresConfirmation: Bool = false,
        confirmationPayload: [String: String] = [:],
        pendingApproval: AgentPendingApproval? = nil
    ) {
        self.status = status
        self.displayMessage = displayMessage
        self.structuredData = structuredData
        self.effects = effects
        self.evidence = evidence
        self.artifacts = artifacts
        self.contextItems = contextItems
        self.requiresConfirmation = requiresConfirmation
        self.confirmationPayload = confirmationPayload
        self.pendingApproval = pendingApproval
    }

    var responseObject: [String: JSONValue] {
        responseObject(for: "unknown")
    }

    func responseObject(for toolName: String) -> [String: JSONValue] {
        var object = structuredData
        object["status"] = .string(status)
        object["message"] = .string(displayMessage)
        object["artifacts"] = .array(artifacts.map { .string($0.path) })
        object["context_items"] = .array(contextItems.map { item in
            .object([
                "id": .string(item.id),
                "kind": .string(item.kind.rawValue),
                "label": .string(item.label),
                "value": .string(item.value),
                "path": item.path.map(JSONValue.string) ?? .null
            ])
        })
        object["requires_confirmation"] = .bool(requiresConfirmation)
        object["confirmation_payload"] = .object(confirmationPayload.mapValues(JSONValue.string))
        object["effects"] = .array(normalizedEffects(for: toolName).map(\.jsonValue))
        object["evidence"] = .array(normalizedEvidence(for: toolName).map(\.jsonValue))
        return object
    }

    public func normalizedEffects(for toolName: String) -> [AgentEffect] {
        var values = effects + inferredEffects(for: toolName)
        for artifact in artifacts {
            let path = artifact.path
            if !values.contains(where: { $0.kind == "createdArtifact" && $0.path == path }) {
                values.append(.createdArtifact(path, kind: artifact.pathExtension.lowercased()))
            }
        }
        return values
    }

    public func normalizedEvidence(for toolName: String) -> [AgentEvidence] {
        if !evidence.isEmpty { return evidence }
        var data = structuredData
        data["tool"] = .string(toolName)
        return [AgentEvidence(kind: "toolResult", summary: displayMessage, sourceTool: toolName, data: data)]
    }

    private func inferredEffects(for toolName: String) -> [AgentEffect] {
        switch toolName {
        case "file_open":
            return structuredData.string("path").map { [.openedFile($0)] } ?? []
        case "app_open":
            return structuredData.string("app").map { [.openedApp($0)] } ?? []
        case "browser_open":
            return structuredData.string("url").map { [.openedURL($0)] } ?? []
        case "browser_currentPage":
            return structuredData.string("url").map { [.openedURL($0)] } ?? []
        case "browser_search":
            return structuredData.string("url").map { [AgentEffect(kind: "foundWebResults", url: $0)] } ?? []
        case "web_readPage":
            if let url = structuredData.string("url") {
                return [.readWebPage(
                    url: url,
                    textRef: structuredData.string("text_ref"),
                    title: structuredData.string("title")
                )]
            }
            return []
        case "file_search", "file_stat":
            return structuredData.string("selected_path").map { [.selectedFile($0)] }
                ?? structuredData.string("path").map { [.selectedFile($0)] }
                ?? []
        case "folder_list":
            return structuredData.string("folder").map { [.selectedFolder($0)] } ?? []
        case "file_count":
            if let folder = structuredData.string("folder"), let count = structuredData.int("file_count") {
                return [.countedFiles(folder: folder, count: count)]
            }
            return []
        case "web_download", "browser_download":
            var inferred: [AgentEffect] = []
            if let url = structuredData.string("url"), let path = structuredData.string("path") {
                inferred.append(.downloadedFile(url: url, path: path))
            }
            if let path = structuredData.string("path") {
                inferred.append(.createdArtifact(path, kind: URL(fileURLWithPath: path).pathExtension.lowercased()))
            }
            return inferred
        case "archive_zip", "artifact_writeCsv", "document_convert":
            return structuredData.string("path").map { [.createdArtifact($0, kind: URL(fileURLWithPath: $0).pathExtension.lowercased())] } ?? []
        case "document_extractText":
            if let source = structuredData.string("source_path"), let output = structuredData.string("output_path") {
                return [.extractedText(sourcePath: source, textRef: output)]
            }
            return []
        case "document_summarize":
            if let summary = structuredData.string("summary") {
                let source = contextItems.first(where: { $0.kind == .file || $0.kind == .artifact })?.path
                    ?? structuredData.string("source_path")
                    ?? structuredData.string("path")
                return [.summarizedText(sourcePath: source, summary: summary)]
            }
            return []
        case "document_queryText":
            if let answer = structuredData.string("answer") {
                return [AgentEffect(kind: "queriedText", summary: answer)]
            }
            return []
        case "contact_search":
            return structuredData.string("recipient").map { [.resolvedRecipient($0)] } ?? []
        case "message_prepareSend", "mail_prepareSend":
            if let recipient = structuredData.string("recipient"), let body = structuredData.string("body") {
                return [.preparedSend(recipient: recipient, body: body)]
            }
            return []
        case "message_send_confirmed", "mail_send_confirmed":
            if let recipient = structuredData.string("recipient"), let body = structuredData.string("body") {
                return [.sentMessage(recipient: recipient, body: body)]
            }
            return []
        default:
            return []
        }
    }
}

public struct AUCToolExecutionContext {
    public let request: OpenCodeExecutionRequest
    public let context: AgentContext
    public let store: TaskRecordStore
    public let emit: (TaskEvent) -> Void
    public let scratch: AgentToolScratch
}

public final class AgentToolScratch {
    private var values: [String: String] = [:]

    public init() {}

    public func set(_ value: String, for key: String) {
        values[key] = value
    }

    public func get(_ key: String) -> String? {
        values[key]
    }
}

public protocol AUCTool {
    var name: String { get }
    var description: String { get }
    var inputSchema: [String: Any] { get }
    var risk: AUCToolRisk { get }

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult
}

public enum AgentCompletionVerifier {
    public static func actionKindsRequired(by prompt: String) -> Set<String> {
        let normalized = prompt.lowercased()
        var required = Set<String>()
        if normalized.range(of: #"\b(open|launch|show|preview|reveal)\b"#, options: .regularExpression) != nil {
            required.insert("open")
        }
        if normalized.range(of: #"\b(send|text|imessage|message|email|mail)\b"#, options: .regularExpression) != nil {
            required.insert("send")
        }
        if normalized.range(of: #"\b(download|save)\b"#, options: .regularExpression) != nil
            && normalized.range(of: #"\b(pdf|file|url|link|paper|web|http)\b"#, options: .regularExpression) != nil {
            required.insert("download")
        }
        if normalized.range(of: #"\b(summarize|summarise|summary|read|query|extract|inspect|check the contents)\b"#, options: .regularExpression) != nil {
            required.insert("document")
        }
        if normalized.range(of: #"\b(website|webpage|web page|site|url|link|page|browser|article|blog|post|paper|model|research)\b"#, options: .regularExpression) != nil,
           normalized.range(of: #"\b(summarize|summarise|summary|read|learn|query|inspect|check)\b"#, options: .regularExpression) != nil {
            required.insert("web_read")
        }
        if normalized.range(of: #"\b(count|how many|number of)\b"#, options: .regularExpression) != nil {
            required.insert("count")
        }
        if normalized.range(of: #"\b(search|find|locate)\b"#, options: .regularExpression) != nil {
            required.insert("search")
        }
        if normalized.range(of: #"\b(write|create|make|organize|organise|move|copy|zip|archive|convert)\b"#, options: .regularExpression) != nil {
            required.insert("write")
        }
        return required
    }

    public static func isFollowupOrBlocker(_ answer: String) -> Bool {
        let normalized = answer.lowercased()
        return normalized.contains("?")
            || normalized.contains("please provide")
            || normalized.contains("please clarify")
            || normalized.contains("i need")
            || normalized.contains("cannot")
            || normalized.contains("can't")
            || normalized.contains("not available")
            || normalized.contains("missing")
            || normalized.contains("blocked")
    }

    public static func missingEvidence(
        prompt: String,
        toolNames: [String],
        effects: [AgentEffect] = [],
        awaitingConfirmation: Bool = false
    ) -> [String] {
        let tools = Set(toolNames)
        let requiredKinds = actionKindsRequired(by: prompt)
        var missing: [String] = []
        for kind in requiredKinds {
            switch kind {
            case "open":
                if !effects.contains(where: { ["openedFile", "openedApp", "openedURL", "readWebPage"].contains($0.kind) }),
                   tools.isDisjoint(with: ["file_open", "browser_open", "app_open", "app_control", "shell_run", "applescript_run"]) {
                    missing.append("open")
                }
            case "send":
                if !awaitingConfirmation,
                   !effects.contains(where: { ["preparedSend", "sentMessage"].contains($0.kind) }),
                   tools.isDisjoint(with: ["message_prepareSend", "mail_prepareSend"]) {
                    missing.append("send confirmation")
                }
            case "download":
                if !effects.contains(where: { $0.kind == "downloadedFile" }),
                   tools.isDisjoint(with: ["web_download", "browser_download", "shell_run"]) {
                    missing.append("download")
                }
            case "document":
                let documentEvidenceKinds = requiredKinds.contains("web_read")
                    ? ["extractedText", "summarizedText", "queriedText", "readWebPage"]
                    : ["extractedText", "summarizedText", "queriedText"]
                if !effects.contains(where: { documentEvidenceKinds.contains($0.kind) }),
                   tools.isDisjoint(with: ["document_extractText", "document_summarize", "document_queryText", "spreadsheet_read", "shell_run"]) {
                    missing.append("document read/query")
                }
            case "web_read":
                if !effects.contains(where: { $0.kind == "readWebPage" }),
                   !tools.contains("web_readPage") {
                    missing.append("web page read")
                }
            case "count":
                if !effects.contains(where: { $0.kind == "countedFiles" }), !tools.contains("file_count") {
                    missing.append("count")
                }
            case "search":
                if tools.isDisjoint(with: ["file_search", "browser_search", "contact_search", "browser_extractLinks", "shell_run"]) {
                    missing.append("search")
                }
            case "write":
                if !effects.contains(where: { $0.kind == "createdArtifact" }),
                   tools.isDisjoint(with: ["artifact_writeCsv", "file_createFolder", "file_moveCopy", "archive_zip", "document_convert", "shell_run", "applescript_run"]) {
                    missing.append("write/organize/convert")
                }
            default:
                break
            }
        }
        return missing
    }

    public static func claimEvidenceIssue(
        prompt: String,
        answer: String,
        effects: [AgentEffect],
        awaitingConfirmation: Bool
    ) -> String? {
        guard !isFollowupOrBlocker(answer) else { return nil }
        let normalized = "\(prompt)\n\(answer)".lowercased()
        if normalized.range(of: #"\b(zip|zipped|archive|archived|compressed)\b"#, options: .regularExpression) != nil {
            let hasZip = effects.contains { effect in
                effect.kind == "createdArtifact"
                    && (effect.artifactKind == "zip" || effect.path?.lowercased().hasSuffix(".zip") == true)
            }
            if !hasZip {
                return "AUC cannot claim a compressed/archive output without a verified zip artifact."
            }
        }
        if answer.lowercased().range(of: #"\b(opened|launched|showing|revealed)\b"#, options: .regularExpression) != nil {
            let hasOpen = effects.contains { ["openedFile", "openedApp", "openedURL"].contains($0.kind) }
            if !hasOpen {
                return "AUC cannot claim it opened something without openedFile/openedApp/openedURL evidence."
            }
        }
        if answer.lowercased().range(of: #"\b(downloaded|saved)\b"#, options: .regularExpression) != nil,
           normalized.range(of: #"\b(pdf|file|download|url|paper)\b"#, options: .regularExpression) != nil {
            let hasSavedFile = effects.contains { ["downloadedFile", "createdArtifact"].contains($0.kind) && $0.path != nil }
            if !hasSavedFile {
                return "AUC cannot claim a downloaded/saved file without downloadedFile or createdArtifact evidence."
            }
        }
        if answer.lowercased().range(of: #"\b(sent|delivered)\b"#, options: .regularExpression) != nil {
            let hasSend = effects.contains { $0.kind == "sentMessage" }
            if !hasSend && !awaitingConfirmation {
                return "AUC cannot claim a message was sent without confirmed send evidence."
            }
        }
        return nil
    }

    public static func countEvidenceIssue(prompt: String, answer: String, counts: [Int]) -> String? {
        guard actionKindsRequired(by: prompt).contains("count"),
              !isFollowupOrBlocker(answer) else {
            return nil
        }
        guard !counts.isEmpty else {
            return "AUC needs file_count evidence before answering a count question."
        }
        let answerCounts = integers(in: answer)
        guard !answerCounts.isEmpty else {
            return "AUC counted files but the final answer did not include the exact count."
        }
        guard answerCounts.contains(where: { counts.contains($0) }) else {
            return "AUC count mismatch: final answer said \(answerCounts.map(String.init).joined(separator: ", ")), but file_count returned \(counts.map(String.init).joined(separator: ", "))."
        }
        return nil
    }

    private static func integers(in text: String) -> [Int] {
        let regex = try? NSRegularExpression(pattern: #"(?<![\w.])-?\d+(?![\w.])"#)
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex?.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).flatMap { Int(text[$0]) }
        } ?? []
    }
}

public final class OpenAIAgentOrchestrator: RuntimeTaskExecutor {
    private let endpoint: URL
    private let session: URLSession
    private let tools: [String: any AUCTool]
    private let maxIterations: Int
    private let apiKeyProvider: () -> String?

    public init(
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!,
        session: URLSession = .shared,
        tools: [any AUCTool] = AUCToolRegistry.defaultTools(),
        maxIterations: Int = 8,
        apiKeyProvider: @escaping () -> String? = { PlannerCredentialStore.configuredOpenAIAPIKey() }
    ) {
        self.endpoint = endpoint
        self.session = session
        self.tools = Dictionary(uniqueKeysWithValues: tools.map { ($0.name, $0) })
        self.maxIterations = maxIterations
        self.apiKeyProvider = apiKeyProvider
    }

    public func execute(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        guard let apiKey = apiKeyProvider(), !apiKey.isEmpty else {
            throw AgentError.missingDependency(
                "OpenAI API key is missing. Open Settings, paste your key in OpenAI Runtime, and save it."
            )
        }

        let scratch = AgentToolScratch()
        let activeTools = selectedTools(for: request.prompt)
        let loopState = AgentLoopState(taskID: request.taskID, originalPrompt: request.prompt, activeContext: request.contextItems)
        var input: [[String: Any]] = [
            [
                "role": "system",
                "content": [["type": "input_text", "text": systemPrompt(context: context, state: loopState, activeTools: activeTools)]]
            ],
            [
                "role": "user",
                "content": [["type": "input_text", "text": request.prompt]]
            ]
        ]

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "agent.start",
            message: "OpenAI is choosing AUC tools",
            progress: 0.18,
            contextItems: request.contextItems
        ))

        var lastAnswer = ""
        var accumulatedArtifacts: [URL] = []
        var evidenceToolNames: [String] = []
        var fileCountEvidence: [Int] = []
        for iteration in 0..<maxIterations {
            let response = try await createResponse(input: input, apiKey: apiKey, activeTools: activeTools)
            input.append(contentsOf: response.outputItems)
            if let answer = response.outputText?.trimmingCharacters(in: .whitespacesAndNewlines), !answer.isEmpty {
                lastAnswer = answer
            }

            if response.toolCalls.isEmpty {
                let answer = lastAnswer.isEmpty ? "AUC completed the task." : lastAnswer
                let missingEvidence = AgentCompletionVerifier.missingEvidence(
                    prompt: request.prompt,
                    toolNames: evidenceToolNames,
                    effects: loopState.effects
                )
                if !missingEvidence.isEmpty && !AgentCompletionVerifier.isFollowupOrBlocker(answer) {
                    loopState.finalAnswer = answer
                    loopState.lastVerifiedOutcome = .needsFollowup
                    _ = try? writeState(loopState, outputRoot: request.outputRoot)
                    throw AgentError.verificationFailed(
                        "AUC needs verified tool evidence before completing this action. Missing: \(missingEvidence.joined(separator: ", "))."
                    )
                }
                if let countIssue = AgentCompletionVerifier.countEvidenceIssue(
                    prompt: request.prompt,
                    answer: answer,
                    counts: fileCountEvidence
                ) {
                    loopState.finalAnswer = answer
                    loopState.lastVerifiedOutcome = .failedExecution
                    _ = try? writeState(loopState, outputRoot: request.outputRoot)
                    throw AgentError.verificationFailed(countIssue)
                }
                if let claimIssue = AgentCompletionVerifier.claimEvidenceIssue(
                    prompt: request.prompt,
                    answer: answer,
                    effects: loopState.effects,
                    awaitingConfirmation: false
                ) {
                    loopState.finalAnswer = answer
                    loopState.lastVerifiedOutcome = .failedExecution
                    _ = try? writeState(loopState, outputRoot: request.outputRoot)
                    throw AgentError.verificationFailed(claimIssue)
                }
                loopState.finalAnswer = answer
                loopState.lastVerifiedOutcome = missingEvidence.isEmpty ? .completedVerified : .needsFollowup
                _ = try writeState(loopState, outputRoot: request.outputRoot)
                return RuntimeExecutionResult(
                    answer: answer,
                    artifacts: accumulatedArtifacts.filter(DisplayArtifactResolver.isUserVisibleArtifact),
                    contextItems: loopState.activeContext,
                    verifierMessage: missingEvidence.isEmpty
                        ? "OpenAI agent loop completed with registered AUC tools."
                        : "OpenAI agent loop stopped for follow-up/blocker without falsely completing missing actions.",
                    finalStatus: missingEvidence.isEmpty ? .completedVerified : .needsFollowup
                )
            }

            for call in response.toolCalls {
                var toolName = call.name
                var args = try decodeToolArguments(call.arguments)
                if AgentCompletionVerifier.actionKindsRequired(by: request.prompt).contains("count"),
                   call.name == "file_search" {
                    toolName = "file_count"
                    args = remapSearchArgumentsToCountArguments(args, prompt: request.prompt)
                }
                guard let tool = tools[toolName] else {
                    loopState.events.append(AgentSessionEvent(kind: "tool.unsupported", message: toolName, toolName: toolName))
                    loopState.lastVerifiedOutcome = .blockedCapability
                    _ = try? writeState(loopState, outputRoot: request.outputRoot)
                    throw AgentError.unsupportedPromptWithSuggestion("OpenAI requested unsupported AUC tool `\(toolName)`.")
                }
                let currentRequest = OpenCodeExecutionRequest(
                    taskID: request.taskID,
                    prompt: request.prompt,
                    workingDirectory: request.workingDirectory,
                    outputRoot: request.outputRoot,
                    contextItems: loopState.contextItemsForTools(fallback: request.contextItems),
                    metadata: request.metadata
                )
                let toolContext = AUCToolExecutionContext(
                    request: currentRequest,
                    context: context,
                    store: store,
                    emit: emit,
                    scratch: scratch
                )
                emit(TaskEvent(
                    kind: .stageChanged,
                    stage: toolName,
                    message: tool.description,
                    progress: min(0.25 + (Double(iteration) * 0.08), 0.76),
                    contextItems: loopState.activeContext
                ))
                let result: ToolResult
                do {
                    result = try await tool.execute(input: args, context: toolContext)
                } catch {
                    let requiredKinds = AgentCompletionVerifier.actionKindsRequired(by: request.prompt)
                    let canRecover = toolName == "context_resolveReference"
                        && requiredKinds.intersection(["web_read", "search", "open"]).isEmpty == false
                        && !requiredKinds.contains("send")
                    guard canRecover else {
                        loopState.events.append(AgentSessionEvent(kind: "tool.failed", message: String(describing: error), toolName: toolName))
                        loopState.lastVerifiedOutcome = .failedExecution
                        _ = try? writeState(loopState, outputRoot: request.outputRoot)
                        throw error
                    }
                    let message = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                    let failure = ToolResult(
                        status: "error",
                        displayMessage: message,
                        structuredData: [
                            "error": .string(message),
                            "recoverable": .bool(true)
                        ]
                    )
                    loopState.events.append(AgentSessionEvent(kind: "tool.failed", message: message, toolName: toolName))
                    loopState.appendToolCall(
                        toolName: toolName,
                        arguments: try jsonString(from: args),
                        result: failure
                    )
                    emit(TaskEvent(
                        kind: .stageChanged,
                        stage: toolName,
                        message: message,
                        progress: min(0.28 + (Double(iteration) * 0.08), 0.78),
                        contextItems: loopState.activeContext
                    ))
                    let output = try jsonString(from: failure.responseObject(for: toolName))
                    input.append([
                        "type": "function_call_output",
                        "call_id": call.callID,
                        "output": output
                    ])
                    continue
                }
                evidenceToolNames.append(toolName)
                if toolName == "file_count", let count = result.structuredData.int("file_count") {
                    fileCountEvidence.append(count)
                }
                accumulatedArtifacts.append(contentsOf: result.artifacts)
                loopState.appendToolCall(
                    toolName: toolName,
                    arguments: try jsonString(from: args),
                    result: result
                )
                if !result.contextItems.isEmpty {
                    emit(TaskEvent(
                        kind: .contextUpdated,
                        stage: toolName,
                        message: result.displayMessage,
                        progress: min(0.35 + (Double(iteration) * 0.08), 0.82),
                        artifactPaths: result.artifacts,
                        contextItems: result.contextItems
                    ))
                }

                if result.requiresConfirmation {
                    loopState.pendingConfirmationPayload = result.confirmationPayload
                    loopState.pendingApproval = result.pendingApproval ?? AgentPendingApproval(
                        route: result.confirmationPayload["local.route"] ?? toolName,
                        title: result.displayMessage.components(separatedBy: .newlines).first ?? "Confirm action",
                        payload: result.confirmationPayload
                    )
                    let transcript = try writeState(loopState, outputRoot: request.outputRoot)
                    var metadata = result.confirmationPayload
                    metadata["agent.statePath"] = transcript.path
                    emit(TaskEvent(
                        kind: .confirmationRequired,
                        stage: toolName,
                        message: result.displayMessage,
                        progress: 0.78,
                        artifactPaths: result.artifacts,
                        contextItems: result.contextItems,
                        metadata: metadata
                    ))
                    return RuntimeExecutionResult(
                        answer: result.displayMessage,
                        artifacts: result.artifacts.filter(DisplayArtifactResolver.isUserVisibleArtifact),
                        contextItems: result.contextItems,
                        verifierMessage: "Waiting for explicit confirmation before native send.",
                        awaitingConfirmation: true,
                        finalStatus: .unsafeRequiresConfirmation
                    )
                }

                let output = try jsonString(from: result.responseObject(for: toolName))
                input.append([
                    "type": "function_call_output",
                    "call_id": call.callID,
                    "output": output
                ])
            }
        }

        let fallback = lastAnswer.isEmpty
            ? "I need one more detail or a registered AUC tool that can complete this task."
            : lastAnswer
        loopState.finalAnswer = fallback
        _ = try writeState(loopState, outputRoot: request.outputRoot)
        return RuntimeExecutionResult(
            answer: fallback,
            artifacts: accumulatedArtifacts.filter(DisplayArtifactResolver.isUserVisibleArtifact),
            contextItems: loopState.activeContext,
            verifierMessage: "OpenAI agent loop stopped at the iteration limit.",
            finalStatus: .needsFollowup
        )
    }

    private func mergeContext(existing: [RecentContextItem], incoming: [RecentContextItem]) -> [RecentContextItem] {
        var merged = existing.map { item in
            incoming.contains(where: { $0.kind == item.kind && $0.isActive }) ? item.withActive(false) : item
        }
        var seen = Set(merged.map { "\($0.kind.rawValue):\($0.path ?? $0.value)" })
        for item in incoming {
            let identity = "\(item.kind.rawValue):\(item.path ?? item.value)"
            if let index = merged.firstIndex(where: { "\($0.kind.rawValue):\($0.path ?? $0.value)" == identity }) {
                merged[index] = item
            } else if !seen.contains(identity) {
                merged.append(item)
                seen.insert(identity)
            }
        }
        return Array(merged.suffix(16))
    }

    private func systemPrompt(context: AgentContext, state: AgentSessionState, activeTools: [any AUCTool]) -> String {
        let contextSummary = state.activeContext.prefix(10).map { item in
            let path = item.path.map { " at \($0)" } ?? ""
            let value = item.path == nil && !item.value.isEmpty
                ? "\n  \(item.value)"
                : ""
            return "- \(item.isActive ? "active " : "")\(item.kind.rawValue): \(item.label)\(path)\(value)"
        }.joined(separator: "\n")
        let toolList = activeTools
            .sorted { $0.name < $1.name }
            .map { "- \($0.name): \($0.description)" }
            .joined(separator: "\n")
        let routeHint = efficientRouteHint(for: toolList)
        return """
        You are the AUC native Mac agent orchestrator.
        Choose registered AUC tools to complete the user's task. Do not answer as a detached chatbot when a tool can act.
        Use the smallest evidence-producing tool path. Do not probe broadly when the prompt already names the action, folder, file type, URL, or recipient.
        You may call one or more tools across turns, but each call must move the task closer to completion. Use previous tool outputs as evidence.
        If the user asks for a local/web action, you must use a tool that produces evidence for that action before finalizing.
        Never use file_search as a file count; use file_count.
        Prefer typed tools first. Use shell_run or applescript_run only when typed tools cannot do the job.
        Never invent local action success. If no registered tool can do the task, ask a concise follow-up or explain the missing capability.
        Broad shell and AppleScript tools are guarded by Swift validation; use them only with clear commands/scripts and expect confirmation for risky actions.
        For web downloads, use web_download after you identify a direct downloadable URL. Do not tell the user to press a browser download button when web_download can save the file.
        For papers, prefer direct PDF URLs such as arxiv.org/pdf/... when available.
        Message and Mail sends must use prepare-send tools and wait for Swift confirmation.
        Managed output root: \(context.outputRoot.path)
        Allowed read roots: \(context.allowedReadRoots.map(\.path).joined(separator: ", "))

        Recent context:
        \(contextSummary.isEmpty ? "none" : contextSummary)

        Efficient route hint:
        \(routeHint)

        Registered tools:
        \(toolList)

        Thread blackboard slots:
        \(state.activeSlots.promptSummary.isEmpty ? "none" : state.activeSlots.promptSummary)

        Completion contract:
        Final answers must be backed by tool effects. If you claim a zip/compressed file exists, archive_zip or another artifact-producing tool must have created it. If you claim a count, use file_count and state its exact count. If you claim a file opened, use file_open/app_open/browser_open. If you cannot produce the required effect, ask a concise same-thread follow-up or report the blocker.
        """
    }

    private func createResponse(input: [[String: Any]], apiKey: String, activeTools: [any AUCTool]) async throws -> AgentResponse {
        var body: [String: Any] = [
            "model": PlannerCredentialStore.resolvedModel(),
            "input": input,
            "tools": activeTools
                .sorted { $0.name < $1.name }
                .map { tool in
                    [
                        "type": "function",
                        "name": tool.name,
                        "description": tool.description,
                        "parameters": tool.inputSchema
                    ]
                },
            "tool_choice": "auto"
        ]
        let reasoningEffort = PlannerCredentialStore.resolvedReasoningEffort()
        if reasoningEffort != "none" {
            body["reasoning"] = ["effort": reasoningEffort]
        }

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: urlRequest)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = String(data: data, encoding: .utf8) ?? "OpenAI agent request failed."
            throw AgentError.executionFailed("OpenAI agent request failed: \(message)")
        }
        return try AgentResponse(data: data)
    }

    private func selectedTools(for prompt: String) -> [any AUCTool] {
        if tools.count <= 8 {
            return Array(tools.values)
        }

        let normalized = prompt.lowercased()
        let openIntent = promptContainsAny(normalized, words: ["open", "show", "launch", "preview"])
            || normalized.contains("go to")
        var names = Set([
            "context_resolveReference",
            "file_search",
            "file_open",
            "file_stat"
        ])

        func add(_ toolNames: String...) {
            toolNames.forEach { names.insert($0) }
        }

        if normalized.contains("how many")
            || normalized.contains("number of files")
            || normalized.contains("count files")
            || normalized.contains("file count") {
            names = ["file_count", "folder_list", "file_stat"]
            if promptContainsAny(normalized, words: ["this", "it", "current", "that"]) {
                names.insert("context_resolveReference")
            }
        } else if promptContainsAny(normalized, words: ["download"]) || normalized.contains("save the pdf") || normalized.contains("save pdf") {
            add("browser_search", "browser_extractLinks", "browser_open", "browser_download", "web_download")
        } else if normalized.contains("summarize") || normalized.contains("summary") || normalized.contains("read") || normalized.contains("learn") || normalized.contains("query") || normalized.contains("extract") || normalized.contains("inspect") || normalized.contains("contents") || normalized.contains("content") || normalized.contains("check") {
            add("document_extractText", "document_queryText", "document_summarize", "spreadsheet_read")
            if normalized.range(of: #"\b(website|webpage|web page|site|url|link|page|browser|article|blog|post|paper|model|research)\b"#, options: .regularExpression) != nil {
                add("browser_currentPage", "browser_open", "browser_extractLinks", "browser_search", "web_readPage")
            }
            if normalized.contains("send") || normalized.contains("imessage") || normalized.contains("message") || normalized.contains("email") || normalized.contains("mail") {
                add("contact_search", "message_prepareSend", "mail_prepareSend")
            }
        } else if !openIntent && (normalized.contains("send") || normalized.contains("imessage") || normalized.contains("message") || normalized.contains("email") || normalized.contains("mail")) {
            add("document_extractText", "document_summarize", "contact_search", "message_prepareSend", "mail_prepareSend")
        } else if openIntent {
            add("app_open", "browser_open", "folder_list")
        } else if normalized.contains("list") || normalized.contains("folder") {
            add("folder_list", "file_count")
        } else if normalized.contains("convert") || normalized.contains("docx") || normalized.contains("word") {
            add("document_extractText", "document_convert")
        } else if normalized.contains("zip") || normalized.contains("archive") {
            add("archive_zip", "folder_list")
        } else if normalized.contains("csv") {
            add("artifact_writeCsv", "spreadsheet_read", "document_extractText")
        } else if normalized.contains("click") || normalized.contains("type") || normalized.contains("ui") || normalized.contains("screen") {
            add("ui_observe", "ui_click", "ui_type", "app_control")
        } else if normalized.contains("shell") || normalized.contains("terminal") || normalized.contains("script") || normalized.contains("command") {
            add("shell_plan", "shell_run", "applescript_plan", "applescript_run")
        } else {
            add("browser_search", "browser_currentPage", "web_readPage", "document_extractText", "document_summarize", "message_prepareSend", "mail_prepareSend")
        }

        let selected = names.compactMap { tools[$0] }
        return selected.isEmpty ? Array(tools.values) : selected
    }

    private func efficientRouteHint(for toolList: String) -> String {
        if toolList.contains("file_count") && !toolList.contains("web_download") {
            return "For count questions, call file_count once with the target folder and recursive=false unless the user explicitly asks for subfolders. Final count must match tool output."
        }
        if toolList.contains("web_download") {
            return "For download tasks, search only if no direct URL is known, extract/select the direct downloadable link, then call web_download once and verify the saved artifact."
        }
        if toolList.contains("message_prepareSend") || toolList.contains("mail_prepareSend") {
            return "For send tasks, gather or generate the exact body first, then call the prepare-send tool exactly once. Never final-answer as a draft."
        }
        if toolList.contains("web_readPage") {
            return "For web reading tasks, resolve the active browser/page URL or search for a specific result, call web_readPage to get readable page evidence, then summarize from that evidence. Opening a search page alone is not completion."
        }
        if toolList.contains("document_summarize") || toolList.contains("document_queryText") {
            return "For document tasks, resolve the active file if needed, extract text once, then summarize or query that extracted evidence."
        }
        return "Choose the shortest safe typed-tool route. If the required capability is missing, ask one concise follow-up instead of exploring unrelated tools."
    }

    private func decodeToolArguments(_ raw: String) throws -> [String: JSONValue] {
        guard let data = raw.data(using: .utf8), !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return [:]
        }
        return try JSONDecoder().decode([String: JSONValue].self, from: data)
    }

    private func writeState(_ state: AgentLoopState, outputRoot: URL) throws -> URL {
        let directory = outputRoot.appendingPathComponent("agent-runs", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(state.taskID.uuidString).json")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: url, options: [.atomic])
        return url
    }
}

private struct AgentToolCall: Equatable {
    let callID: String
    let name: String
    let arguments: String
}

private struct AgentResponse {
    let outputItems: [[String: Any]]
    let outputText: String?
    let toolCalls: [AgentToolCall]

    init(data: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let output = root["output"] as? [[String: Any]] else {
            throw AgentError.executionFailed("OpenAI agent response did not include output items.")
        }
        outputItems = output
        var texts: [String] = []
        var calls: [AgentToolCall] = []
        Self.walk(output, texts: &texts, calls: &calls)
        outputText = texts.first
        toolCalls = calls
    }

    private static func walk(_ value: Any, texts: inout [String], calls: inout [AgentToolCall]) {
        if let object = value as? [String: Any] {
            if object["type"] as? String == "output_text",
               let text = object["text"] as? String {
                texts.append(text)
            }
            if object["type"] as? String == "function_call",
               let name = object["name"] as? String {
                let callID = (object["call_id"] as? String) ?? (object["id"] as? String) ?? UUID().uuidString
                let arguments = (object["arguments"] as? String) ?? "{}"
                calls.append(AgentToolCall(callID: callID, name: name, arguments: arguments))
            }
            for child in object.values {
                walk(child, texts: &texts, calls: &calls)
            }
        } else if let array = value as? [Any] {
            for child in array {
                walk(child, texts: &texts, calls: &calls)
            }
        }
    }
}

public enum AUCToolRegistry {
    public static func defaultTools() -> [any AUCTool] {
        [
            ContextResolveReferenceTool(),
            FileSearchTool(),
            FolderListTool(),
            FileCountTool(),
            FileStatTool(),
            FileMoveCopyTool(),
            FileOpenTool(),
            BrowserSearchTool(),
            BrowserOpenTool(),
            BrowserCurrentPageTool(),
            BrowserExtractLinksTool(),
            WebReadPageTool(),
            BrowserDownloadTool(),
            WebDownloadTool(),
            AppOpenTool(),
            AppControlTool(),
            DocumentExtractTextTool(),
            DocumentSummarizeTool(),
            DocumentQueryTextTool(),
            DocumentConvertTool(),
            SpreadsheetReadTool(),
            ArtifactWriteCSVTool(),
            FileCreateFolderTool(),
            ArchiveZipTool(),
            ShellPlanTool(),
            ShellRunTool(),
            AppleScriptPlanTool(),
            AppleScriptRunTool(),
            ContactSearchTool(),
            UIObserveTool(),
            UIClickTool(),
            UITypeTool(),
            MessagePrepareSendTool(),
            MailPrepareSendTool()
        ]
    }
}

private struct ContextResolveReferenceTool: AUCTool {
    let name = "context_resolveReference"
    let description = "Resolve words like this, it, current, selected, or opened to the active AUC context item."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "reference": stringSchema("Reference phrase such as this file or current PDF."),
        "kind": stringSchema("Optional preferred context kind, such as file, artifact, recipient, or browserObservation.")
    ])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let preferredKind = input.string("kind")?.lowercased()
        let reference = input.string("reference") ?? ""
        let requestItem = context.request.contextItems.first(where: { matches($0, preferredKind: preferredKind, reference: reference, allowNamedMismatch: false) })
        let canUseGlobalFallback = allowsGlobalFallback(reference: reference, prompt: context.request.prompt)
        let storedItem = canUseGlobalFallback
            ? try await context.store.mostRecentContextItem(where: { matches($0, preferredKind: preferredKind, reference: reference, allowNamedMismatch: false) })
            : nil
        if let item = requestItem ?? storedItem {
            return ToolResult(
                displayMessage: "Resolved context: \(item.label)",
                structuredData: item.path.map { ["path": .string($0), "label": .string(item.label)] } ?? ["label": .string(item.label)],
                contextItems: [item.withActive(true)]
            )
        }
        throw AgentError.invalidPrompt("I do not have active context for that reference yet.")
    }

    private func matches(_ item: RecentContextItem, preferredKind: String?, reference: String, allowNamedMismatch: Bool) -> Bool {
        guard item.kind.canBecomeActiveContext else { return false }
        let inferredKind = inferredContextKind(from: reference)
        if let inferredKind, preferredKind?.isEmpty != false, item.kind != inferredKind {
            return false
        }
        guard let preferredKind, !preferredKind.isEmpty else {
            return allowNamedMismatch || referenceMatches(item, reference: reference)
        }
        if preferredKind == "file" {
            guard item.kind == .file || item.kind == .artifact else { return false }
            return allowNamedMismatch || referenceMatches(item, reference: reference)
        }
        if ["url", "web", "page", "website", "webpage", "browser", "browserobservation"].contains(preferredKind) {
            guard item.kind == .browserObservation else { return false }
            return allowNamedMismatch || referenceMatches(item, reference: reference)
        }
        guard item.kind.rawValue.lowercased() == preferredKind else { return false }
        return allowNamedMismatch || referenceMatches(item, reference: reference)
    }

    private func inferredContextKind(from reference: String) -> RecentContextKind? {
        let normalized = reference.lowercased()
        if normalized.range(of: #"\b(website|webpage|web page|site|url|link|page|browser|tab|article|blog|post)\b"#, options: .regularExpression) != nil {
            return .browserObservation
        }
        if normalized.range(of: #"\b(recipient|contact|person)\b"#, options: .regularExpression) != nil {
            return .recipient
        }
        if normalized.range(of: #"\b(folder|directory)\b"#, options: .regularExpression) != nil {
            return .folder
        }
        return nil
    }

    private func referenceMatches(_ item: RecentContextItem, reference: String) -> Bool {
        let tokens = meaningfulReferenceTokens(reference)
        guard !tokens.isEmpty else { return true }
        let haystack = [item.label, item.value, item.path ?? "", item.source]
            .joined(separator: " ")
            .lowercased()
        if item.kind == .recipient, tokens.contains(where: { $0.rangeOfCharacter(from: .letters) != nil }) {
            return tokens.allSatisfy { haystack.contains($0) }
        }
        return tokens.allSatisfy { haystack.contains($0) }
    }

    private func meaningfulReferenceTokens(_ reference: String) -> [String] {
        let generic: Set<String> = [
            "this", "that", "it", "current", "active", "selected", "opened", "latest", "recent",
            "file", "pdf", "document", "folder", "recipient", "person", "contact", "website", "webpage",
            "site", "url", "link", "page", "browser", "tab", "article", "blog", "post", "the", "a", "an"
        ]
        return reference
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !generic.contains($0) }
    }

    private func allowsGlobalFallback(reference: String, prompt: String) -> Bool {
        let combined = "\(reference) \(prompt)".lowercased()
        return combined.range(of: #"\b(latest|recent|last|previous|last thing|most recent)\b"#, options: .regularExpression) != nil
    }
}

private struct FileSearchTool: AUCTool {
    let name = "file_search"
    let description = "Search allowed local folders for files matching query, extension, and recency constraints."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "folderPath": stringSchema("Folder path, for example ~/Downloads."),
        "query": stringSchema("Filename query such as northstar."),
        "extension": stringSchema("Optional extension without dot, such as pdf."),
        "ordering": stringSchema("Optional ordering, usually latest.")
    ])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let folder = folderURL(input.string("folderPath")) ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        let query = input.string("query") ?? ""
        let ext = input.string("extension")?.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        let ordering = input.string("ordering") ?? ""
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || ext?.isEmpty == false
            || ordering.lowercased().contains("latest")
            || ordering.lowercased().contains("recent") else {
            throw AgentError.invalidPrompt("file_search needs a filename query, extension, or recency constraint. Use file_count for count questions.")
        }
        let results = try searchFiles(in: folder, query: query, ext: ext, ordering: ordering)
        guard let first = results.first else {
            throw AgentError.invalidPrompt("No matching files found in \(folder.path).")
        }
        let items = results.prefix(5).map { file in
            RecentContextItem(
                id: "file:\(file.path)",
                kind: .file,
                label: file.lastPathComponent,
                value: file.path,
                path: file.path,
                source: "found by auc agent",
                confidence: file == first ? 0.96 : 0.75,
                supportedActions: ["open", "summarize", "query", "send"],
                isActive: file == first
            )
        }
        return ToolResult(
            displayMessage: "Found \(first.lastPathComponent)",
            structuredData: [
                "selected_path": .string(first.path),
                "matches": .array(results.prefix(8).map { .string($0.path) }),
                "returned_count": .number(Double(min(results.count, 8))),
                "total_count": .number(Double(results.count)),
                "truncated": .bool(results.count > 8)
            ],
            contextItems: items
        )
    }
}

private struct FolderListTool: AUCTool {
    let name = "folder_list"
    let description = "List files in a local folder with names, paths, sizes, and modification dates."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "folderPath": stringSchema("Folder path, for example ~/Downloads."),
        "limit": stringSchema("Optional maximum number of entries. Defaults to 100.")
    ])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let folder = try readableFolder(input.string("folderPath"), context: context)
        let limit = max(1, min(input.int("limit") ?? 100, 500))
        let entries = try FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let visible = Array(entries.prefix(limit))
        let objects = visible.map { url -> JSONValue in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
            return .object([
                "name": .string(url.lastPathComponent),
                "path": .string(url.path),
                "kind": .string(values?.isDirectory == true ? "folder" : "file"),
                "bytes": .number(Double(values?.fileSize ?? 0)),
                "modified": .string(values?.contentModificationDate.map { ISO8601DateFormatter().string(from: $0) } ?? "")
            ])
        }
        let item = RecentContextItem(
            id: "folder:\(folder.path)",
            kind: .folder,
            label: folder.lastPathComponent.isEmpty ? folder.path : folder.lastPathComponent,
            value: folder.path,
            path: folder.path,
            source: "listed by auc agent",
            confidence: 0.95,
            supportedActions: ["list", "count", "search"],
            isActive: true
        )
        return ToolResult(
            displayMessage: "Listed \(visible.count) of \(entries.count) item(s) in \(folder.lastPathComponent)",
            structuredData: [
                "folder": .string(folder.path),
                "returned_count": .number(Double(visible.count)),
                "total_count": .number(Double(entries.count)),
                "truncated": .bool(entries.count > visible.count),
                "entries": .array(objects)
            ],
            contextItems: [item]
        )
    }
}

private struct FileCountTool: AUCTool {
    let name = "file_count"
    let description = "Count files in a local folder. Use this for how many/count questions; do not infer counts from file_search."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "folderPath": stringSchema("Folder path, for example ~/Downloads."),
        "extension": stringSchema("Optional extension without dot."),
        "recursive": stringSchema("Whether to count recursively. Defaults to true.")
    ])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let folder = try readableFolder(input.string("folderPath"), context: context)
        let ext = input.string("extension")?.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        let recursive = input.bool("recursive", default: promptImpliesRecursive(context.request.prompt))
        let files = try filesInFolder(folder, recursive: recursive)
            .filter { ext?.isEmpty != false || $0.pathExtension.lowercased() == ext }
        let item = RecentContextItem(
            id: "folder:\(folder.path)",
            kind: .folder,
            label: folder.lastPathComponent,
            value: folder.path,
            path: folder.path,
            source: "counted by auc agent",
            confidence: 0.95,
            supportedActions: ["list", "count", "search"],
            isActive: true
        )
        return ToolResult(
            displayMessage: "Counted \(files.count) file(s) in \(folder.lastPathComponent)",
            structuredData: [
                "folder": .string(folder.path),
                "file_count": .number(Double(files.count)),
                "recursive": .bool(recursive),
                "extension": ext.map(JSONValue.string) ?? .null
            ],
            contextItems: [item]
        )
    }
}

private struct FileStatTool: AUCTool {
    let name = "file_stat"
    let description = "Inspect one local file or folder and return kind, size, and modification metadata."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "path": stringSchema("File or folder path to inspect.")
    ], required: ["path"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let url = expandUserPath(try requiredString("path", input: input)).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AgentError.invalidPath("Path does not exist: \(url.path)")
        }
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
        let kind: RecentContextKind = values.isDirectory == true ? .folder : .file
        let item = RecentContextItem(
            id: "\(kind.rawValue):\(url.path)",
            kind: kind,
            label: url.lastPathComponent,
            value: url.path,
            path: url.path,
            source: "statted by auc agent",
            confidence: 0.95,
            supportedActions: values.isDirectory == true ? ["list", "count", "search"] : ["open", "summarize", "query"],
            isActive: true
        )
        return ToolResult(
            displayMessage: "\(url.lastPathComponent): \(values.isDirectory == true ? "folder" : "file")",
            structuredData: [
                "path": .string(url.path),
                "kind": .string(values.isDirectory == true ? "folder" : "file"),
                "bytes": .number(Double(values.fileSize ?? 0)),
                "modified": .string(values.contentModificationDate.map { ISO8601DateFormatter().string(from: $0) } ?? "")
            ],
            contextItems: [item]
        )
    }
}

private struct FileMoveCopyTool: AUCTool {
    let name = "file_moveCopy"
    let description = "Prepare a local file move or copy. Mutating file operations require explicit confirmation."
    let risk: AUCToolRisk = .confirmationRequired
    let inputSchema: [String: Any] = objectSchema([
        "operation": stringSchema("copy or move."),
        "sourcePath": stringSchema("Existing source path."),
        "destinationPath": stringSchema("Destination path.")
    ], required: ["operation", "sourcePath", "destinationPath"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let operation = try requiredString("operation", input: input).lowercased()
        guard ["copy", "move"].contains(operation) else {
            throw AgentError.invalidPrompt("file_moveCopy operation must be copy or move.")
        }
        let source = expandUserPath(try requiredString("sourcePath", input: input)).standardizedFileURL
        let destination = expandUserPath(try requiredString("destinationPath", input: input)).standardizedFileURL
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw AgentError.invalidPath("Source path does not exist: \(source.path)")
        }
        return ToolResult(
            status: "requires_confirmation",
            displayMessage: "\(operation.capitalized) \(source.lastPathComponent) to \(destination.path)?",
            structuredData: [
                "operation": .string(operation),
                "source_path": .string(source.path),
                "destination_path": .string(destination.path)
            ],
            requiresConfirmation: true,
            confirmationPayload: [
                "local.route": "file_moveCopy",
                "local.operation": operation,
                "local.sourcePath": source.path,
                "local.destinationPath": destination.path,
                "local.normalizedPrompt": context.request.prompt
            ]
        )
    }
}

private struct FileOpenTool: AUCTool {
    let name = "file_open"
    let description = "Ask macOS to open a local file, optionally in a named app."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema([
        "path": stringSchema("File path to open. Use a resolved path from context or file.search."),
        "app": stringSchema("Optional app name, such as Preview.")
    ], required: ["path"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let path = try requiredString("path", input: input)
        let file = expandUserPath(path)
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw AgentError.invalidPrompt("File does not exist at \(file.path).")
        }
        let args = input.string("app").flatMap { $0.isEmpty ? nil : $0 }.map { ["-a", $0, file.path] } ?? [file.path]
        let result = try ProcessRunner.run("/usr/bin/open", arguments: args)
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("macOS could not open \(file.lastPathComponent): \(result.standardError)")
        }
        let item = RecentContextItem(
            id: "file:\(file.path)",
            kind: .file,
            label: file.lastPathComponent,
            value: file.path,
            path: file.path,
            source: "opened by auc agent",
            confidence: 0.98,
            supportedActions: ["open", "summarize", "query", "send"],
            isActive: true
        )
        return ToolResult(
            displayMessage: "Opened \(file.lastPathComponent)",
            structuredData: ["path": .string(file.path)],
            contextItems: [item]
        )
    }
}

private struct BrowserSearchTool: AUCTool {
    let name = "browser_search"
    let description = "Search the web and return structured result URLs; also opens the search in the default browser for visibility."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema(["query": stringSchema("Search query.")], required: ["query"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let query = try requiredString("query", input: input)
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components?.url else {
            throw AgentError.invalidPrompt("Could not build search URL.")
        }
        _ = try? ProcessRunner.run("/usr/bin/open", arguments: [url.absoluteString])
        let results = await searchResults(for: query)
        let primaryURL = results.first?.url ?? url.absoluteString
        let primaryLabel = results.first?.title ?? query
        let item = RecentContextItem(
            id: "browser-search:\(query)",
            kind: .browserObservation,
            label: primaryLabel,
            value: primaryURL,
            source: results.isEmpty ? "opened by auc agent" : "found by auc web search",
            confidence: results.isEmpty ? 0.70 : 0.92,
            supportedActions: ["open", "read", "summarize", "extractLinks"],
            isActive: true
        )
        let resultObjects: [JSONValue] = results.map { result in
            .object([
                "title": .string(result.title),
                "url": .string(result.url),
                "snippet": .string(result.snippet)
            ])
        }
        return ToolResult(
            displayMessage: results.isEmpty
                ? "Opened web search for \(query)"
                : "Found \(results.count) web result(s) for \(query)",
            structuredData: [
                "url": .string(primaryURL),
                "search_url": .string(url.absoluteString),
                "query": .string(query),
                "results": .array(resultObjects)
            ],
            evidence: [AgentEvidence(
                kind: "foundWebResults",
                summary: results.isEmpty ? "Opened web search results for \(query)" : "Found \(results.count) structured web result(s) for \(query)",
                sourceTool: name,
                data: ["url": .string(primaryURL), "query": .string(query), "results": .array(resultObjects)]
            )],
            contextItems: [item]
        )
    }

    private struct SearchResult {
        let title: String
        let url: String
        let snippet: String
    }

    private func searchResults(for query: String) async -> [SearchResult] {
        var components = URLComponents(string: "https://duckduckgo.com/html/")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components?.url else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 AUC", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let html = String(data: data, encoding: .utf8) else {
            return []
        }
        return extractDuckDuckGoResults(from: html)
    }

    private func extractDuckDuckGoResults(from html: String) -> [SearchResult] {
        let pattern = #"<a[^>]*class=["'][^"']*result__a[^"']*["'][^>]*href=["']([^"']+)["'][^>]*>(.*?)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
        var seen = Set<String>()
        var results: [SearchResult] = []
        for match in matches {
            guard let hrefRange = Range(match.range(at: 1), in: html),
                  let titleRange = Range(match.range(at: 2), in: html) else { continue }
            let rawURL = String(html[hrefRange])
            let resolvedURL = resolvedDuckDuckGoURL(rawURL)
            guard let resolvedURL, !seen.contains(resolvedURL) else { continue }
            seen.insert(resolvedURL)
            let title = htmlDecoded(readableText(from: String(html[titleRange]), mimeType: "text/html"))
            results.append(SearchResult(title: title.isEmpty ? resolvedURL : title, url: resolvedURL, snippet: ""))
            if results.count >= 8 { break }
        }
        return results
    }

    private func resolvedDuckDuckGoURL(_ raw: String) -> String? {
        let normalized = htmlDecoded(raw)
        if normalized.hasPrefix("//") {
            return resolvedDuckDuckGoURL("https:\(normalized)")
        }
        guard let url = URL(string: normalized) else { return nil }
        if url.host?.contains("duckduckgo.com") == true,
           let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let uddg = components.queryItems?.first(where: { $0.name == "uddg" })?.value,
           let decoded = uddg.removingPercentEncoding,
           URL(string: decoded)?.scheme?.hasPrefix("http") == true {
            return decoded
        }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url.absoluteString
    }
}

private struct BrowserOpenTool: AUCTool {
    let name = "browser_open"
    let description = "Open a URL in the default browser."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema(["url": stringSchema("URL to open.")], required: ["url"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let raw = try requiredString("url", input: input)
        guard let url = URL(string: raw.hasPrefix("http") ? raw : "https://\(raw)") else {
            throw AgentError.invalidPrompt("Invalid URL: \(raw)")
        }
        let result = try ProcessRunner.run("/usr/bin/open", arguments: [url.absoluteString])
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("macOS could not open \(url.absoluteString): \(result.standardError)")
        }
        let item = RecentContextItem(
            id: "browser-open:\(url.absoluteString)",
            kind: .browserObservation,
            label: url.host ?? url.absoluteString,
            value: url.absoluteString,
            source: "opened by auc agent",
            confidence: 0.92,
            supportedActions: ["open", "read", "summarize", "download", "extractLinks"],
            isActive: true
        )
        return ToolResult(displayMessage: "Opened \(url.absoluteString)", structuredData: ["url": .string(url.absoluteString)], contextItems: [item])
    }
}

private struct BrowserCurrentPageTool: AUCTool {
    let name = "browser_currentPage"
    let description = "Read the front browser tab URL/title from Safari or Chrome when macOS Automation allows it."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema([:])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let script = """
        set pageInfo to ""
        try
          tell application "Safari"
            if (count of windows) > 0 then set pageInfo to URL of current tab of front window & "\n" & name of current tab of front window
          end tell
        end try
        if pageInfo is "" then
          try
            tell application "Google Chrome"
              if (count of windows) > 0 then set pageInfo to URL of active tab of front window & "\n" & title of active tab of front window
            end tell
          end try
        end if
        return pageInfo
        """
        let result = try ProcessRunner.run("/usr/bin/osascript", arguments: ["-e", script])
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("Could not read browser tab: \(result.standardError)")
        }
        let parts = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", maxSplits: 1).map(String.init)
        guard let url = parts.first, !url.isEmpty else {
            throw AgentError.invalidPrompt("No active Safari or Chrome tab was available.")
        }
        let title = parts.dropFirst().first ?? url
        let item = RecentContextItem(
            id: "browser-current:\(url)",
            kind: .browserObservation,
            label: title,
            value: url,
            source: "read by auc agent",
            confidence: 0.88,
            supportedActions: ["open", "download", "extractLinks", "summarize"],
            isActive: true
        )
        return ToolResult(displayMessage: "Current browser page: \(title)", structuredData: ["url": .string(url), "title": .string(title)], contextItems: [item])
    }
}

private struct BrowserExtractLinksTool: AUCTool {
    let name = "browser_extractLinks"
    let description = "Fetch a web page URL and extract links, especially PDF/download links."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "url": stringSchema("Page URL to inspect."),
        "filter": stringSchema("Optional substring filter, such as pdf.")
    ], required: ["url"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let raw = try requiredString("url", input: input)
        guard let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw AgentError.invalidPrompt("browser_extractLinks requires an http or https URL.")
        }
        let html = try String(contentsOf: url, encoding: .utf8)
        let filter = input.string("filter")?.lowercased()
        let regex = try NSRegularExpression(pattern: #"href\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive])
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        let links = regex.matches(in: html, range: range).compactMap { match -> String? in
            guard let capture = Range(match.range(at: 1), in: html) else { return nil }
            let href = String(html[capture])
            let absolute = URL(string: href, relativeTo: url)?.absoluteURL.absoluteString ?? href
            if let filter, !absolute.lowercased().contains(filter) { return nil }
            return absolute
        }
        let unique = Array(NSOrderedSet(array: links).array.compactMap { $0 as? String }.prefix(50))
        return ToolResult(
            displayMessage: "Extracted \(unique.count) link(s)",
            structuredData: ["url": .string(url.absoluteString), "links": .array(unique.map(JSONValue.string))]
        )
    }
}

struct WebReadPageTool: AUCTool {
    let name = "web_readPage"
    let description = "Fetch a web page URL and extract readable text as evidence for web reading, learning, summarizing, or querying."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "url": stringSchema("HTTP or HTTPS page URL. Can be omitted to use active browser/page context."),
        "maxCharacters": stringSchema("Optional maximum text characters to return. Defaults to 12000.")
    ])

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let rawURL = input.string("url")?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? context.request.contextItems.first(where: { $0.kind == .browserObservation })?.value
        guard let rawURL, !rawURL.isEmpty else {
            throw AgentError.invalidPrompt("web_readPage needs a URL or active browser/page context.")
        }
        guard let url = URL(string: rawURL),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            throw AgentError.invalidPrompt("web_readPage requires an http or https URL.")
        }

        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw AgentError.executionFailed("Could not read \(url.absoluteString): \(error.localizedDescription)")
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AgentError.executionFailed("Could not read \(url.absoluteString): HTTP \(http.statusCode).")
        }

        let rawText = decodedText(from: data, response: response)
        let title = extractedHTMLTitle(from: rawText) ?? url.host ?? url.absoluteString
        let readable = readableText(from: rawText, mimeType: response.mimeType)
        guard !readable.isEmpty else {
            throw AgentError.executionFailed("No readable page text was extracted from \(url.absoluteString).")
        }

        let maxCharacters = max(1_000, min(input.int("maxCharacters") ?? 12_000, 24_000))
        let clipped = String(readable.prefix(maxCharacters))
        let textRef = "web:\(url.absoluteString)"
        context.scratch.set(readable, for: textRef)
        context.scratch.set(readable, for: url.absoluteString)

        let item = RecentContextItem(
            id: "web-page:\(url.absoluteString)",
            kind: .browserObservation,
            label: title,
            value: url.absoluteString,
            source: "read by auc agent",
            confidence: 0.94,
            supportedActions: ["open", "read", "summarize", "query", "download", "extractLinks"],
            isActive: true
        )
        return ToolResult(
            displayMessage: "Read \(title)",
            structuredData: [
                "url": .string(url.absoluteString),
                "title": .string(title),
                "text_ref": .string(textRef),
                "text": .string(clipped),
                "truncated": .bool(readable.count > clipped.count)
            ],
            effects: [.readWebPage(url: url.absoluteString, textRef: textRef, title: title)],
            evidence: [AgentEvidence(
                kind: "readWebPage",
                summary: "Read \(title) from \(url.absoluteString)",
                sourceTool: name,
                data: [
                    "url": .string(url.absoluteString),
                    "title": .string(title),
                    "character_count": .number(Double(readable.count))
                ]
            )],
            contextItems: [item]
        )
    }
}

private struct BrowserDownloadTool: AUCTool {
    let name = "browser_download"
    let description = "Alias for web_download when the user describes a browser/web download."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = WebDownloadTool().inputSchema

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        try await WebDownloadTool().execute(input: input, context: context)
    }
}

struct WebDownloadTool: AUCTool {
    let name = "web_download"
    let description = "Download a direct web file URL to Downloads or another allowed user folder."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema([
        "url": stringSchema("Direct http or https URL to download, such as a PDF URL."),
        "filename": stringSchema("Optional output filename. Do not include folders."),
        "destinationFolder": stringSchema("Optional destination folder. Defaults to ~/Downloads.")
    ], required: ["url"])

    private let session: URLSession
    private let defaultDestinationFolder: URL?

    init(session: URLSession = .shared, defaultDestinationFolder: URL? = nil) {
        self.session = session
        self.defaultDestinationFolder = defaultDestinationFolder
    }

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let rawURL = try requiredString("url", input: input)
        guard let url = URL(string: rawURL),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            throw AgentError.invalidPrompt("web_download requires a valid http or https URL.")
        }

        let destinationFolder = try downloadDestination(
            input.string("destinationFolder"),
            context: context
        )
        context.emit(TaskEvent(
            kind: .stageChanged,
            stage: name,
            message: "Downloading \(url.absoluteString)",
            progress: 0.62
        ))

        let temporaryURL: URL
        let response: URLResponse
        do {
            (temporaryURL, response) = try await session.download(from: url)
        } catch {
            throw AgentError.executionFailed("Could not download \(url.absoluteString): \(error.localizedDescription)")
        }

        let filename = try outputFilename(
            requested: input.string("filename"),
            response: response,
            url: url
        )
        let destination = uniqueDestination(
            in: destinationFolder,
            filename: filename
        )

        do {
            try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
        } catch {
            throw AgentError.executionFailed("Could not save download to \(destinationFolder.path): \(error.localizedDescription)")
        }

        let size = (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0 else {
            try? FileManager.default.removeItem(at: destination)
            throw AgentError.executionFailed("Downloaded file was empty: \(destination.lastPathComponent)")
        }

        context.emit(TaskEvent(
            kind: .contextUpdated,
            stage: name,
            message: "Saved \(destination.lastPathComponent) to \(destinationFolder.path)",
            progress: 0.82,
            artifactPaths: [destination]
        ))

        let item = RecentContextItem(
            id: "artifact:\(destination.path)",
            kind: .artifact,
            label: destination.lastPathComponent,
            value: destination.path,
            path: destination.path,
            source: "downloaded by auc agent from \(url.absoluteString)",
            confidence: 0.96,
            supportedActions: ["open", "reveal", "summarize", "query", "send"],
            isActive: true
        )

        return ToolResult(
            displayMessage: "Downloaded \(destination.lastPathComponent) to Downloads",
            structuredData: [
                "url": .string(url.absoluteString),
                "path": .string(destination.path),
                "bytes": .number(Double(size))
            ],
            artifacts: [destination],
            contextItems: [item]
        )
    }

    private func downloadDestination(_ raw: String?, context: AUCToolExecutionContext) throws -> URL {
        let destination = raw
            .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : folderURL($0) }
            ?? defaultDestinationFolder
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        let standardized = destination.standardizedFileURL
        guard isAllowedDownloadDestination(standardized, context: context) else {
            throw AgentError.pathNotAllowed("Downloads can be saved to Downloads, Desktop, Documents, AUC Outputs, or an allowed folder: \(standardized.path)")
        }
        return standardized
    }

    private func isAllowedDownloadDestination(_ folder: URL, context: AUCToolExecutionContext) -> Bool {
        let path = folder.standardizedFileURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser
        let builtInRoots = [
            home.appendingPathComponent("Downloads", isDirectory: true),
            home.appendingPathComponent("Desktop", isDirectory: true),
            home.appendingPathComponent("Documents", isDirectory: true),
            context.context.outputRoot,
            context.context.workspaceRoot
        ]
        let roots = (builtInRoots + context.context.allowedReadRoots).map(\.standardizedFileURL.path)
        return roots.contains { root in
            path == root || path.hasPrefix(root + "/")
        }
    }

    private func outputFilename(requested: String?, response: URLResponse, url: URL) throws -> String {
        let requested = requested?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let requested, !requested.isEmpty {
            guard !requested.contains("/"),
                  !requested.contains("\\"),
                  !requested.contains("..") else {
                throw AgentError.invalidPrompt("Download filename must not include folders or traversal.")
            }
            return filenameWithInferredExtension(safeName(requested), response: response, url: url)
        }

        let suggested = response.suggestedFilename?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = url.lastPathComponent.isEmpty ? "download-\(UUID().uuidString)" : url.lastPathComponent
        return filenameWithInferredExtension(
            safeName((suggested?.isEmpty == false ? suggested : nil) ?? fallback),
            response: response,
            url: url
        )
    }

    private func filenameWithInferredExtension(_ filename: String, response: URLResponse, url: URL) -> String {
        guard URL(fileURLWithPath: filename).pathExtension.isEmpty else {
            return filename
        }
        if !url.pathExtension.isEmpty {
            return "\(filename).\(url.pathExtension)"
        }
        if let mimeType = response.mimeType?.lowercased() {
            if mimeType.contains("pdf") { return "\(filename).pdf" }
            if mimeType.contains("csv") { return "\(filename).csv" }
            if mimeType.contains("zip") { return "\(filename).zip" }
            if mimeType.contains("json") { return "\(filename).json" }
            if mimeType.contains("markdown") { return "\(filename).md" }
            if mimeType.contains("text") { return "\(filename).txt" }
        }
        return filename
    }

    private func uniqueDestination(in folder: URL, filename: String) -> URL {
        let base = URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent
        let ext = URL(fileURLWithPath: filename).pathExtension
        var candidate = folder.appendingPathComponent(filename)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let nextName = ext.isEmpty ? "\(base)-\(index)" : "\(base)-\(index).\(ext)"
            candidate = folder.appendingPathComponent(nextName)
            index += 1
        }
        return candidate
    }
}

private struct AppOpenTool: AUCTool {
    let name = "app_open"
    let description = "Open a known macOS application by name."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema(["app": stringSchema("Application name.")], required: ["app"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let app = try requiredString("app", input: input)
        let result = try ProcessRunner.run("/usr/bin/open", arguments: ["-a", app])
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("macOS could not open \(app): \(result.standardError)")
        }
        return ToolResult(displayMessage: "Opened \(app)", structuredData: ["app": .string(app)])
    }
}

private struct AppControlTool: AUCTool {
    let name = "app_control"
    let description = "Prepare guarded app-control actions such as activate, quit, or open location. Mutating app control requires confirmation."
    let risk: AUCToolRisk = .confirmationRequired
    let inputSchema: [String: Any] = objectSchema([
        "app": stringSchema("Application name."),
        "action": stringSchema("Action, such as activate, quit, or open."),
        "target": stringSchema("Optional target URL/path/text.")
    ], required: ["app", "action"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let app = try requiredString("app", input: input)
        let action = try requiredString("action", input: input).lowercased()
        if action == "activate" || action == "open" {
            let args = action == "activate" ? ["-a", app] : ["-a", app, input.string("target") ?? ""].filter { !$0.isEmpty }
            let result = try ProcessRunner.run("/usr/bin/open", arguments: args)
            guard result.terminationStatus == 0 else {
                throw AgentError.executionFailed("Could not control \(app): \(result.standardError)")
            }
            return ToolResult(displayMessage: "\(app) \(action) accepted.", structuredData: ["app": .string(app), "action": .string(action)])
        }
        return ToolResult(
            status: "requires_confirmation",
            displayMessage: "\(action.capitalized) \(app) after confirmation?",
            structuredData: ["app": .string(app), "action": .string(action)],
            requiresConfirmation: true,
            confirmationPayload: [
                "local.route": "app_control",
                "local.app": app,
                "local.action": action,
                "local.target": input.string("target") ?? "",
                "local.normalizedPrompt": context.request.prompt
            ]
        )
    }
}

private struct DocumentExtractTextTool: AUCTool {
    let name = "document_extractText"
    let description = "Extract readable text from a PDF, text, Markdown, CSV, JSON, or RTF file."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "path": stringSchema("Path to document. Can be omitted to use active context."),
        "outputPath": stringSchema("Optional managed output text path.")
    ])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let file = try await resolveFilePath(input.string("path"), context: context)
        let text = try extractDocumentText(from: file)
        context.scratch.set(text, for: file.path)
        let output = input.string("outputPath")
            .flatMap { $0.isEmpty ? nil : expandUserPath($0) }
            ?? context.context.outputRoot.appendingPathComponent("extracted-\(safeName(file.deletingPathExtension().lastPathComponent)).txt")
        if output.path.hasPrefix(context.context.outputRoot.path) {
            try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: output, atomically: true, encoding: .utf8)
        }
        let item = RecentContextItem(
            id: "extracted-text:\(output.path)",
            kind: .extractedText,
            label: output.lastPathComponent,
            value: output.path,
            path: output.path,
            source: "extracted by auc agent from \(file.lastPathComponent)",
            confidence: 0.95,
            supportedActions: ["summarize", "query", "send"]
        )
        return ToolResult(
            displayMessage: "Extracted text from \(file.lastPathComponent)",
            structuredData: [
                "source_path": .string(file.path),
                "output_path": .string(output.path),
                "text": .string(String(text.prefix(16_000)))
            ],
            artifacts: [output],
            contextItems: [item]
        )
    }
}

private struct DocumentSummarizeTool: AUCTool {
    let name = "document_summarize"
    let description = "Summarize provided or extracted document text with OpenAI."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "path": stringSchema("Optional source path or extracted text path."),
        "text": stringSchema("Optional direct text to summarize."),
        "instruction": stringSchema("Requested summary style.")
    ])
    private let summarizer = OpenAITextSemanticSummarizer()

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let rawPath = input.string("path")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let text: String
        let source: URL?
        let sourceLabel: String
        if let directText = input.string("text"), !directText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = directText
            source = nil
            sourceLabel = "provided text"
        } else if let rawPath, rawPath.hasPrefix("web:"), let cached = context.scratch.get(rawPath), !cached.isEmpty {
            text = cached
            source = nil
            sourceLabel = rawPath
        } else {
            let resolvedSource = try await resolveFilePath(rawPath, context: context)
            source = resolvedSource
            if let cached = context.scratch.get(resolvedSource.path), !cached.isEmpty {
                text = cached
            } else {
                text = try extractDocumentText(from: resolvedSource)
            }
            sourceLabel = resolvedSource.lastPathComponent
        }
        let instruction = input.string("instruction") ?? "Summarize this document concisely."
        let summary = try await summarizer.summarize(
            text: text,
            sourceLabel: sourceLabel,
            instruction: instruction,
            context: context.context,
            taskID: context.request.taskID
        )
        var structured: [String: JSONValue] = ["summary": .string(summary.answer)]
        if let source {
            structured["source_path"] = .string(source.path)
        }
        let contextItems: [RecentContextItem] = source.map { file in
            [RecentContextItem(
                id: "file:\(file.path)",
                kind: .file,
                label: file.lastPathComponent,
                value: file.path,
                path: file.path,
                source: "summarized by auc agent",
                confidence: 0.94,
                supportedActions: ["open", "summarize", "query", "send"],
                isActive: true
            )]
        } ?? []
        return ToolResult(
            displayMessage: summary.answer,
            structuredData: structured,
            artifacts: [],
            contextItems: contextItems
        )
    }
}

private struct DocumentQueryTextTool: AUCTool {
    let name = "document_queryText"
    let description = "Answer a user query from provided or extracted document text."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "path": stringSchema("Optional source path or extracted text path."),
        "text": stringSchema("Optional text to query."),
        "query": stringSchema("Question or extraction request.")
    ], required: ["query"])
    private let summarizer = OpenAITextSemanticSummarizer()

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let rawPath = input.string("path")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let text: String
        let sourceLabel: String
        if let directText = input.string("text"), !directText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = directText
            sourceLabel = "provided text"
        } else if let rawPath, rawPath.hasPrefix("web:"), let cached = context.scratch.get(rawPath), !cached.isEmpty {
            text = cached
            sourceLabel = rawPath
        } else {
            let resolvedSource = try await resolveFilePath(rawPath, context: context)
            if let cached = context.scratch.get(resolvedSource.path), !cached.isEmpty {
                text = cached
            } else {
                text = try extractDocumentText(from: resolvedSource)
            }
            sourceLabel = resolvedSource.lastPathComponent
        }
        let query = try requiredString("query", input: input)
        let answer = try await summarizer.summarize(
            text: text,
            sourceLabel: sourceLabel,
            instruction: "Answer this query using only the document text. Query: \(query)",
            context: context.context,
            taskID: context.request.taskID
        )
        let item = RecentContextItem(
            id: "query-result:\(context.request.taskID.uuidString)",
            kind: .queryResult,
            label: "Query result",
            value: answer.answer,
            source: "answered by auc agent from \(sourceLabel)",
            confidence: 0.90,
            supportedActions: ["send", "saveCSV"]
        )
        return ToolResult(
            displayMessage: answer.answer,
            structuredData: ["answer": .string(answer.answer), "query": .string(query)],
            artifacts: [],
            contextItems: [item]
        )
    }
}

private struct DocumentConvertTool: AUCTool {
    let name = "document_convert"
    let description = "Convert supported documents using native converters. Currently supports DOCX to PDF through the configured converter."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema([
        "path": stringSchema("Source document path."),
        "to": stringSchema("Output format, for example pdf.")
    ], required: ["path", "to"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let source = try await resolveFilePath(input.string("path"), context: context)
        let target = try requiredString("to", input: input).lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard source.pathExtension.lowercased() == "docx", target == "pdf" else {
            throw AgentError.unsupportedPromptWithSuggestion("document_convert currently supports DOCX to PDF. Requested \(source.pathExtension) to \(target).")
        }
        let output = try context.context.docConverter.convertDocxToPdf(input: source, outputDirectory: context.context.outputRoot)
        let item = RecentContextItem(
            id: "artifact:\(output.path)",
            kind: .artifact,
            label: output.lastPathComponent,
            value: output.path,
            path: output.path,
            source: "converted by auc agent",
            confidence: 0.95,
            supportedActions: ["open", "send", "reveal"],
            isActive: true
        )
        return ToolResult(displayMessage: "Converted \(source.lastPathComponent) to \(output.lastPathComponent)", structuredData: ["path": .string(output.path)], artifacts: [output], contextItems: [item])
    }
}

private struct SpreadsheetReadTool: AUCTool {
    let name = "spreadsheet_read"
    let description = "Read CSV/TSV spreadsheet-like files and return rows for analysis."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "path": stringSchema("CSV or TSV path."),
        "limit": stringSchema("Optional row limit. Defaults to 50.")
    ], required: ["path"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let source = try await resolveFilePath(input.string("path"), context: context)
        guard ["csv", "tsv", "txt"].contains(source.pathExtension.lowercased()) else {
            throw AgentError.invalidPrompt("spreadsheet_read supports CSV, TSV, and text-delimited files.")
        }
        let text = try String(contentsOf: source, encoding: .utf8)
        let separator: Character = source.pathExtension.lowercased() == "tsv" ? "\t" : ","
        let limit = max(1, min(input.int("limit") ?? 50, 500))
        let rows = text.split(whereSeparator: \.isNewline).prefix(limit).map { line in
            JSONValue.array(line.split(separator: separator, omittingEmptySubsequences: false).map { .string(String($0)) })
        }
        return ToolResult(
            displayMessage: "Read \(rows.count) row(s) from \(source.lastPathComponent)",
            structuredData: ["path": .string(source.path), "rows": .array(rows), "truncated": .bool(text.split(whereSeparator: \.isNewline).count > rows.count)]
        )
    }
}

private struct ArtifactWriteCSVTool: AUCTool {
    let name = "artifact_writeCsv"
    let description = "Write CSV text under the managed AUC output folder."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema([
        "filename": stringSchema("Output filename ending in .csv."),
        "csv": stringSchema("CSV contents.")
    ], required: ["csv"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let filename = safeName(input.string("filename") ?? "auc-agent-output.csv")
        let output = context.context.outputRoot.appendingPathComponent(filename.hasSuffix(".csv") ? filename : "\(filename).csv")
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try requiredString("csv", input: input).write(to: output, atomically: true, encoding: .utf8)
        let item = RecentContextItem(
            id: "artifact:\(output.path)",
            kind: .artifact,
            label: output.lastPathComponent,
            value: output.path,
            path: output.path,
            source: "written by auc agent",
            confidence: 0.95,
            supportedActions: ["open", "send", "reveal"]
        )
        return ToolResult(displayMessage: "Saved CSV: \(output.lastPathComponent)", structuredData: ["path": .string(output.path)], artifacts: [output], contextItems: [item])
    }
}

private struct FileCreateFolderTool: AUCTool {
    let name = "file_createFolder"
    let description = "Create a folder under AUC workspace/outputs or a user-approved common folder after validation."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema([
        "folderPath": stringSchema("Folder path to create.")
    ], required: ["folderPath"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let folder = expandUserPath(try requiredString("folderPath", input: input)).standardizedFileURL
        guard isSafeUserWriteDestination(folder, context: context) else {
            return ToolResult(
                status: "requires_confirmation",
                displayMessage: "Create folder at \(folder.path)?",
                structuredData: ["path": .string(folder.path)],
                requiresConfirmation: true,
                confirmationPayload: [
                    "local.route": "file_createFolder",
                    "local.path": folder.path,
                    "local.normalizedPrompt": context.request.prompt
                ]
            )
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let item = RecentContextItem(
            id: "folder:\(folder.path)",
            kind: .folder,
            label: folder.lastPathComponent,
            value: folder.path,
            path: folder.path,
            source: "created by auc agent",
            confidence: 0.95,
            supportedActions: ["list", "open"],
            isActive: true
        )
        return ToolResult(displayMessage: "Created folder \(folder.lastPathComponent)", structuredData: ["path": .string(folder.path)], contextItems: [item])
    }
}

private struct ArchiveZipTool: AUCTool {
    let name = "archive_zip"
    let description = "Create a zip archive from explicit local file paths into managed AUC outputs."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema([
        "paths": ["type": "array", "items": ["type": "string"], "description": "Explicit files or folders to zip."],
        "filename": stringSchema("Output zip filename.")
    ], required: ["paths"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let paths = input.stringArray("paths")
        guard !paths.isEmpty else {
            throw AgentError.invalidPrompt("archive_zip requires at least one path.")
        }
        let urls = paths.map { expandUserPath($0).standardizedFileURL }
        for url in urls where !FileManager.default.fileExists(atPath: url.path) {
            throw AgentError.invalidPath("Cannot zip missing path: \(url.path)")
        }
        let filename = safeName(input.string("filename") ?? "auc-archive.zip")
        let output = context.context.outputRoot.appendingPathComponent(filename.hasSuffix(".zip") ? filename : "\(filename).zip")
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let result = try ProcessRunner.run("/usr/bin/ditto", arguments: ["-c", "-k", "--keepParent"] + urls.map(\.path) + [output.path])
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("Could not create zip: \(result.standardError)")
        }
        let item = RecentContextItem(
            id: "artifact:\(output.path)",
            kind: .artifact,
            label: output.lastPathComponent,
            value: output.path,
            path: output.path,
            source: "zipped by auc agent",
            confidence: 0.95,
            supportedActions: ["open", "send", "reveal"],
            isActive: true
        )
        return ToolResult(displayMessage: "Created zip \(output.lastPathComponent)", structuredData: ["path": .string(output.path)], artifacts: [output], contextItems: [item])
    }
}

private struct ShellPlanTool: AUCTool {
    let name = "shell_plan"
    let description = "Preview a shell command and its risk before execution."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "command": stringSchema("Shell command to evaluate."),
        "reason": stringSchema("Why this command is needed.")
    ], required: ["command"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let command = try requiredString("command", input: input)
        let assessment = ShellActionValidator.assess(command: command, workingDirectory: context.request.workingDirectory)
        return ToolResult(
            displayMessage: "\(assessment.riskLabel): \(command)",
            structuredData: [
                "command": .string(command),
                "risk": .string(assessment.riskLabel),
                "requires_confirmation": .bool(assessment.requiresConfirmation),
                "blocked": .bool(assessment.blocked),
                "reason": .string(assessment.reason)
            ]
        )
    }
}

private struct ShellRunTool: AUCTool {
    let name = "shell_run"
    let description = "Run a validated shell command. Read-only commands run directly; risky commands return a confirmation request."
    let risk: AUCToolRisk = .high
    let inputSchema: [String: Any] = objectSchema([
        "command": stringSchema("Shell command to run."),
        "workingDirectory": stringSchema("Optional working directory.")
    ], required: ["command"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let command = try requiredString("command", input: input)
        let cwd = input.string("workingDirectory").map(expandUserPath) ?? context.request.workingDirectory
        let assessment = ShellActionValidator.assess(command: command, workingDirectory: cwd)
        if assessment.blocked {
            throw AgentError.pathNotAllowed("Blocked shell command: \(assessment.reason)")
        }
        if assessment.requiresConfirmation {
            return ToolResult(
                status: "requires_confirmation",
                displayMessage: "Run shell command after confirmation?\n\n\(command)",
                structuredData: ["command": .string(command), "working_directory": .string(cwd.path), "risk": .string(assessment.riskLabel)],
                requiresConfirmation: true,
                confirmationPayload: [
                    "local.route": "shell_run",
                    "local.command": command,
                    "local.workingDirectory": cwd.path,
                    "local.risk": assessment.riskLabel,
                    "local.normalizedPrompt": context.request.prompt
                ]
            )
        }
        let result = try ProcessRunner.run("/bin/zsh", arguments: ["-lc", command], currentDirectory: cwd)
        let output = [result.standardOutput, result.standardError]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("Shell command exited \(result.terminationStatus): \(output)")
        }
        return ToolResult(
            displayMessage: output.isEmpty ? "Shell command completed." : String(output.prefix(4_000)),
            structuredData: [
                "command": .string(command),
                "working_directory": .string(cwd.path),
                "exit_status": .number(Double(result.terminationStatus)),
                "stdout": .string(String(result.standardOutput.prefix(8_000))),
                "stderr": .string(String(result.standardError.prefix(8_000)))
            ]
        )
    }
}

private struct AppleScriptPlanTool: AUCTool {
    let name = "applescript_plan"
    let description = "Preview an AppleScript and its risk before execution."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "script": stringSchema("AppleScript source to evaluate."),
        "reason": stringSchema("Why this script is needed.")
    ], required: ["script"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let script = try requiredString("script", input: input)
        let assessment = AppleScriptActionValidator.assess(script: script)
        return ToolResult(
            displayMessage: "\(assessment.riskLabel): AppleScript preview",
            structuredData: [
                "script": .string(script),
                "risk": .string(assessment.riskLabel),
                "requires_confirmation": .bool(assessment.requiresConfirmation),
                "blocked": .bool(assessment.blocked),
                "reason": .string(assessment.reason)
            ]
        )
    }
}

private struct AppleScriptRunTool: AUCTool {
    let name = "applescript_run"
    let description = "Run guarded AppleScript. Read-only scripts may run; app-control scripts require confirmation."
    let risk: AUCToolRisk = .high
    let inputSchema: [String: Any] = objectSchema([
        "script": stringSchema("AppleScript source to run.")
    ], required: ["script"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let script = try requiredString("script", input: input)
        let assessment = AppleScriptActionValidator.assess(script: script)
        if assessment.blocked {
            throw AgentError.pathNotAllowed("Blocked AppleScript: \(assessment.reason)")
        }
        if assessment.requiresConfirmation {
            return ToolResult(
                status: "requires_confirmation",
                displayMessage: "Run AppleScript after confirmation?\n\n\(String(script.prefix(1_000)))",
                structuredData: ["script": .string(script), "risk": .string(assessment.riskLabel)],
                requiresConfirmation: true,
                confirmationPayload: [
                    "local.route": "applescript_run",
                    "local.script": script,
                    "local.risk": assessment.riskLabel,
                    "local.normalizedPrompt": context.request.prompt
                ]
            )
        }
        let result = try ProcessRunner.run("/usr/bin/osascript", arguments: ["-e", script])
        let output = [result.standardOutput, result.standardError]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("AppleScript exited \(result.terminationStatus): \(output)")
        }
        return ToolResult(
            displayMessage: output.isEmpty ? "AppleScript completed." : String(output.prefix(4_000)),
            structuredData: [
                "script": .string(script),
                "exit_status": .number(Double(result.terminationStatus)),
                "stdout": .string(String(result.standardOutput.prefix(8_000))),
                "stderr": .string(String(result.standardError.prefix(8_000)))
            ]
        )
    }
}

private struct ContactSearchTool: AUCTool {
    let name = "contact_search"
    let description = "Search for a contact by name, phone, or email. Returns candidates; never silently reuses stale recipients."
    let risk: AUCToolRisk = .low
    let inputSchema: [String: Any] = objectSchema([
        "query": stringSchema("Contact name, phone number, or email address to search for.")
    ], required: ["query"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let query = try requiredString("query", input: input).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            throw AgentError.invalidPrompt("contact_search requires a contact name, phone, or email.")
        }

        let explicitHandle = query.range(of: #"(^\+?[0-9][0-9\s().-]{5,}$)|(@)"#, options: .regularExpression) != nil
        if explicitHandle {
            let item = RecentContextItem(
                id: "recipient:\(query)",
                kind: .recipient,
                label: query,
                value: query,
                source: "explicit user-provided recipient",
                confidence: 0.92,
                supportedActions: ["send"],
                isActive: true
            )
            return ToolResult(
                displayMessage: "Using explicit recipient \(query)",
                structuredData: ["query": .string(query), "candidates": .array([.string(query)])],
                contextItems: [item]
            )
        }

        let script = """
        on run argv
          set q to item 1 of argv
          set output to ""
          tell application "Contacts"
            set matches to people whose name contains q
            repeat with p in matches
              set personName to name of p
              set handles to {}
              repeat with phoneValue in phones of p
                set end of handles to value of phoneValue
              end repeat
              repeat with emailValue in emails of p
                set end of handles to value of emailValue
              end repeat
              if (count of handles) > 0 then
                repeat with h in handles
                  set output to output & personName & tab & (h as text) & linefeed
                end repeat
              else
                set output to output & personName & tab & "" & linefeed
              end if
            end repeat
          end tell
          return output
        end run
        """
        let result = try ProcessRunner.run("/usr/bin/osascript", arguments: ["-e", script, query])
        guard result.terminationStatus == 0 else {
            return ToolResult(
                status: "blocked_permission",
                displayMessage: "Contact lookup needs Contacts permission or a typed recipient. Please provide the exact phone/email, or allow Contacts access.",
                structuredData: [
                    "query": .string(query),
                    "stderr": .string(String(result.standardError.prefix(2_000)))
                ]
            )
        }

        let candidates = result.standardOutput
            .split(whereSeparator: \.isNewline)
            .compactMap { line -> (name: String, handle: String)? in
                let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard let name = parts.first, !name.isEmpty else { return nil }
                return (name, parts.dropFirst().first ?? "")
            }
            .prefix(10)
        let candidateObjects = candidates.map { candidate in
            JSONValue.object([
                "name": .string(candidate.name),
                "handle": .string(candidate.handle)
            ])
        }
        guard candidateObjects.count == 1,
              let only = candidates.first,
              !only.handle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ToolResult(
                status: candidateObjects.isEmpty ? "needs_followup" : "ambiguous",
                displayMessage: candidateObjects.isEmpty
                    ? "I could not find a contact for \(query). Please provide the exact phone number or email."
                    : "I found multiple possible contacts for \(query). Please choose the exact recipient.",
                structuredData: ["query": .string(query), "candidates": .array(candidateObjects)]
            )
        }

        let item = RecentContextItem(
            id: "recipient:\(only.handle)",
            kind: .recipient,
            label: only.name,
            value: only.handle,
            source: "resolved by Contacts lookup",
            confidence: 0.88,
            supportedActions: ["send"],
            isActive: true
        )
        return ToolResult(
            displayMessage: "Resolved \(only.name)",
            structuredData: [
                "query": .string(query),
                "recipient_name": .string(only.name),
                "recipient": .string(only.handle)
            ],
            contextItems: [item]
        )
    }
}

private struct UIObserveTool: AUCTool {
    let name = "ui_observe"
    let description = "Capture a guarded UI observation through macOS screenshots when permission is available."
    let risk: AUCToolRisk = .medium
    let inputSchema: [String: Any] = objectSchema([
        "reason": stringSchema("Why the agent needs to observe the screen.")
    ])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let output = context.context.outputRoot.appendingPathComponent("ui-observe-\(context.request.taskID.uuidString).png")
        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        let result = try ProcessRunner.run("/usr/sbin/screencapture", arguments: ["-x", output.path])
        guard result.terminationStatus == 0, FileManager.default.fileExists(atPath: output.path) else {
            return ToolResult(
                status: "blocked_permission",
                displayMessage: "Screen observation needs Screen Recording permission before AUC can inspect the UI.",
                structuredData: ["stderr": .string(String(result.standardError.prefix(2_000)))]
            )
        }
        let item = RecentContextItem(
            id: "ui-observation:\(output.path)",
            kind: .artifact,
            label: output.lastPathComponent,
            value: output.path,
            path: output.path,
            source: "captured by auc agent",
            confidence: 0.75,
            supportedActions: ["open", "query", "send"],
            isActive: true
        )
        return ToolResult(
            displayMessage: "Captured screen observation for inspection.",
            structuredData: ["path": .string(output.path)],
            artifacts: [output],
            contextItems: [item]
        )
    }
}

private struct UIClickTool: AUCTool {
    let name = "ui_click"
    let description = "Prepare a guarded UI click at screen coordinates. Requires confirmation."
    let risk: AUCToolRisk = .confirmationRequired
    let inputSchema: [String: Any] = objectSchema([
        "x": stringSchema("Screen x coordinate."),
        "y": stringSchema("Screen y coordinate."),
        "reason": stringSchema("Why this click is needed.")
    ], required: ["x", "y"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let x = try requiredString("x", input: input)
        let y = try requiredString("y", input: input)
        return ToolResult(
            status: "requires_confirmation",
            displayMessage: "Click at (\(x), \(y)) after confirmation?",
            structuredData: [
                "x": .string(x),
                "y": .string(y),
                "reason": .string(input.string("reason") ?? "")
            ],
            requiresConfirmation: true,
            confirmationPayload: [
                "local.route": "ui_click",
                "local.x": x,
                "local.y": y,
                "local.reason": input.string("reason") ?? "",
                "local.normalizedPrompt": context.request.prompt
            ]
        )
    }
}

private struct UITypeTool: AUCTool {
    let name = "ui_type"
    let description = "Prepare guarded UI typing into the frontmost app. Requires confirmation."
    let risk: AUCToolRisk = .confirmationRequired
    let inputSchema: [String: Any] = objectSchema([
        "text": stringSchema("Exact text to type."),
        "reason": stringSchema("Why this typing is needed.")
    ], required: ["text"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let text = try requiredString("text", input: input)
        return ToolResult(
            status: "requires_confirmation",
            displayMessage: "Type this text after confirmation?\n\n\(String(text.prefix(500)))",
            structuredData: [
                "text": .string(text),
                "reason": .string(input.string("reason") ?? "")
            ],
            requiresConfirmation: true,
            confirmationPayload: [
                "local.route": "ui_type",
                "local.text": text,
                "local.reason": input.string("reason") ?? "",
                "local.normalizedPrompt": context.request.prompt
            ]
        )
    }
}

private struct MessagePrepareSendTool: AUCTool {
    let name = "message_prepareSend"
    let description = "Prepare an iMessage/SMS send and request explicit user confirmation."
    let risk: AUCToolRisk = .confirmationRequired
    let inputSchema: [String: Any] = objectSchema([
        "recipient": stringSchema("Phone number or Messages handle."),
        "body": stringSchema("Exact message body to send.")
    ], required: ["recipient", "body"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let recipient = try requiredString("recipient", input: input)
        let body = try requiredString("body", input: input)
        let item = RecentContextItem(
            id: "recipient:\(recipient)",
            kind: .recipient,
            label: recipient,
            value: recipient,
            source: "pending message prepared by auc agent",
            confidence: 0.95,
            supportedActions: ["send"]
        )
        return ToolResult(
            displayMessage: "Send Messages text to \(recipient)?\n\n\(body)",
            structuredData: ["recipient": .string(recipient), "body": .string(body), "target_app": .string("Messages")],
            contextItems: [item],
            requiresConfirmation: true,
            confirmationPayload: [
                "local.route": "send_message",
                "local.recipient": recipient,
                "local.messageBody": body,
                "local.targetApp": "Messages",
                "local.normalizedPrompt": context.request.prompt
            ]
        )
    }
}

private struct MailPrepareSendTool: AUCTool {
    let name = "mail_prepareSend"
    let description = "Prepare an email send and request explicit user confirmation."
    let risk: AUCToolRisk = .confirmationRequired
    let inputSchema: [String: Any] = objectSchema([
        "recipient": stringSchema("Email address."),
        "body": stringSchema("Exact email body to send.")
    ], required: ["recipient", "body"])

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        let recipient = try requiredString("recipient", input: input)
        let body = try requiredString("body", input: input)
        let item = RecentContextItem(
            id: "recipient:\(recipient)",
            kind: .recipient,
            label: recipient,
            value: recipient,
            source: "pending mail prepared by auc agent",
            confidence: 0.95,
            supportedActions: ["send"]
        )
        return ToolResult(
            displayMessage: "Send Mail message to \(recipient)?\n\n\(body)",
            structuredData: ["recipient": .string(recipient), "body": .string(body), "target_app": .string("Mail")],
            contextItems: [item],
            requiresConfirmation: true,
            confirmationPayload: [
                "local.route": "send_message",
                "local.recipient": recipient,
                "local.messageBody": body,
                "local.targetApp": "Mail",
                "local.normalizedPrompt": context.request.prompt
            ]
        )
    }
}

private func objectSchema(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
    [
        "type": "object",
        "properties": properties,
        "required": required,
        "additionalProperties": false
    ]
}

private func stringSchema(_ description: String) -> [String: Any] {
    ["type": "string", "description": description]
}

private func requiredString(_ key: String, input: [String: JSONValue]) throws -> String {
    guard let value = input.string(key)?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
        throw AgentError.invalidPrompt("AUC tool argument `\(key)` is required.")
    }
    return value
}

private func expandUserPath(_ path: String) -> URL {
    URL(fileURLWithPath: path.replacingOccurrences(
        of: "~",
        with: FileManager.default.homeDirectoryForCurrentUser.path,
        options: [.anchored]
    ))
}

private func folderURL(_ raw: String?) -> URL? {
    guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let home = FileManager.default.homeDirectoryForCurrentUser
    switch cleaned.lowercased() {
    case "downloads", "download", "~/downloads":
        return home.appendingPathComponent("Downloads", isDirectory: true)
    case "desktop", "~/desktop":
        return home.appendingPathComponent("Desktop", isDirectory: true)
    case "documents", "docs", "~/documents":
        return home.appendingPathComponent("Documents", isDirectory: true)
    default:
        return expandUserPath(cleaned)
    }
}

private func readableFolder(_ raw: String?, context: AUCToolExecutionContext) throws -> URL {
    let folder = folderURL(raw) ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
        throw AgentError.invalidPath("Folder does not exist: \(folder.path)")
    }
    if !context.context.allowedReadRoots.isEmpty {
        let path = folder.standardizedFileURL.path
        let roots = context.context.allowedReadRoots.map(\.standardizedFileURL.path)
        guard roots.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else {
            throw AgentError.pathNotAllowed("That folder is not in the allowed input folders: \(folder.path)")
        }
    }
    return folder.standardizedFileURL
}

private func filesInFolder(_ folder: URL, recursive: Bool) throws -> [URL] {
    if recursive {
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        return try enumerator.compactMap { element in
            guard let url = element as? URL else { return nil }
            let values = try url.resourceValues(forKeys: [.isRegularFileKey])
            return values.isRegularFile == true ? url : nil
        }
    }
    return try FileManager.default.contentsOfDirectory(
        at: folder,
        includingPropertiesForKeys: [.isRegularFileKey],
        options: [.skipsHiddenFiles]
    )
    .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
}

private func searchFiles(in folder: URL, query: String, ext: String?, ordering: String) throws -> [URL] {
    guard let enumerator = FileManager.default.enumerator(
        at: folder,
        includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
        options: [.skipsHiddenFiles, .skipsPackageDescendants]
    ) else {
        return []
    }
    let tokens = query
        .lowercased()
        .replacingOccurrences(of: #"[^a-z0-9._-]+"#, with: " ", options: .regularExpression)
        .split(separator: " ")
        .map(String.init)
        .filter { $0.count > 1 && !["file", "pdf", "latest", "open", "the"].contains($0) }
    var matches: [(url: URL, score: Int, modified: Date)] = []
    for case let file as URL in enumerator {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
        guard values.isRegularFile == true else { continue }
        if let ext, !ext.isEmpty, file.pathExtension.lowercased() != ext { continue }
        let name = file.lastPathComponent.lowercased()
        let score = tokens.isEmpty ? 1 : tokens.reduce(0) { $0 + (name.contains($1) ? 1 : 0) }
        guard tokens.isEmpty || score == tokens.count else { continue }
        matches.append((file, score, values.contentModificationDate ?? .distantPast))
    }
    return matches
        .sorted {
            if ordering.lowercased().contains("latest") || $0.score == $1.score {
                return $0.modified > $1.modified
            }
            return $0.score > $1.score
        }
        .map(\.url)
}

private func resolveFilePath(_ raw: String?, context: AUCToolExecutionContext) async throws -> URL {
    if let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        let expanded = expandUserPath(raw)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: expanded.path, isDirectory: &isDirectory) {
            guard !isDirectory.boolValue else {
                throw AgentError.invalidPrompt("\(expanded.path) is a folder. Use folder_list, file_search, or file_count before document tools.")
            }
            return expanded
        }
    }
    if let item = context.request.contextItems.first(where: { ($0.kind == .file || $0.kind == .artifact || $0.kind == .extractedText) && $0.path != nil }),
       let path = item.path {
        return URL(fileURLWithPath: path)
    }
    if let item = try await context.store.mostRecentContextItem(where: { ($0.kind == .file || $0.kind == .artifact || $0.kind == .extractedText) && $0.path != nil }),
       let path = item.path {
        return URL(fileURLWithPath: path)
    }
    throw AgentError.invalidPrompt("I need a local file path or active file context.")
}

private func isSafeUserWriteDestination(_ url: URL, context: AUCToolExecutionContext) -> Bool {
    let path = url.standardizedFileURL.path
    let roots = [
        context.context.outputRoot.standardizedFileURL.path,
        context.context.workspaceRoot.standardizedFileURL.path
    ]
    return roots.contains { path == $0 || path.hasPrefix($0 + "/") }
}

private func remapSearchArgumentsToCountArguments(_ args: [String: JSONValue], prompt: String) -> [String: JSONValue] {
    var countArgs: [String: JSONValue] = [:]
    if let folder = args["folderPath"] {
        countArgs["folderPath"] = folder
    }
    if let ext = args["extension"],
       ext.stringValue?.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).isEmpty == false {
        countArgs["extension"] = ext
    }
    countArgs["recursive"] = .bool(promptImpliesRecursive(prompt))
    return countArgs
}

private func promptImpliesRecursive(_ prompt: String) -> Bool {
    let normalized = prompt.lowercased()
    return normalized.range(of: #"\b(recursive|recursively|including subfolders|include subfolders|inside subfolders|under)\b"#, options: .regularExpression) != nil
}

private func promptContainsAny(_ prompt: String, words: [String]) -> Bool {
    let tokens = prompt.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    return words.contains { tokens.contains($0) }
}

private struct ActionAssessment {
    let riskLabel: String
    let reason: String
    let requiresConfirmation: Bool
    let blocked: Bool
}

private enum ShellActionValidator {
    static func assess(command: String, workingDirectory: URL) -> ActionAssessment {
        let normalized = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = normalized.lowercased()
        let blockedPatterns = [
            #"rm\s+-[^;\n]*[rf]"#,
            #":\(\)\s*\{\s*:\|:"#,
            #"\bdd\b"#,
            #"\bmkfs\b"#,
            #"\bdiskutil\s+(erase|partition)"#,
            #">\s*/dev/"#,
            #"\bsudo\b"#
        ]
        if blockedPatterns.contains(where: { lowered.range(of: $0, options: .regularExpression) != nil }) {
            return ActionAssessment(riskLabel: "blocked", reason: "destructive or privileged shell pattern", requiresConfirmation: false, blocked: true)
        }
        let first = lowered.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).first.map(String.init) ?? ""
        let readOnlyCommands: Set<String> = [
            "pwd", "ls", "find", "stat", "du", "wc", "cat", "head", "tail", "mdls", "file",
            "echo", "grep", "rg", "sed", "awk", "sort", "uniq", "cut", "date", "whoami", "id"
        ]
        if readOnlyCommands.contains(first), !lowered.contains(" > "), !lowered.contains(">>"), !lowered.contains("| tee") {
            return ActionAssessment(riskLabel: "read_only", reason: "recognized read-only command", requiresConfirmation: false, blocked: false)
        }
        return ActionAssessment(riskLabel: "confirmation_required", reason: "command may write, mutate apps, or access broad state", requiresConfirmation: true, blocked: false)
    }
}

private enum AppleScriptActionValidator {
    static func assess(script: String) -> ActionAssessment {
        let lowered = script.lowercased()
        let blockedPatterns = [
            #"do shell script\s+\".*sudo"#,
            #"rm\s+-[^\"\n]*[rf]"#,
            #"keystroke\s+\".*\n"#
        ]
        if blockedPatterns.contains(where: { lowered.range(of: $0, options: .regularExpression) != nil }) {
            return ActionAssessment(riskLabel: "blocked", reason: "destructive or privileged AppleScript pattern", requiresConfirmation: false, blocked: true)
        }
        if lowered.contains("tell application") || lowered.contains("keystroke") || lowered.contains("click") || lowered.contains("do shell script") {
            return ActionAssessment(riskLabel: "confirmation_required", reason: "AppleScript controls apps or shell", requiresConfirmation: true, blocked: false)
        }
        return ActionAssessment(riskLabel: "read_only", reason: "no app-control mutation detected", requiresConfirmation: false, blocked: false)
    }
}

private func extractDocumentText(from file: URL) throws -> String {
    let ext = file.pathExtension.lowercased()
    let text: String
    switch ext {
    case "pdf":
        guard let document = PDFDocument(url: file) else {
            throw AgentError.executionFailed("Could not read PDF: \(file.lastPathComponent).")
        }
        text = (0..<document.pageCount)
            .compactMap { document.page(at: $0)?.string }
            .joined(separator: "\n\n")
    case "txt", "md", "csv", "json", "rtf":
        text = try String(contentsOf: file, encoding: .utf8)
    default:
        throw AgentError.invalidPrompt("AUC can read PDF, text, Markdown, CSV, JSON, and RTF files for now.")
    }
    let cleaned = text
        .replacingOccurrences(of: #"\s+\n"#, with: "\n", options: .regularExpression)
        .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleaned.isEmpty else {
        throw AgentError.executionFailed("No readable text was extracted from \(file.lastPathComponent).")
    }
    return cleaned
}

private func decodedText(from data: Data, response: URLResponse) -> String {
    if let text = String(data: data, encoding: .utf8) {
        return text
    }
    if let text = String(data: data, encoding: .isoLatin1) {
        return text
    }
    return String(decoding: data, as: UTF8.self)
}

private func extractedHTMLTitle(from text: String) -> String? {
    guard let regex = try? NSRegularExpression(pattern: #"<title[^>]*>(.*?)</title>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
        return nil
    }
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    guard let match = regex.firstMatch(in: text, range: range),
          let titleRange = Range(match.range(at: 1), in: text) else {
        return nil
    }
    let title = htmlDecoded(String(text[titleRange]))
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return title.isEmpty ? nil : title
}

private func readableText(from text: String, mimeType: String?) -> String {
    let lowerMime = mimeType?.lowercased() ?? ""
    if !lowerMime.contains("html") && !text.lowercased().contains("<html") {
        return text
            .replacingOccurrences(of: #"\s+\n"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var cleaned = text
    let removablePatterns = [
        #"<script\b[^>]*>.*?</script>"#,
        #"<style\b[^>]*>.*?</style>"#,
        #"<noscript\b[^>]*>.*?</noscript>"#,
        #"<!--.*?-->"#
    ]
    for pattern in removablePatterns {
        cleaned = cleaned.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
    }
    cleaned = cleaned
        .replacingOccurrences(of: #"</(p|div|section|article|main|header|footer|li|h[1-6]|br|tr)>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
        .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
    cleaned = htmlDecoded(cleaned)
        .replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
        .replacingOccurrences(of: #"\s+\n"#, with: "\n", options: .regularExpression)
        .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return cleaned
}

private func htmlDecoded(_ text: String) -> String {
    text
        .replacingOccurrences(of: "&nbsp;", with: " ")
        .replacingOccurrences(of: "&amp;", with: "&")
        .replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&quot;", with: "\"")
        .replacingOccurrences(of: "&#39;", with: "'")
        .replacingOccurrences(of: "&apos;", with: "'")
}

private func safeName(_ raw: String) -> String {
    let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
    let cleaned = raw.components(separatedBy: invalid).joined(separator: "-")
    return cleaned.isEmpty ? "auc-output" : cleaned
}

private func jsonString(from object: [String: JSONValue]) throws -> String {
    let data = try JSONEncoder().encode(JSONValue.object(object))
    return String(data: data, encoding: .utf8) ?? "{}"
}

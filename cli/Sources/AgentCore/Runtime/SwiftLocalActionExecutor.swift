import Foundation
import PDFKit

public struct SemanticSummaryResult: Equatable {
    public let answer: String
    public let transcript: URL?

    public init(answer: String, transcript: URL? = nil) {
        self.answer = answer
        self.transcript = transcript
    }
}

public protocol TextSemanticSummarizing: Sendable {
    func summarize(
        text: String,
        sourceLabel: String,
        instruction: String,
        context: AgentContext,
        taskID: UUID
    ) async throws -> SemanticSummaryResult
}

public final class OpenAITextSemanticSummarizer: TextSemanticSummarizing {
    private let endpoint: URL
    private let session: URLSession

    public init(
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!,
        session: URLSession = .shared
    ) {
        self.endpoint = endpoint
        self.session = session
    }

    public func summarize(
        text: String,
        sourceLabel: String,
        instruction: String,
        context: AgentContext,
        taskID: UUID
    ) async throws -> SemanticSummaryResult {
        guard let apiKey = PlannerCredentialStore.configuredOpenAIAPIKey(), !apiKey.isEmpty else {
            throw AgentError.missingDependency(
                "OpenAI API key is needed to summarize local document contents. Open Settings, paste your key in OpenAI Runtime, and save it."
            )
        }

        let excerpt = String(text.prefix(18_000))
        let systemPrompt = """
        You summarize local document text extracted by the native AUC Mac app.
        Follow the user's requested length and style exactly.
        Do not mention implementation details, file paths, or that text was extracted unless asked.
        If the text appears to be a statement or table, summarize the business meaning rather than reciting metadata.
        """
        let userPrompt = """
        Source: \(sourceLabel)
        Request: \(instruction)

        Document text:
        \(excerpt)
        """

        var body: [String: Any] = [
            "model": PlannerCredentialStore.resolvedModel(),
            "input": [
                [
                    "role": "system",
                    "content": [["type": "input_text", "text": systemPrompt]]
                ],
                [
                    "role": "user",
                    "content": [["type": "input_text", "text": userPrompt]]
                ]
            ]
        ]
        let reasoningEffort = PlannerCredentialStore.resolvedReasoningEffort()
        if reasoningEffort != "none" {
            body["reasoning"] = ["effort": reasoningEffort]
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = String(data: data, encoding: .utf8) ?? "OpenAI summarization failed."
            throw AgentError.executionFailed("OpenAI summarization failed: \(message)")
        }
        let answer = Self.outputText(from: data)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let answer, !answer.isEmpty else {
            throw AgentError.executionFailed("OpenAI summarization completed without returning text.")
        }

        let transcript = try writeTranscript(
            sourceLabel: sourceLabel,
            instruction: instruction,
            answer: answer,
            outputRoot: context.outputRoot,
            taskID: taskID
        )
        return SemanticSummaryResult(answer: answer, transcript: transcript)
    }

    private func writeTranscript(sourceLabel: String, instruction: String, answer: String, outputRoot: URL, taskID: UUID) throws -> URL {
        let directory = outputRoot.appendingPathComponent("openai-summaries", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("\(taskID.uuidString).md")
        let body = """
        # OpenAI summary

        Source: \(sourceLabel)

        Request: \(instruction)

        \(answer)
        """
        try body.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    private static func outputText(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        var matches: [String] = []
        collectOutputText(root, into: &matches)
        return matches.first
    }

    private static func collectOutputText(_ value: Any, into matches: inout [String]) {
        if let object = value as? [String: Any] {
            if object["type"] as? String == "output_text",
               let text = object["text"] as? String {
                matches.append(text)
            }
            for child in object.values {
                collectOutputText(child, into: &matches)
            }
        } else if let array = value as? [Any] {
            for child in array {
                collectOutputText(child, into: &matches)
            }
        }
    }
}

public final class SwiftLocalActionExecutor: RuntimeTaskExecutor {
    private let summarizer: TextSemanticSummarizing

    public init(summarizer: TextSemanticSummarizing = OpenAITextSemanticSummarizer()) {
        self.summarizer = summarizer
    }

    public func execute(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        let normalized = request.prompt.lowercased()
        if let route = request.metadata["local.route"], route != "none" {
            switch route {
            case "open_file":
                return try await openLocalFile(request: request, context: context, store: store, emit: emit)
            case "send_message":
                if shouldGenerateSummaryBeforeSending(request: request) {
                    return try await summarizeThenSendMessage(request: request, context: context, store: store, emit: emit)
                }
                return try await sendMessage(request: request, store: store, emit: emit)
            case "summarize_text", "read_file":
                return try await summarizeActiveFile(request: request, context: context, store: store, emit: emit)
            case "share_draft":
                return try await composeShareDraft(request: request, store: store, emit: emit)
            case "inspect_file":
                if isSemanticDocumentPrompt(normalized, contextItems: request.contextItems) {
                    return try await summarizeActiveFile(request: request, context: context, store: store, emit: emit)
                }
                return try await inspectActiveFile(request: request, store: store, emit: emit)
            case "convert_pdf_to_docx":
                return try await convertPDFToDOCX(request: request, store: store, emit: emit)
            case "save_csv":
                return try await saveContextAsCSV(context: context, store: store, emit: emit)
            case "reveal_artifact":
                return try await revealLatestArtifact(store: store, emit: emit)
            case "open_app":
                return try await openKnownApp(request: request, emit: emit)
            case "open_folder":
                return try await openCommonFolder(request: request, context: context, emit: emit)
            case "open_url":
                return try await openURL(request: request, emit: emit)
            case "web_search":
                return try await openWebSearch(request: request, emit: emit)
            default:
                break
            }
        }
        if isInspectActiveFilePrompt(normalized, contextItems: request.contextItems) {
            if isSemanticDocumentPrompt(normalized, contextItems: request.contextItems) {
                return try await summarizeActiveFile(request: request, context: context, store: store, emit: emit)
            }
            return try await inspectActiveFile(request: request, store: store, emit: emit)
        }
        if isCapabilityQuestionPrompt(normalized) {
            return describeAUCToolSurface(request: request, contextItems: request.contextItems, emit: emit)
        }
        if isOpenLatestDownloadsPrompt(normalized) {
            return try await openLatestDownload(request: request, context: context, emit: emit)
        }
        if isWebSearchPrompt(normalized) {
            return try await openWebSearch(request: request, emit: emit)
        }
        if isOpenURLPrompt(normalized) {
            return try await openURL(request: request, emit: emit)
        }
        if isOpenCommonFolderPrompt(normalized) {
            return try await openCommonFolder(request: request, context: context, emit: emit)
        }
        if isOpenLocalFilePrompt(normalized, contextItems: request.contextItems) {
            return try await openLocalFile(request: request, context: context, store: store, emit: emit)
        }
        if isOpenKnownAppPrompt(normalized) {
            return try await openKnownApp(request: request, emit: emit)
        }
        if isSendMessagePrompt(normalized) {
            if shouldGenerateSummaryBeforeSending(request: request) {
                return try await summarizeThenSendMessage(request: request, context: context, store: store, emit: emit)
            }
            return try await sendMessage(request: request, store: store, emit: emit)
        }
        if isShareDraftPrompt(normalized) {
            return try await composeShareDraft(request: request, store: store, emit: emit)
        }
        if isSaveCSVPrompt(normalized) {
            return try await saveContextAsCSV(context: context, store: store, emit: emit)
        }
        if isRevealArtifactPrompt(normalized) {
            return try await revealLatestArtifact(store: store, emit: emit)
        }
        if isPDFToDOCXPrompt(normalized) {
            return try await convertPDFToDOCX(request: request, store: store, emit: emit)
        }
        throw AgentError.unsupportedPromptWithSuggestion("No native Swift local action matched this prompt.")
    }

    public func canHandle(_ prompt: String) -> Bool {
        canHandle(prompt, contextItems: [])
    }

    public func canHandle(_ prompt: String, contextItems: [RecentContextItem]) -> Bool {
        let normalized = prompt.lowercased()
        return isInspectActiveFilePrompt(normalized, contextItems: contextItems)
            || isCapabilityQuestionPrompt(normalized)
            || isOpenLatestDownloadsPrompt(normalized)
            || isWebSearchPrompt(normalized)
            || isOpenURLPrompt(normalized)
            || isOpenCommonFolderPrompt(normalized)
            || isOpenLocalFilePrompt(normalized, contextItems: contextItems)
            || isOpenKnownAppPrompt(normalized)
            || isSendMessagePrompt(normalized)
            || isSemanticDocumentPrompt(normalized, contextItems: contextItems)
            || isShareDraftPrompt(normalized)
            || isSaveCSVPrompt(normalized)
            || isRevealArtifactPrompt(normalized)
            || isPDFToDOCXPrompt(normalized)
    }

    private func isOpenLatestDownloadsPrompt(_ prompt: String) -> Bool {
        prompt.contains("latest") && prompt.contains("download") && containsAnyWord(["open", "find"], in: prompt)
    }

    private func isCapabilityQuestionPrompt(_ prompt: String) -> Bool {
        let mentionsCapability = prompt.contains("can't")
            || prompt.contains("cannot")
            || prompt.contains("why can")
            || prompt.contains("why can't")
            || prompt.contains("use the tools")
            || prompt.contains("tools")
            || prompt.contains("mac app")
            || prompt.contains("run this")
        guard mentionsCapability else { return false }
        return prompt.contains("tool")
            || prompt.contains("mac app")
            || prompt.contains("run")
            || prompt.contains("open")
            || prompt.contains("execute")
    }

    private func isWebSearchPrompt(_ prompt: String) -> Bool {
        prompt.range(of: #"\b(search|google|look up)\b"#, options: .regularExpression) != nil
            && !prompt.contains("download")
            && !prompt.contains("save")
            && !prompt.contains("email")
            && !prompt.contains("send")
    }

    private func isOpenURLPrompt(_ prompt: String) -> Bool {
        containsAnyWord(["open", "visit", "show", "go"], in: prompt)
            && (explicitURL(in: prompt) != nil || domainURL(in: prompt) != nil)
    }

    private func isOpenKnownAppPrompt(_ prompt: String) -> Bool {
        containsAnyWord(["open", "launch", "show"], in: prompt)
            && knownAppName(in: prompt) != nil
    }

    private func isOpenCommonFolderPrompt(_ prompt: String) -> Bool {
        containsAnyWord(["open", "show", "reveal"], in: prompt)
            && !prompt.contains("file")
            && !prompt.contains("pdf")
            && !prompt.contains("docx")
            && !prompt.contains("csv")
            && commonFolderURL(for: prompt, context: nil) != nil
    }

    private func isOpenLocalFilePrompt(_ prompt: String, contextItems: [RecentContextItem]) -> Bool {
        containsAnyWord(["open", "view", "show", "launch"], in: prompt)
            && (
                prompt.contains("file")
                    || prompt.contains("pdf")
                    || prompt.contains("docx")
                    || prompt.contains("/")
                    || prompt.contains("northstar")
                    || hasFileExtensionMention(in: prompt)
                    || (hasContextReference(in: prompt) && hasUsableFileContext(contextItems))
            )
    }

    private func isShareDraftPrompt(_ prompt: String) -> Bool {
        containsAnyWord(["send", "email", "mail", "share", "message", "text"], in: prompt)
            && (
                prompt.contains(" it")
                    || prompt.contains(" this")
                    || prompt.contains(" file")
                    || prompt.contains("artifact")
                    || prompt.contains("@")
                    || prompt.contains("attachment")
                    || prompt.contains("docx")
                    || prompt.contains("pdf")
                    || prompt.contains("csv")
            )
    }

    private func isSendMessagePrompt(_ prompt: String) -> Bool {
        containsAnyWord(["send", "text", "message", "imessage", "email", "mail"], in: prompt)
            && !prompt.contains("draft")
            && (prompt.contains("@") || prompt.range(of: #"\+?\d[\d\s().-]{6,}\d"#, options: .regularExpression) != nil)
    }

    private func isSemanticDocumentPrompt(_ prompt: String, contextItems: [RecentContextItem]) -> Bool {
        guard hasUsableFileContext(contextItems) else { return false }
        let asksForSummary = prompt.contains("summarize")
            || prompt.contains("summary")
            || prompt.contains("one line")
            || prompt.contains("one-line")
            || prompt.contains("tl;dr")
        let readsPDF = prompt.contains("read") && prompt.contains("pdf")
        return asksForSummary || readsPDF
    }

    private func isInspectActiveFilePrompt(_ prompt: String, contextItems: [RecentContextItem]) -> Bool {
        let asksToInspect = prompt.contains("content")
            || prompt.contains("contents")
            || prompt.contains("check")
            || prompt.contains("read")
            || prompt.contains("inspect")
            || prompt.contains("summarize")
            || prompt.contains("what is this file")
            || prompt.contains("what's this file")
            || prompt.contains("describe this file")
            || prompt.contains("tell me about this file")
        return asksToInspect
            && (hasContextReference(in: prompt) || prompt.contains("file"))
            && hasUsableFileContext(contextItems)
    }

    private func isSaveCSVPrompt(_ prompt: String) -> Bool {
        prompt.contains("save") && prompt.contains("csv")
    }

    private func isRevealArtifactPrompt(_ prompt: String) -> Bool {
        (prompt.contains("show") || prompt.contains("reveal") || prompt.contains("where"))
            && (prompt.contains("saved") || prompt.contains("artifact") || prompt.contains("csv"))
    }

    private func isPDFToDOCXPrompt(_ prompt: String) -> Bool {
        (prompt.contains("convert") || prompt.contains("make") || prompt.contains("turn"))
            && (prompt.contains("docx") || prompt.contains("word"))
            && (prompt.contains("pdf") || prompt.contains("file") || prompt.contains("this") || prompt.contains("northstar"))
    }

    private func openLatestDownload(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "file.findLatest", message: "Finding latest file in Downloads", progress: 0.35))
        let downloads = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        let fallback = try latestRegularFile(in: downloads)
        let latest = try latestMatchingFile(
            in: downloads,
            query: searchTokens(from: request.prompt.lowercased()).joined(separator: " "),
            fileType: wantedFileExtension(from: request.prompt.lowercased()),
            ordering: "latest"
        ) ?? fallback
        emit(TaskEvent(kind: .stageChanged, stage: "file.open", message: "Opening \(latest.lastPathComponent)", progress: 0.65))
        _ = try ProcessRunner.run("/usr/bin/open", arguments: [latest.path])

        let item = RecentContextItem(
            id: "file:\(latest.path)",
            kind: .file,
            label: latest.lastPathComponent,
            value: latest.path,
            path: latest.path,
            source: "opened by auc Swift runtime",
            confidence: 0.95,
            supportedActions: ["open", "summarize", "query", "export"]
        )
        return RuntimeExecutionResult(
            answer: "Opened latest Downloads file: \(latest.lastPathComponent)\nPath: \(latest.path)",
            contextItems: [item],
            verifierMessage: "Verified latest file exists and macOS accepted the open request."
        )
    }

    private func describeAUCToolSurface(
        request: OpenCodeExecutionRequest,
        contextItems: [RecentContextItem],
        emit: @escaping (TaskEvent) -> Void
    ) -> RuntimeExecutionResult {
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "tools.describe",
            message: "Checking available AUC tools",
            progress: 0.55,
            contextItems: contextItems
        ))
        let contextLine = contextItems.first(where: { $0.kind.canBecomeActiveContext && $0.path != nil })
            .map { "I also have active context for \($0.label), so follow-ups like 'open this', 'check this', 'convert it', or 'email it' should stay on the native path." }
            ?? "If a task says 'this' or 'it', I need an active file/artifact context from a previous AUC action."
        let answer = """
        You're right. AUC should use its native Swift tools for Mac actions, not answer like a detached chatbot.

        Available native tools:
        - Open apps, URLs, common folders, and local files.
        - Search the web in the browser.
        - Inspect active local files, including PDF/text/CSV/Markdown previews.
        - Convert an active PDF to DOCX under managed outputs.
        - Prepare Mail or Messages drafts with confirmed attachments.
        - Save CSV artifacts and reveal saved outputs in Finder.

        \(contextLine)

        The fix is that local/action-shaped prompts must route through SwiftLocalActionExecutor first. OpenAI should only parse ambiguous intent or handle web/reasoning tasks, not claim the Mac tools are unavailable.
        """
        return RuntimeExecutionResult(
            answer: answer,
            contextItems: contextItems,
            verifierMessage: "Reported the native AUC tool surface from the Swift runtime."
        )
    }

    private func openWebSearch(
        request: OpenCodeExecutionRequest,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        let query = searchQuery(in: request.prompt)
        guard !query.isEmpty, let url = searchURL(for: query) else {
            throw AgentError.invalidPrompt("I need a search query to open.")
        }
        emit(TaskEvent(kind: .stageChanged, stage: "browser.search", message: "Opening web search for \(query)", progress: 0.60))
        try openURLWithMacOS(url)
        return RuntimeExecutionResult(
            answer: "Opened web search for \(query)",
            contextItems: [
                RecentContextItem(
                    id: "browser-search:\(query)",
                    kind: .browserObservation,
                    label: query,
                    value: url.absoluteString,
                    source: "opened by auc Swift runtime",
                    confidence: 0.90,
                    supportedActions: ["open", "summarize"]
                )
            ],
            verifierMessage: "macOS accepted the browser search open request."
        )
    }

    private func openURL(
        request: OpenCodeExecutionRequest,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        guard let url = explicitURL(in: request.prompt.lowercased()) ?? domainURL(in: request.prompt.lowercased()) else {
            throw AgentError.invalidPrompt("I could not find a URL to open.")
        }
        emit(TaskEvent(kind: .stageChanged, stage: "browser.open", message: "Opening \(url.absoluteString)", progress: 0.65))
        try openURLWithMacOS(url)
        return RuntimeExecutionResult(
            answer: "Opened \(url.absoluteString)",
            verifierMessage: "macOS accepted the URL open request."
        )
    }

    private func openKnownApp(
        request: OpenCodeExecutionRequest,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        guard let appName = knownAppName(in: request.prompt.lowercased()) else {
            throw AgentError.invalidPrompt("I could not identify a known app to open.")
        }
        emit(TaskEvent(kind: .stageChanged, stage: "app.open", message: "Opening \(appName)", progress: 0.65))
        let result = try ProcessRunner.run("/usr/bin/open", arguments: ["-a", appName])
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("Could not open \(appName): \(result.standardError)")
        }
        return RuntimeExecutionResult(
            answer: "Opened \(appName)",
            verifierMessage: "macOS accepted the app open request."
        )
    }

    private func openCommonFolder(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        guard let folder = commonFolderURL(for: request.prompt.lowercased(), context: context) else {
            throw AgentError.invalidPrompt("I could not identify a folder to open.")
        }
        emit(TaskEvent(kind: .stageChanged, stage: "folder.open", message: "Opening \(folder.path)", progress: 0.65))
        try openURLWithMacOS(folder)
        let item = RecentContextItem(
            id: "folder:\(folder.path)",
            kind: .folder,
            label: folder.lastPathComponent,
            value: folder.path,
            path: folder.path,
            source: "opened by auc Swift runtime",
            confidence: 0.95,
            supportedActions: ["open", "search", "list"]
        )
        return RuntimeExecutionResult(
            answer: "Opened folder: \(folder.path)",
            contextItems: [item],
            verifierMessage: "macOS accepted the folder open request."
        )
    }

    private func composeShareDraft(
        request: OpenCodeExecutionRequest,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "context.resolveReference", message: "Resolving item to share", progress: 0.25))
        let attachments = try await shareAttachments(request: request, store: store)
        let recipient = try recipientAddress(in: request.prompt)
        let useMail = request.prompt.localizedCaseInsensitiveContains("email")
            || request.prompt.localizedCaseInsensitiveContains("mail")
            || recipient.contains("@")
        if useMail {
            return try composeMailDraft(
                recipient: recipient,
                attachments: attachments,
                request: request,
                emit: emit
            )
        }
        return try composeMessageDraft(
            recipient: recipient,
            attachments: attachments,
            request: request,
            emit: emit
        )
    }

    private func summarizeActiveFile(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "context.resolveReference",
            message: "Resolving active document",
            progress: 0.25,
            contextItems: request.contextItems
        ))
        guard let item = try await resolveActiveFileItem(request: request, store: store),
              let path = item.path else {
            throw AgentError.invalidPrompt("I need an active file to summarize. Open or select the PDF first, then ask again.")
        }

        let source = URL(fileURLWithPath: path)
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "document.extractText",
            message: "Reading \(source.lastPathComponent)",
            progress: 0.42,
            contextItems: [item]
        ))
        let text = try documentText(from: source)
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "document.summarize",
            message: "Summarizing with OpenAI",
            progress: 0.68,
            contextItems: [item]
        ))
        let summary = try await summarizer.summarize(
            text: text,
            sourceLabel: source.lastPathComponent,
            instruction: semanticInstruction(for: request.prompt),
            context: context,
            taskID: request.taskID
        )
        return RuntimeExecutionResult(
            answer: summary.answer,
            artifacts: [],
            contextItems: [item],
            verifierMessage: "Summarized \(source.lastPathComponent) after local text extraction."
        )
    }

    private func summarizeThenSendMessage(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "context.resolveReference",
            message: "Resolving document to summarize",
            progress: 0.20,
            contextItems: request.contextItems
        ))
        guard let item = try await resolveActiveFileItem(request: request, store: store),
              let path = item.path else {
            throw AgentError.invalidPrompt("I need an active file before I can summarize and send it. Open or select the PDF first.")
        }
        let source = URL(fileURLWithPath: path)
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "document.extractText",
            message: "Reading \(source.lastPathComponent)",
            progress: 0.38,
            contextItems: [item]
        ))
        let text = try documentText(from: source)
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "document.summarize",
            message: "Creating message body",
            progress: 0.58,
            contextItems: [item]
        ))
        let summary = try await summarizer.summarize(
            text: text,
            sourceLabel: source.lastPathComponent,
            instruction: semanticInstruction(for: request.prompt),
            context: context,
            taskID: request.taskID
        )

        var metadata = request.metadata
        metadata["local.route"] = "send_message"
        metadata["local.messageBody"] = summary.answer
        metadata["local.generatedSummary"] = summary.answer
        metadata["local.summarySourcePath"] = source.path
        metadata["local.normalizedPrompt"] = request.prompt
        if let transcript = summary.transcript {
            metadata["local.summaryTranscript"] = transcript.path
        }
        let sendRequest = OpenCodeExecutionRequest(
            taskID: request.taskID,
            prompt: request.prompt,
            workingDirectory: request.workingDirectory,
            outputRoot: request.outputRoot,
            contextItems: [item],
            metadata: metadata
        )
        return try await sendMessage(request: sendRequest, store: store, emit: emit)
    }

    private func shouldGenerateSummaryBeforeSending(request: OpenCodeExecutionRequest) -> Bool {
        let prompt = request.prompt.lowercased()
        guard isSendMessagePrompt(prompt) else { return false }
        let body = request.metadata["local.messageBody"]?.lowercased() ?? ""
        return prompt.contains("summar")
            || prompt.contains("one line")
            || prompt.contains("one-line")
            || prompt.contains("read")
            || body.contains("summary")
            || body.contains("current active file")
            || body.contains("current file")
    }

    private func sendMessage(
        request: OpenCodeExecutionRequest,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "send.resolve",
            message: "Resolving recipient and message",
            progress: 0.35,
            contextItems: request.contextItems
        ))

        let recipient = (request.metadata["local.recipient"]?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? (try? recipientAddress(in: request.prompt))
        let body = (request.metadata["local.messageBody"]?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? messageBody(in: request.prompt, recipient: recipient)
        guard let recipient, !recipient.isEmpty else {
            return RuntimeExecutionResult(
                answer: "Who should I send this to?",
                contextItems: request.contextItems,
                verifierMessage: "Recipient is required before AUC can request send confirmation."
            )
        }
        guard let body, !body.isEmpty else {
            let item = RecentContextItem(
                id: "recipient:\(recipient)",
                kind: .recipient,
                label: recipient,
                value: recipient,
                source: "pending native send by auc Swift runtime",
                confidence: 0.85,
                supportedActions: ["send"]
            )
            return RuntimeExecutionResult(
                answer: "What should I send to \(recipient)?",
                contextItems: [item],
                verifierMessage: "Message body is required before AUC can request send confirmation."
            )
        }

        let attachments = sendAttachments(request: request)
        let targetApp = targetSendApp(request: request, recipient: recipient)
        var metadata = request.metadata
        metadata["local.route"] = "send_message"
        metadata["local.recipient"] = recipient
        metadata["local.messageBody"] = body
        metadata["local.targetApp"] = targetApp
        metadata["local.attachments"] = attachments.map(\.path).joined(separator: "\n")
        metadata["local.normalizedPrompt"] = request.prompt

        let item = RecentContextItem(
            id: "recipient:\(recipient)",
            kind: .recipient,
            label: recipient,
            value: recipient,
            source: "native send by auc Swift runtime",
            confidence: 0.92,
            supportedActions: ["send"]
        )

        guard request.metadata["allowSend"] == "true" else {
            emit(TaskEvent(
                kind: .confirmationRequired,
                stage: "send.confirmation",
                message: "Send \(targetApp) message to \(recipient)?",
                progress: 0.72,
                artifactPaths: attachments,
                contextItems: [item],
                metadata: metadata
            ))
            return RuntimeExecutionResult(
                answer: "Ready to send via \(targetApp) after confirmation.\nTo: \(recipient)\nMessage: \(body)",
                artifacts: attachments,
                contextItems: [item],
                verifierMessage: "Waiting for user confirmation before sending.",
                awaitingConfirmation: true
            )
        }

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "send.native",
            message: "Sending via \(targetApp)",
            progress: 0.70,
            artifactPaths: attachments,
            contextItems: [item]
        ))
        let result = targetApp == "Mail"
            ? try sendMail(recipient: recipient, body: body, attachments: attachments)
            : try sendIMessage(recipient: recipient, body: body, attachments: attachments)
        guard result.terminationStatus == 0 else {
            let detail = result.standardError.isEmpty ? result.standardOutput : result.standardError
            if AppleEventsPermissionFailure.isDenied(detail) {
                if targetApp == "Messages" {
                    try? openMessagesDraftURL(recipient: recipient, body: body, attachments: attachments)
                }
                return RuntimeExecutionResult(
                    answer: AppleEventsPermissionFailure.userMessage(
                        targetApp: targetApp,
                        fallbackDraftOpened: targetApp == "Messages"
                    ),
                    artifacts: attachments,
                    contextItems: [item],
                    verifierMessage: "\(targetApp) send is blocked by macOS Automation permission. Details: \(detail)",
                    finalStatus: .blockedPermission
                )
            }
            throw AgentError.executionFailed("\(targetApp) did not accept the send request. \(detail)")
        }
        return RuntimeExecutionResult(
            answer: "Sent via \(targetApp) to \(recipient): \(body)",
            artifacts: attachments,
            contextItems: [item],
            verifierMessage: "\(targetApp) accepted the native send request."
        )
    }

    private func openLocalFile(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "file.resolveReference", message: "Resolving local file", progress: 0.30))
        let file = try await resolveOpenFileSource(request: request, store: store)
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw AgentError.invalidPrompt("The selected file no longer exists at \(file.path).")
        }

        let preferredApp = knownAppName(in: request.prompt.lowercased())
        let openMessage = preferredApp.map { "Opening \(file.lastPathComponent) in \($0)" } ?? "Opening \(file.lastPathComponent)"
        emit(TaskEvent(kind: .stageChanged, stage: "file.open", message: openMessage, progress: 0.70))
        let arguments = preferredApp.map { ["-a", $0, file.path] } ?? [file.path]
        let result = try ProcessRunner.run("/usr/bin/open", arguments: arguments)
        guard result.terminationStatus == 0 else {
            let detail = result.standardError.isEmpty ? result.standardOutput : result.standardError
            throw AgentError.executionFailed("macOS could not open \(file.lastPathComponent). \(detail)")
        }

        let item = RecentContextItem(
            id: "file:\(file.path)",
            kind: .file,
            label: file.lastPathComponent,
            value: file.path,
            path: file.path,
            source: "opened by auc Swift runtime",
            confidence: 0.98,
            supportedActions: ["open", "summarize", "query", "convert", "export"]
        )
        return RuntimeExecutionResult(
            answer: preferredApp.map { "Opened \(file.lastPathComponent) in \($0)\nPath: \(file.path)" } ?? "Opened \(file.lastPathComponent)\nPath: \(file.path)",
            contextItems: [item],
            verifierMessage: "Verified the file exists and macOS accepted the open request."
        )
    }

    private func inspectActiveFile(
        request: OpenCodeExecutionRequest,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "context.resolveReference", message: "Resolving active file context", progress: 0.30))
        guard let item = try await resolveActiveFileItem(request: request, store: store),
              let path = item.path else {
            throw AgentError.invalidPrompt("I do not have an active file yet. Open or select a file first.")
        }

        let fileURL = URL(fileURLWithPath: path)
        let values = try fileURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .typeIdentifierKey])
        let size = values.fileSize.map {
            ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file)
        } ?? "unknown size"
        let modified = values.contentModificationDate.map { Self.dateFormatter.string(from: $0) } ?? "unknown modified date"
        let type = values.typeIdentifier ?? fileURL.pathExtension.uppercased()
        let contentPreview = try readContentPreview(from: fileURL)
        let answer = [
            fileURL.lastPathComponent,
            "Type: \(type)",
            "Size: \(size)",
            "Modified: \(modified)",
            "Path: \(fileURL.path)",
            contentPreview.map { "Contents:\n\($0)" }
        ].compactMap { $0 }.joined(separator: "\n")

        return RuntimeExecutionResult(
            answer: answer,
            contextItems: [item],
            verifierMessage: contentPreview == nil
                ? "Read file metadata from the active context path."
                : "Read file contents from the active context path."
        )
    }

    private func saveContextAsCSV(
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "artifact.writeCsv", message: "Writing CSV under managed outputs", progress: 0.45))
        guard let item = try await store.mostRecentContextItem(where: { $0.kind == .file && $0.path != nil }),
              let path = item.path else {
            throw AgentError.invalidPrompt("I do not have file context to export yet.")
        }
        try context.ensureManagedDirectories()
        let source = URL(fileURLWithPath: path)
        let output = context.outputRoot.appendingPathComponent("auc_export_\(Self.slugFormatter.string(from: Date())).csv")
        let escapedPath = source.path.replacingOccurrences(of: "\"", with: "\"\"")
        let csv = "label,path,source\n\"\(source.lastPathComponent)\",\"\(escapedPath)\",\"active context\"\n"
        try csv.write(to: output, atomically: true, encoding: .utf8)
        let size = try FileManager.default.attributesOfItem(atPath: output.path)[.size] as? NSNumber
        guard (size?.intValue ?? 0) > 0 else {
            throw AgentError.verificationFailed("CSV was written but empty.")
        }

        let artifact = RecentContextItem(
            id: "artifact:\(output.path)",
            kind: .artifact,
            label: output.lastPathComponent,
            value: output.path,
            path: output.path,
            source: "CSV generated by auc Swift runtime",
            confidence: 0.95,
            supportedActions: ["open", "send", "reveal"]
        )
        return RuntimeExecutionResult(
            answer: "Saved CSV: \(output.lastPathComponent)\nPath: \(output.path)",
            artifacts: [output],
            contextItems: [artifact],
            verifierMessage: "Verified CSV exists under managed outputs."
        )
    }

    private func revealLatestArtifact(
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "artifact.reveal", message: "Revealing latest artifact", progress: 0.50))
        guard let item = try await store.mostRecentContextItem(where: { $0.kind == .artifact && $0.path != nil }),
              let path = item.path else {
            throw AgentError.invalidPrompt("I do not have a saved artifact to reveal yet.")
        }
        _ = try ProcessRunner.run("/usr/bin/open", arguments: ["-R", path])
        return RuntimeExecutionResult(
            answer: "Revealed saved artifact: \(path)",
            contextItems: [item],
            verifierMessage: "Asked Finder to reveal the saved artifact."
        )
    }

    private func convertPDFToDOCX(
        request: OpenCodeExecutionRequest,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "context.resolveReference", message: "Resolving active PDF file", progress: 0.25))
        let source = try await resolvePDFSource(request: request, store: store)
        guard FileManager.default.fileExists(atPath: source.path) else {
            throw AgentError.invalidPrompt("The selected PDF no longer exists at \(source.path).")
        }

        emit(TaskEvent(kind: .stageChanged, stage: "document.extractText", message: "Reading text from \(source.lastPathComponent)", progress: 0.45))
        let extractedText = extractPDFText(from: source)
        let outputDirectory = request.outputRoot.appendingPathComponent("documents", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let output = outputDirectory
            .appendingPathComponent(source.deletingPathExtension().lastPathComponent)
            .appendingPathExtension("docx")
        let rtf = try writeRTFDocument(source: source, text: extractedText, outputRoot: request.outputRoot, taskID: request.taskID)

        emit(TaskEvent(kind: .stageChanged, stage: "document.convertPdfToDocx", message: "Writing DOCX under managed outputs", progress: 0.70))
        let result = try ProcessRunner.run(
            "/usr/bin/textutil",
            arguments: ["-convert", "docx", "-output", output.path, rtf.path]
        )
        guard result.terminationStatus == 0, FileManager.default.fileExists(atPath: output.path) else {
            let detail = result.standardError.isEmpty ? result.standardOutput : result.standardError
            throw AgentError.executionFailed("Could not create DOCX using textutil. \(detail)")
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: output.path)
        guard (attributes[.size] as? NSNumber)?.intValue ?? 0 > 0 else {
            throw AgentError.verificationFailed("DOCX was created but empty.")
        }

        let artifact = RecentContextItem(
            id: "artifact:\(output.path)",
            kind: .artifact,
            label: output.lastPathComponent,
            value: output.path,
            path: output.path,
            source: "PDF converted by auc Swift runtime",
            confidence: 0.95,
            supportedActions: ["open", "send", "reveal"]
        )
        return RuntimeExecutionResult(
            answer: "Converted \(source.lastPathComponent) to \(output.lastPathComponent)\nPath: \(output.path)",
            artifacts: [output],
            contextItems: [artifact],
            verifierMessage: "Verified DOCX exists under managed outputs."
        )
    }

    private func resolvePDFSource(request: OpenCodeExecutionRequest, store: TaskRecordStore) async throws -> URL {
        if let item = request.contextItems.first(where: { item in
            guard let path = item.path else { return false }
            return item.kind.canBecomeActiveContext && path.lowercased().hasSuffix(".pdf")
        }), let path = item.path {
            return URL(fileURLWithPath: path)
        }
        if let item = try await store.mostRecentContextItem(where: { item in
            guard let path = item.path else { return false }
            return item.kind.canBecomeActiveContext && path.lowercased().hasSuffix(".pdf")
        }), let path = item.path {
            return URL(fileURLWithPath: path)
        }
        throw AgentError.invalidPrompt("I need a selected PDF to convert. Open or select the PDF first, then ask to convert it to DOCX.")
    }

    private func resolveOpenFileSource(request: OpenCodeExecutionRequest, store: TaskRecordStore) async throws -> URL {
        let prompt = request.prompt.lowercased()
        if let planned = try resolvePlannedOpenFileSource(request: request) {
            return planned
        }
        if let explicitPath = explicitPath(in: request.prompt) {
            let expanded = explicitPath.replacingOccurrences(
                of: "~",
                with: FileManager.default.homeDirectoryForCurrentUser.path,
                options: [.anchored]
            )
            return URL(fileURLWithPath: expanded)
        }

        if let item = request.contextItems.first(where: { item in
            guard let path = item.path else { return false }
            return item.kind.canBecomeActiveContext && fileURL(URL(fileURLWithPath: path), matches: prompt)
        }), let path = item.path {
            return URL(fileURLWithPath: path)
        }

        if let item = try await store.mostRecentContextItem(where: { item in
            guard let path = item.path else { return false }
            return item.kind.canBecomeActiveContext && fileURL(URL(fileURLWithPath: path), matches: prompt)
        }), let path = item.path {
            return URL(fileURLWithPath: path)
        }

        if let found = try findFileMatching(prompt: prompt, in: candidateSearchDirectories()) {
            return found
        }

        if let item = request.contextItems.first(where: { $0.kind.canBecomeActiveContext && $0.path != nil }),
           let path = item.path {
            return URL(fileURLWithPath: path)
        }
        if let item = try await store.mostRecentContextItem(where: { $0.kind.canBecomeActiveContext && $0.path != nil }),
           let path = item.path {
            return URL(fileURLWithPath: path)
        }
        throw AgentError.invalidPrompt("I could not find a local file matching this request. Include the file path or open the file once with auc.")
    }

    private func resolvePlannedOpenFileSource(request: OpenCodeExecutionRequest) throws -> URL? {
        guard request.metadata["local.route"] == "open_file" else { return nil }
        let folder = request.metadata["local.folder"].flatMap(folderURL)
        let directories = folder.map { [$0] } ?? candidateSearchDirectories()
        let query = request.metadata["local.query"] ?? searchTokens(from: request.prompt).joined(separator: " ")
        let fileType = request.metadata["local.fileType"] ?? wantedFileExtension(from: request.prompt.lowercased())
        let ordering = request.metadata["local.ordering"] ?? (request.prompt.localizedCaseInsensitiveContains("latest") ? "latest" : "")
        for directory in directories {
            if let match = try latestMatchingFile(in: directory, query: query, fileType: fileType, ordering: ordering) {
                return match
            }
        }
        return nil
    }

    private func resolveActiveFileItem(request: OpenCodeExecutionRequest, store: TaskRecordStore) async throws -> RecentContextItem? {
        if let item = request.contextItems.first(where: { item in
            guard item.kind.canBecomeActiveContext, item.path != nil else { return false }
            return item.kind == .file || item.kind == .artifact
        }) {
            return item
        }
        return try await store.mostRecentContextItem(where: { item in
            guard item.kind.canBecomeActiveContext, item.path != nil else { return false }
            return item.kind == .file || item.kind == .artifact
        })
    }

    private func readContentPreview(from url: URL) throws -> String? {
        let ext = url.pathExtension.lowercased()
        let maxCharacters = 2_400
        let text: String?
        switch ext {
        case "pdf":
            text = extractPDFText(from: url)
        case "txt", "md", "csv", "json", "rtf":
            text = try String(contentsOf: url, encoding: .utf8)
        default:
            text = nil
        }
        guard let cleaned = text?
            .replacingOccurrences(of: #"\s+\n"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !cleaned.isEmpty else {
            return nil
        }
        if cleaned.count <= maxCharacters {
            return cleaned
        }
        let end = cleaned.index(cleaned.startIndex, offsetBy: maxCharacters)
        return String(cleaned[..<end]) + "\n..."
    }

    private func documentText(from url: URL) throws -> String {
        let ext = url.pathExtension.lowercased()
        let raw: String
        switch ext {
        case "pdf":
            raw = extractPDFText(from: url)
        case "txt", "md", "csv", "json", "rtf":
            raw = try String(contentsOf: url, encoding: .utf8)
        default:
            throw AgentError.invalidPrompt("I can summarize PDF, text, Markdown, CSV, JSON, and RTF files. \(url.lastPathComponent) is not supported yet.")
        }
        let cleaned = raw
            .replacingOccurrences(of: #"\s+\n"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw AgentError.executionFailed("I could not extract readable text from \(url.lastPathComponent).")
        }
        return cleaned
    }

    private func semanticInstruction(for prompt: String) -> String {
        let normalized = prompt.lowercased()
        if normalized.contains("one line") || normalized.contains("one-line") {
            return "Write exactly one concise sentence summarizing the document."
        }
        if normalized.contains("read") && normalized.contains("pdf") {
            return "Give a concise useful summary of the PDF in 1-3 sentences."
        }
        if normalized.contains("send") || normalized.contains("message") || normalized.contains("imessage") || normalized.contains("email") {
            return "Write a concise message-ready summary of the document."
        }
        return "Summarize the document concisely."
    }

    private func explicitPath(in prompt: String) -> String? {
        let pattern = #"(?:(?:~|/)[^\s"'`]+(?:\.(?:pdf|docx|doc|txt|csv|md|png|jpg|jpeg|zip)))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
        guard let match = regex.firstMatch(in: prompt, range: range),
              let swiftRange = Range(match.range, in: prompt) else {
            return nil
        }
        return String(prompt[swiftRange])
    }

    private func findFileMatching(prompt: String, in directories: [URL]) throws -> URL? {
        let tokens = searchTokens(from: prompt)
        let wantedExtension = wantedFileExtension(from: prompt)
        var best: (url: URL, score: Int, modified: Date)?
        for directory in directories where FileManager.default.fileExists(atPath: directory.path) {
            guard let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let file as URL in enumerator {
                let values = try file.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
                guard values.isRegularFile == true else { continue }
                if let wantedExtension, file.pathExtension.lowercased() != wantedExtension {
                    continue
                }
                let score = matchScore(for: file, tokens: tokens)
                guard score > 0 else { continue }
                let modified = values.contentModificationDate ?? .distantPast
                if best == nil || score > best!.score || (score == best!.score && modified > best!.modified) {
                    best = (file, score, modified)
                }
            }
        }
        return best?.url
    }

    private func candidateSearchDirectories() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appendingPathComponent("Downloads", isDirectory: true),
            home.appendingPathComponent("Desktop", isDirectory: true),
            home.appendingPathComponent("Documents", isDirectory: true)
        ]
    }

    private func fileURL(_ file: URL, matches prompt: String) -> Bool {
        let tokens = searchTokens(from: prompt)
        if let wantedExtension = wantedFileExtension(from: prompt),
           file.pathExtension.lowercased() != wantedExtension {
            return false
        }
        return tokens.isEmpty || matchScore(for: file, tokens: tokens) > 0
    }

    private func matchScore(for file: URL, tokens: [String]) -> Int {
        let haystack = file.lastPathComponent.lowercased()
        guard !tokens.isEmpty else { return 1 }
        return tokens.reduce(0) { score, token in
            haystack.contains(token) ? score + 1 : score
        }
    }

    private func wantedFileExtension(from prompt: String) -> String? {
        for ext in ["pdf", "docx", "doc", "csv", "txt", "md", "png", "jpg", "jpeg", "zip"] where prompt.contains(ext) {
            return ext
        }
        return nil
    }

    private func folderURL(from value: String) -> URL? {
        let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let home = FileManager.default.homeDirectoryForCurrentUser
        if cleaned == "~" {
            return home
        }
        if cleaned.hasPrefix("~/") {
            return URL(fileURLWithPath: cleaned.replacingOccurrences(of: "~", with: home.path, options: [.anchored]), isDirectory: true)
        }
        switch cleaned.lowercased() {
        case "downloads", "download":
            return home.appendingPathComponent("Downloads", isDirectory: true)
        case "desktop":
            return home.appendingPathComponent("Desktop", isDirectory: true)
        case "documents", "docs":
            return home.appendingPathComponent("Documents", isDirectory: true)
        default:
            return cleaned.hasPrefix("/") ? URL(fileURLWithPath: cleaned, isDirectory: true) : nil
        }
    }

    private func latestMatchingFile(
        in directory: URL,
        query: String?,
        fileType: String?,
        ordering: String
    ) throws -> URL? {
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
        let queryTokens = searchTokens(from: query ?? "")
        let cleanedType = fileType?
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        let contents = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        var candidates: [(url: URL, score: Int, modified: Date)] = []
        for file in contents {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
            guard values.isRegularFile == true else { continue }
            if let cleanedType, !cleanedType.isEmpty, file.pathExtension.lowercased() != cleanedType {
                continue
            }
            let score = matchScore(for: file, tokens: queryTokens)
            guard queryTokens.isEmpty || score == queryTokens.count else { continue }
            candidates.append((file, max(score, 1), values.contentModificationDate ?? .distantPast))
        }
        guard !candidates.isEmpty else { return nil }
        if ordering.lowercased().contains("latest") || ordering.lowercased().contains("recent") {
            return candidates.max { $0.modified < $1.modified }?.url
        }
        return candidates.max {
            $0.score == $1.score ? $0.modified < $1.modified : $0.score < $1.score
        }?.url
    }

    private func hasFileExtensionMention(in prompt: String) -> Bool {
        wantedFileExtension(from: prompt) != nil
    }

    private func hasContextReference(in prompt: String) -> Bool {
        prompt.range(of: #"\b(this|it|that|current|active|selected|opened)\b"#, options: .regularExpression) != nil
    }

    private func hasUsableFileContext(_ contextItems: [RecentContextItem]) -> Bool {
        contextItems.contains { item in
            item.kind.canBecomeActiveContext && item.path != nil && (item.kind == .file || item.kind == .artifact)
        }
    }

    private func searchTokens(from prompt: String) -> [String] {
        let stopwords: Set<String> = [
            "a", "an", "and", "as", "can", "check", "content", "contents", "could", "do", "download",
            "downloads", "file", "find", "folder", "for", "from", "in", "inspect", "it", "local",
            "me", "my", "of", "on", "open", "pdf", "please", "preview", "read", "show", "the",
            "this", "to", "up", "view", "with", "you"
        ]
        let raw = prompt
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9._-]+"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .map(String.init)
        return raw.filter { token in
            token.count > 2 && !stopwords.contains(token) && !["docx", "doc", "csv", "txt", "md"].contains(token)
        }
    }

    private func containsAnyWord(_ words: [String], in prompt: String) -> Bool {
        words.contains { word in
            prompt.range(of: "\\b\(NSRegularExpression.escapedPattern(for: word))\\b", options: .regularExpression) != nil
        }
    }

    private func explicitURL(in prompt: String) -> URL? {
        guard let range = prompt.range(of: #"https?://[^\s<>"']+"#, options: .regularExpression) else {
            return nil
        }
        return URL(string: cleanTrailingPunctuation(String(prompt[range])))
    }

    private func domainURL(in prompt: String) -> URL? {
        let patterns = [
            #"(?i)\b(?:open|show|visit|go\s+to)\s+([a-z0-9][a-z0-9.-]+\.[a-z]{2,}(?:/[^\s<>"']*)?)"#,
            #"(?i)\b(?:website|url)\s+([a-z0-9][a-z0-9.-]+\.[a-z]{2,}(?:/[^\s<>"']*)?)"#
        ]
        for pattern in patterns {
            guard let match = firstCapture(in: prompt, pattern: pattern) else { continue }
            return URL(string: "https://\(cleanTrailingPunctuation(match))")
        }
        return nil
    }

    private func searchQuery(in prompt: String) -> String {
        let patterns = [
            #"(?i)\bsearch\s+(?:the\s+)?(?:web|internet|google)\s+for\s+(.+)$"#,
            #"(?i)\bsearch\s+for\s+(.+)$"#,
            #"(?i)\bgoogle\s+(.+)$"#,
            #"(?i)\blook\s+up\s+(.+)$"#
        ]
        for pattern in patterns {
            guard let match = firstCapture(in: prompt, pattern: pattern) else { continue }
            let cleaned = cleanTrailingPunctuation(match)
            if !cleaned.isEmpty {
                return cleaned
            }
        }
        return ""
    }

    private func searchURL(for query: String) -> URL? {
        var components = URLComponents(string: "https://www.google.com/search")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        return components?.url
    }

    private func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let captureRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[captureRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cleanTrailingPunctuation(_ value: String) -> String {
        value.trimmingCharacters(in: CharacterSet(charactersIn: " \n\t.,;:!?)]}>'\""))
    }

    private func knownAppName(in prompt: String) -> String? {
        let knownApps: [(String, String)] = [
            ("google chrome", "Google Chrome"),
            ("system settings", "System Settings"),
            ("text edit", "TextEdit"),
            ("calculator", "Calculator"),
            ("calendar", "Calendar"),
            ("chrome", "Google Chrome"),
            ("finder", "Finder"),
            ("mail", "Mail"),
            ("messages", "Messages"),
            ("imessage", "Messages"),
            ("notes", "Notes"),
            ("preview", "Preview"),
            ("safari", "Safari"),
            ("settings", "System Settings"),
            ("terminal", "Terminal"),
            ("textedit", "TextEdit"),
            ("xcode", "Xcode")
        ]
        return knownApps.first { prompt.contains($0.0) }?.1
    }

    private func commonFolderURL(for prompt: String, context: AgentContext?) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        if prompt.contains("download") {
            return home.appendingPathComponent("Downloads", isDirectory: true)
        }
        if prompt.contains("desktop") {
            return home.appendingPathComponent("Desktop", isDirectory: true)
        }
        if prompt.contains("document") || prompt.contains("docs") {
            return home.appendingPathComponent("Documents", isDirectory: true)
        }
        if prompt.contains("output") || prompt.contains("result") {
            return context?.outputRoot
        }
        return nil
    }

    private func openURLWithMacOS(_ url: URL) throws {
        let result = try ProcessRunner.run("/usr/bin/open", arguments: [url.absoluteString])
        guard result.terminationStatus == 0 else {
            let detail = result.standardError.isEmpty ? result.standardOutput : result.standardError
            throw AgentError.executionFailed("macOS could not open \(url.absoluteString). \(detail)")
        }
    }

    private func shareAttachments(request: OpenCodeExecutionRequest, store: TaskRecordStore) async throws -> [URL] {
        var attachments: [URL] = []
        if let explicit = explicitPath(in: request.prompt) {
            attachments.append(URL(fileURLWithPath: explicit.replacingOccurrences(
                of: "~",
                with: FileManager.default.homeDirectoryForCurrentUser.path,
                options: [.anchored]
            )))
        }
        let contextItems = request.contextItems.filter { item in
            guard let path = item.path else { return false }
            return item.supportedActions.contains("send")
                || item.kind == .artifact
                || item.kind == .file
                || path.lowercased().hasSuffix(".pdf")
                || path.lowercased().hasSuffix(".docx")
                || path.lowercased().hasSuffix(".csv")
        }
        attachments.append(contentsOf: contextItems.compactMap { $0.path }.map(URL.init(fileURLWithPath:)))
        if attachments.isEmpty,
           let item = try await store.mostRecentContextItem(where: { item in
               guard let path = item.path else { return false }
               return item.supportedActions.contains("send")
                   || item.kind == .artifact
                   || item.kind == .file
                   || path.lowercased().hasSuffix(".pdf")
                   || path.lowercased().hasSuffix(".docx")
                   || path.lowercased().hasSuffix(".csv")
           }),
           let path = item.path {
            attachments.append(URL(fileURLWithPath: path))
        }
        var seen = Set<String>()
        return attachments
            .map(\.standardizedFileURL)
            .filter { url in
                guard FileManager.default.fileExists(atPath: url.path),
                      isAllowedOutgoingAttachment(url, allowSourceFiles: true),
                      !seen.contains(url.path) else {
                    return false
                }
                seen.insert(url.path)
                return true
            }
    }

    private func sendAttachments(request: OpenCodeExecutionRequest) -> [URL] {
        var attachments: [URL] = []
        let includeImplicitAttachments = shouldIncludeImplicitAttachments(for: request.prompt)
        if let explicit = explicitPath(in: request.prompt) {
            attachments.append(URL(fileURLWithPath: explicit.replacingOccurrences(
                of: "~",
                with: FileManager.default.homeDirectoryForCurrentUser.path,
                options: [.anchored]
            )))
        }
        if includeImplicitAttachments {
            attachments.append(contentsOf: request.contextItems.compactMap { item in
                guard let path = item.path else { return nil }
                guard item.supportedActions.contains("send")
                    || item.kind == .artifact
                    || item.kind == .file
                    || path.lowercased().hasSuffix(".pdf")
                    || path.lowercased().hasSuffix(".docx")
                    || path.lowercased().hasSuffix(".csv") else {
                    return nil
                }
                return URL(fileURLWithPath: path)
            })
            if let encoded = request.metadata["local.attachments"], !encoded.isEmpty {
                attachments.append(contentsOf: encoded
                    .split(separator: "\n")
                    .map(String.init)
                    .filter { !$0.isEmpty }
                    .map(URL.init(fileURLWithPath:)))
            }
        }
        var seen = Set<String>()
        return attachments
            .map(\.standardizedFileURL)
            .filter { url in
                guard FileManager.default.fileExists(atPath: url.path),
                      isAllowedOutgoingAttachment(url, allowSourceFiles: includeImplicitAttachments),
                      !seen.contains(url.path) else {
                    return false
                }
                seen.insert(url.path)
                return true
            }
    }

    private func shouldIncludeImplicitAttachments(for prompt: String) -> Bool {
        let normalized = prompt.lowercased()
        return normalized.contains("attach")
            || normalized.contains("attachment")
            || normalized.contains("send the file")
            || normalized.contains("send this file")
            || normalized.contains("send the pdf")
            || normalized.contains("send this pdf")
            || normalized.contains("send the document")
            || normalized.contains("send this document")
            || normalized.contains("email the file")
            || normalized.contains("share the file")
            || normalized.contains("with the file")
            || normalized.contains("with file")
    }

    private func isAllowedOutgoingAttachment(_ url: URL, allowSourceFiles: Bool) -> Bool {
        guard DisplayArtifactResolver.isUserVisibleArtifact(url) else { return false }
        let ext = url.pathExtension.lowercased()
        let allowedExtensions = ["pdf", "csv", "docx", "xlsx", "zip", "md", "json", "txt", "png", "jpg", "jpeg"]
        guard allowedExtensions.contains(ext) else { return false }
        if allowSourceFiles {
            return true
        }
        let components = url.standardizedFileURL.pathComponents.map { $0.lowercased() }
        return components.contains("outputs") || components.contains("dist")
    }

    private func recipientAddress(in prompt: String) throws -> String {
        if let email = firstCapture(
            in: prompt,
            pattern: #"(?i)\b([A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,})\b"#
        ) {
            return email
        }
        if let phone = firstCapture(
            in: prompt,
            pattern: #"(?i)\b(\+?\d[\d\s().-]{6,}\d)\b"#
        ) {
            return phone.replacingOccurrences(of: #"[\s().-]+"#, with: "", options: .regularExpression)
        }
        throw AgentError.invalidPrompt("I need a recipient email or phone number before I can prepare a share draft.")
    }

    private func messageBody(in prompt: String, recipient: String?) -> String? {
        let patterns = [
            #"(?i)\bsend\s+(.+?)\s+(?:to|tio|too)\s+\+?\d[\d\s().-]{6,}\d"#,
            #"(?i)\b(?:text|message|imessage)\s+(.+?)\s+(?:to|tio|too)\s+\+?\d[\d\s().-]{6,}\d"#,
            #"(?i)\bsend\s+(.+?)\s+(?:to|tio|too)\s+[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#
        ]
        for pattern in patterns {
            if let body = firstCapture(in: prompt, pattern: pattern) {
                let cleaned = cleanTrailingPunctuation(body)
                if !cleaned.isEmpty {
                    return cleaned
                }
            }
        }
        if let recipient {
            let cleaned = prompt
                .replacingOccurrences(of: recipient, with: "")
                .replacingOccurrences(of: #"(?i)\b(send|text|message|imessage|via|to|tio|too|mail|email|messages)\b"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"\+?\d[\d\s().-]{6,}\d"#, with: " ", options: .regularExpression)
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? nil : cleanTrailingPunctuation(cleaned)
        }
        return nil
    }

    private func targetSendApp(request: OpenCodeExecutionRequest, recipient: String) -> String {
        if let target = request.metadata["local.targetApp"]?.lowercased() {
            if target.contains("mail") || target.contains("email") {
                return "Mail"
            }
            if target.contains("message") || target.contains("imessage") || target.contains("sms") {
                return "Messages"
            }
        }
        let prompt = request.prompt.lowercased()
        if prompt.contains("mail") || prompt.contains("email") || recipient.contains("@") {
            return "Mail"
        }
        return "Messages"
    }

    private func composeMailDraft(
        recipient: String,
        attachments: [URL],
        request: OpenCodeExecutionRequest,
        emit: @escaping (TaskEvent) -> Void
    ) throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "mail.composeDraft", message: "Preparing Mail draft to \(recipient)", progress: 0.62, artifactPaths: attachments))
        var script = [
            #"tell application "Mail""#,
            #"set newMessage to make new outgoing message with properties {subject:"AUC task result", content:"Prepared by auc for task: \#(appleScriptString(request.prompt))\n\nPlease review before sending.", visible:true}"#,
            #"tell newMessage"#,
            #"make new to recipient at end of to recipients with properties {address:"\#(appleScriptString(recipient))"}"#
        ]
        for attachment in attachments {
            script.append(#"make new attachment with properties {file name:POSIX file "\#(appleScriptString(attachment.path))"} at after the last paragraph"#)
        }
        script.append("end tell")
        script.append("activate")
        script.append("end tell")
        let result = try runAppleScript(script)
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("Could not prepare Mail draft: \(result.standardError)")
        }
        let item = RecentContextItem(
            id: "recipient:\(recipient)",
            kind: .recipient,
            label: recipient,
            value: recipient,
            source: "mail draft by auc Swift runtime",
            confidence: 0.90,
            supportedActions: ["send"]
        )
        return RuntimeExecutionResult(
            answer: "Prepared Mail draft to \(recipient)\(attachments.isEmpty ? "" : " with \(attachments.count) attachment\(attachments.count == 1 ? "" : "s")"). Review it in Mail before sending.",
            artifacts: attachments,
            contextItems: [item],
            verifierMessage: "Mail accepted the draft creation request. No message was sent automatically."
        )
    }

    private func composeMessageDraft(
        recipient: String,
        attachments: [URL],
        request: OpenCodeExecutionRequest,
        emit: @escaping (TaskEvent) -> Void
    ) throws -> RuntimeExecutionResult {
        emit(TaskEvent(kind: .stageChanged, stage: "message.composeDraft", message: "Preparing Messages draft to \(recipient)", progress: 0.62, artifactPaths: attachments))
        try openMessagesDraftURL(recipient: recipient, body: "AUC task result for: \(request.prompt)", attachments: attachments)
        let item = RecentContextItem(
            id: "recipient:\(recipient)",
            kind: .recipient,
            label: recipient,
            value: recipient,
            source: "message draft by auc Swift runtime",
            confidence: 0.80,
            supportedActions: ["send"]
        )
        return RuntimeExecutionResult(
            answer: "Prepared Messages draft to \(recipient). Review it in Messages before sending.",
            artifacts: attachments,
            contextItems: [item],
            verifierMessage: "macOS accepted the Messages draft open request. No message was sent automatically."
        )
    }

    private func openMessagesDraftURL(recipient: String, body: String, attachments: [URL]) throws {
        let attachmentText = attachments.isEmpty
            ? ""
            : "\n\nAttachments to add manually if Messages does not attach them automatically:\n" + attachments.map(\.path).joined(separator: "\n")
        var components = URLComponents()
        components.scheme = "imessage"
        components.host = ""
        components.path = recipient
        components.queryItems = [URLQueryItem(name: "body", value: body + attachmentText)]
        guard let url = components.url else {
            throw AgentError.invalidPrompt("Could not create a Messages draft URL.")
        }
        try openURLWithMacOS(url)
    }

    private func runAppleScript(_ lines: [String]) throws -> ProcessResult {
        let arguments = lines.flatMap { ["-e", $0] }
        return try ProcessRunner.run("/usr/bin/osascript", arguments: arguments)
    }

    private func sendIMessage(recipient: String, body: String, attachments: [URL]) throws -> ProcessResult {
        return try runAppleScript([
            #"tell application "Messages""#,
            #"activate"#,
            #"set targetService to 1st service whose service type = iMessage"#,
            #"set targetBuddy to buddy "\#(appleScriptString(recipient))" of targetService"#,
            #"send "\#(appleScriptString(body))" to targetBuddy"#,
            #"end tell"#
        ])
    }

    private func sendMail(recipient: String, body: String, attachments: [URL]) throws -> ProcessResult {
        var script = [
            #"tell application "Mail""#,
            #"set newMessage to make new outgoing message with properties {subject:"AUC task", content:"\#(appleScriptString(body))", visible:false}"#,
            #"tell newMessage"#,
            #"make new to recipient at end of to recipients with properties {address:"\#(appleScriptString(recipient))"}"#
        ]
        for attachment in attachments {
            script.append(#"make new attachment with properties {file name:POSIX file "\#(appleScriptString(attachment.path))"} at after the last paragraph"#)
        }
        script.append("end tell")
        script.append("send newMessage")
        script.append("end tell")
        return try runAppleScript(script)
    }

    private func appleScriptString(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    private func extractPDFText(from source: URL) -> String {
        guard let document = PDFDocument(url: source) else {
            return ""
        }
        return document.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private func writeRTFDocument(source: URL, text: String, outputRoot: URL, taskID: UUID) throws -> URL {
        let scratch = outputRoot.appendingPathComponent("scratch", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let rtf = scratch.appendingPathComponent("\(taskID.uuidString).rtf")
        let body = text.isEmpty
            ? "No selectable text was found in \(source.lastPathComponent). The original PDF path was \(source.path)."
            : text
        let escaped = body
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "{", with: "\\{")
            .replacingOccurrences(of: "}", with: "\\}")
            .replacingOccurrences(of: "\n", with: "\\par\n")
        let title = source.lastPathComponent
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "{", with: "\\{")
            .replacingOccurrences(of: "}", with: "\\}")
        let document = """
        {\\rtf1\\ansi\\deff0
        {\\fonttbl{\\f0 Helvetica;}}
        \\fs28\\b \(title)\\b0\\par
        \\fs20 Converted from PDF by auc.\\par\\par
        \(escaped)
        }
        """
        try document.write(to: rtf, atomically: true, encoding: .utf8)
        return rtf
    }

    private func latestRegularFile(in directory: URL) throws -> URL {
        let contents = try FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )
        let candidates = try contents.compactMap { url -> (URL, Date)? in
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
            guard values.isRegularFile == true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast)
        }
        guard let latest = candidates.max(by: { $0.1 < $1.1 })?.0 else {
            throw AgentError.executionFailed("No readable files were found in \(directory.path).")
        }
        return latest
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    private static let slugFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}

enum AppleEventsPermissionFailure {
    static func isDenied(_ detail: String) -> Bool {
        let normalized = detail.lowercased()
        return normalized.contains("-1743")
            || normalized.contains("not authorized to send apple events")
            || normalized.contains("not permitted to send apple events")
            || normalized.contains("not allowed to send apple events")
    }

    static func userMessage(targetApp: String, fallbackDraftOpened: Bool) -> String {
        let fallback = fallbackDraftOpened
            ? " I opened a Messages draft with the exact text, but I did not send it."
            : ""
        return """
        macOS blocked AUC from sending through \(targetApp).\(fallback)

        Open System Settings > Privacy & Security > Automation, then allow auc to control \(targetApp). If you are running from Xcode, allow Xcode too. After that, try the confirmed send again.
        """
    }
}

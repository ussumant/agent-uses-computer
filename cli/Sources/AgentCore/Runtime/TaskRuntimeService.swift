import Foundation

public struct TaskRuntimeRun {
    public let task: PreparedTask
    public let events: AsyncStream<TaskEvent>
}

public final class TaskRuntimeService {
    private let context: AgentContext
    private let store: TaskRecordStore
    private let localExecutor: SwiftLocalActionExecutor
    private let agentExecutor: RuntimeTaskExecutor
    private let localActionInterpreter: OpenAILocalActionInterpreter
    private var activeWorkers: [UUID: Task<Void, Never>] = [:]

    public init(
        context: AgentContext,
        store: TaskRecordStore? = nil,
        localExecutor: SwiftLocalActionExecutor = SwiftLocalActionExecutor(),
        agentExecutor: RuntimeTaskExecutor = OpenAIAgentOrchestrator(),
        localActionInterpreter: OpenAILocalActionInterpreter = OpenAILocalActionInterpreter()
    ) {
        self.context = context
        self.store = store ?? TaskRecordStore.live(context: context)
        self.localExecutor = localExecutor
        self.agentExecutor = agentExecutor
        self.localActionInterpreter = localActionInterpreter
    }

    public func loadTasks() async -> [TaskRecord] {
        (try? await store.load()) ?? []
    }

    public func prepare(
        prompt: String,
        createdAt: Date = Date(),
        contextItems: [RecentContextItem] = []
    ) -> PreparedTask {
        let hasOpenAIKey = PlannerCredentialStore.configuredOpenAIAPIKey()?.isEmpty == false
        let canRunNative = !hasOpenAIKey && localExecutor.canHandle(prompt, contextItems: contextItems)
        let labels = hasOpenAIKey
            ? openAIAgentStageLabels(for: prompt, contextItems: contextItems)
            : (canRunNative ? nativeStageLabels(for: prompt) : ["Ask OpenAI", "Verify result"])
        let planSteps = labels.enumerated().map { index, label in
            PlanStep(
                id: "swift.step.\(index + 1)",
                title: label,
                    actionID: hasOpenAIKey ? "openai.agent" : (canRunNative ? "swift.local" : "openai.responses"),
                arguments: [:],
                expectedResult: "\(label) completes."
            )
        }
        let intent = IntentAnalysis(
            originalPrompt: prompt,
            normalizedIntent: prompt,
            category: .toolPlanner,
            confidence: hasOpenAIKey ? 0.86 : (canRunNative ? 0.92 : 0.72),
            confidenceBand: (hasOpenAIKey || canRunNative) ? .high : .medium,
            missingSlots: [],
            riskLevel: .medium,
            reasons: hasOpenAIKey
                ? ["OpenAI will orchestrate registered AUC tools."]
                : (canRunNative ? ["Matched a native Swift local capability."] : ["Will delegate to the OpenAI Responses API."]),
            recommendedAction: .run
        )
        let plan = ExecutionPlan(
            title: hasOpenAIKey ? "OpenAI AUC agent task" : (canRunNative ? "Swift local task" : "OpenAI task"),
            summary: hasOpenAIKey
                ? "OpenAI chooses registered AUC tools; Swift executes and verifies."
                : (canRunNative ? "Run a native Swift capability with proof." : "Run through the Swift OpenAI runtime executor."),
            steps: planSteps,
            expectedOutputs: [],
            verifierExpectations: ["A terminal event must verify the result before completion."],
            riskNotes: canRunNative ? [] : ["External runtime must be installed and available."]
        )
        return PreparedTask(
            recipeName: "SwiftTaskRuntime",
            prompt: prompt,
            inputSummary: ["Task: \(prompt)"],
            outputPaths: [],
            dryRunSummary: labels,
            safetyWarnings: canRunNative
                ? ["OpenAI uses registered AUC tools only.", "Sends require explicit confirmation."]
                : (canRunNative ? ["Writes stay under managed outputs."] : ["OpenAI API calls use the saved API key from Settings."]),
            stageLabels: labels,
            metadata: ["runtime": hasOpenAIKey ? "openai.agent" : (canRunNative ? "swift.local" : "openai.responses")],
            createdAt: createdAt,
            intentAnalysis: intent,
            executionPlan: plan
        )
    }

    public func start(
        prompt: String,
        contextItems: [RecentContextItem] = [],
        taskThreadID: UUID? = nil,
        parentTaskID: UUID? = nil,
        taskTitle: String? = nil,
        isFollowUp: Bool = false,
        forcedMetadata: [String: String] = [:]
    ) -> TaskRuntimeRun {
        let task = forcedMetadata.isEmpty
            ? prepare(prompt: prompt, contextItems: contextItems)
            : prepare(prompt: prompt, contextItems: contextItems).withMetadata(forcedMetadata)
        let stream = AsyncStream<TaskEvent> { continuation in
            let worker = Task { [context, store, localExecutor, agentExecutor] in
                func emit(_ event: TaskEvent) {
                    continuation.yield(event)
                }

                var record = TaskRecord(
                    id: task.id,
                    prompt: prompt,
                    status: .running,
                    messages: [TaskMessage(kind: .user, content: prompt)],
                    taskThreadID: taskThreadID,
                    parentTaskID: parentTaskID,
                    taskTitle: taskTitle,
                    isFollowUp: isFollowUp,
                    createdAt: task.createdAt,
                    startedAt: Date()
                )

                do {
                    try context.ensureManagedDirectories()
                    try await store.upsert(record)
                    emit(TaskEvent(kind: .started, stage: "start", message: "Starting Swift task runtime", progress: 0.05))

                    let executionPrompt = forcedMetadata["local.normalizedPrompt"] ?? prompt
                    let localMetadata = forcedMetadata
                    let isConfirmationRun = forcedMetadata["allowSend"] == "true" || forcedMetadata["local.route"] == "send_message"
                    if !isConfirmationRun, localMetadata.isEmpty, PlannerCredentialStore.configuredOpenAIAPIKey()?.isEmpty == false {
                        emit(TaskEvent(
                            kind: .stageChanged,
                            stage: "intent.parse",
                            message: "Starting OpenAI agent loop",
                            progress: 0.18,
                            contextItems: contextItems
                        ))
                    }

                    let request = OpenCodeExecutionRequest(
                        taskID: task.id,
                        prompt: executionPrompt,
                        workingDirectory: context.workspaceRoot,
                        outputRoot: context.outputRoot,
                        contextItems: contextItems,
                        metadata: localMetadata
                    )
                    let hasOpenAIKey = PlannerCredentialStore.configuredOpenAIAPIKey()?.isEmpty == false
                    let shouldRunLocal = isConfirmationRun
                        || localMetadata["local.route"].map { $0 != "none" } == true
                        || (!hasOpenAIKey && localExecutor.canHandle(executionPrompt, contextItems: contextItems))
                    let executor: RuntimeTaskExecutor = shouldRunLocal
                        ? localExecutor
                        : agentExecutor
                    let result = try await executor.execute(
                        request: request,
                        context: context,
                        store: store,
                        emit: emit
                    )
                    let visibleArtifacts = result.artifacts.filter(DisplayArtifactResolver.isUserVisibleArtifact)

                    if result.awaitingConfirmation {
                        emit(TaskEvent(
                            kind: .answer,
                            stage: "confirmation",
                            message: result.answer,
                            progress: 0.80,
                            artifactPaths: visibleArtifacts,
                            contextItems: result.contextItems
                        ))
                        record.status = .waitingPermission
                        record.summary = result.answer.components(separatedBy: .newlines).first
                        record.messages.append(TaskMessage(kind: .assistant, content: result.answer))
                        record.artifacts = visibleArtifacts.map {
                            ArtifactRecord(path: $0, kind: $0.pathExtension.isEmpty ? "file" : $0.pathExtension, label: $0.lastPathComponent)
                        }
                        record.contextItems = result.contextItems
                        record.verifierMessage = result.verifierMessage
                        try await store.upsert(record)
                        continuation.finish()
                        return
                    }

                    emit(TaskEvent(
                        kind: .answer,
                        stage: "answer",
                        message: result.answer,
                        progress: 0.86,
                        artifactPaths: visibleArtifacts,
                        contextItems: result.contextItems
                    ))
                    let verified = result.finalStatus == .completedVerified
                    emit(TaskEvent(
                        kind: verified ? .verificationPassed : .verificationFailed,
                        stage: verified ? "verify" : "needs_attention",
                        message: result.verifierMessage,
                        progress: 0.95,
                        artifactPaths: visibleArtifacts,
                        contextItems: result.contextItems
                    ))
                    if verified {
                        emit(TaskEvent(
                            kind: .completed,
                            stage: "complete",
                            message: "Completed Swift task runtime",
                            progress: 1.0,
                            artifactPaths: visibleArtifacts,
                            contextItems: result.contextItems
                        ))
                    }

                    record.status = verified ? .completed : .failed
                    record.summary = result.answer.components(separatedBy: .newlines).first
                    record.messages.append(TaskMessage(kind: .assistant, content: result.answer))
                    record.artifacts = visibleArtifacts.map {
                        ArtifactRecord(path: $0, kind: $0.pathExtension.isEmpty ? "file" : $0.pathExtension, label: $0.lastPathComponent)
                    }
                    record.contextItems = result.contextItems
                    record.verifierMessage = result.verifierMessage
                    if !verified {
                        record.errorMessage = result.verifierMessage
                    }
                    record.completedAt = Date()
                    try await store.upsert(record)
                } catch is CancellationError {
                    emit(TaskEvent(kind: .cancelled, stage: "cancelled", message: "Cancelled by user.", progress: 1.0))
                    record.status = .cancelled
                    record.completedAt = Date()
                    try? await store.upsert(record)
                } catch {
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    emit(TaskEvent(kind: .verificationFailed, stage: "failed", message: message, progress: 1.0))
                    emit(TaskEvent(kind: .completed, stage: "failed", message: "Run failed", progress: 1.0))
                    record.status = .failed
                    record.errorMessage = message
                    record.messages.append(TaskMessage(kind: .assistant, content: message))
                    record.completedAt = Date()
                    try? await store.upsert(record)
                }

                continuation.finish()
            }
            activeWorkers[task.id] = worker
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in
                    self?.activeWorkers[task.id] = nil
                }
            }
        }
        return TaskRuntimeRun(task: task, events: stream)
    }

    public func cancel(taskID: UUID) {
        activeWorkers[taskID]?.cancel()
        activeWorkers[taskID] = nil
    }

    private func nativeStageLabels(for prompt: String) -> [String] {
        let normalized = prompt.lowercased()
        if normalized.contains("content") || normalized.contains("contents") || normalized.contains("check") || normalized.contains("read") || normalized.contains("inspect") || normalized.contains("summarize") {
            return ["Use current context", "Inspect file", "Answer"]
        }
        if normalized.contains("tool") || normalized.contains("mac app") || normalized.contains("run this") || normalized.contains("can't") || normalized.contains("cannot") {
            return ["Check native tools", "Explain available actions", "Keep context"]
        }
        if normalized.contains("latest") && normalized.contains("download") {
            return ["Find latest file", "Open file", "Remember context", "Verify"]
        }
        if normalized.contains("search") || normalized.contains("google") || normalized.contains("look up") {
            return ["Build search URL", "Open browser", "Remember context", "Verify"]
        }
        if (normalized.contains("open") || normalized.contains("launch") || normalized.contains("visit") || normalized.contains("go to"))
            && ["mail", "messages", "notes", "preview", "safari", "chrome", "terminal", "xcode", "calendar", "finder", "settings", "http", ".com", ".org", ".net", "downloads", "desktop", "documents", "folder"].contains(where: { normalized.contains($0) }) {
            return ["Resolve target", "Open target", "Remember context", "Verify"]
        }
        if normalized.contains("send") || normalized.contains("email") || normalized.contains("mail") || normalized.contains("message") || normalized.contains("share") {
            return ["Use current context", "Resolve recipient", "Prepare draft", "Verify no auto-send"]
        }
        if (normalized.contains("open") || normalized.contains("show") || normalized.contains("view"))
            && (normalized.contains("file") || normalized.contains("pdf") || normalized.contains("docx") || normalized.contains("northstar")) {
            return ["Resolve file", "Open file", "Remember context", "Verify"]
        }
        if normalized.contains("csv") {
            return ["Use current context", "Write CSV", "Verify artifact"]
        }
        if normalized.contains("docx") || normalized.contains("word") {
            return ["Use current PDF", "Extract text", "Write DOCX", "Verify artifact"]
        }
        if normalized.contains("show") || normalized.contains("reveal") {
            return ["Find saved artifact", "Reveal in Finder", "Verify"]
        }
        return ["Use current context", "Inspect file", "Answer"]
    }

    private func openAIAgentStageLabels(for prompt: String, contextItems: [RecentContextItem]) -> [String] {
        let normalized = prompt.lowercased()
        let referencesContext = promptContainsAny(normalized, words: ["this", "it", "current", "previous", "that"])
        let openIntent = promptContainsAny(normalized, words: ["open", "show", "launch", "preview"])
            || normalized.contains("go to")
        var labels: [String] = []

        if referencesContext || !contextItems.isEmpty {
            labels.append("context_resolveReference")
        }

        if normalized.contains("how many")
            || normalized.contains("number of files")
            || normalized.contains("count files")
            || normalized.contains("file count") {
            labels.append("file_count")
            labels.append("verify_count")
            return uniqueStageLabels(labels)
        }

        if promptContainsAny(normalized, words: ["download"])
            || normalized.contains("save the pdf")
            || normalized.contains("save pdf") {
            if normalized.contains("search") || normalized.contains("find") || normalized.contains("paper") || normalized.contains("pdf") {
                labels.append("browser_search")
                labels.append("browser_extractLinks")
            }
            labels.append("web_download")
            labels.append("file_stat")
            return uniqueStageLabels(labels)
        }

        if normalized.contains("summarize")
            || normalized.contains("summary")
            || normalized.contains("read")
            || normalized.contains("query")
            || normalized.contains("extract")
            || normalized.contains("inspect")
            || normalized.contains("contents")
            || normalized.contains("content")
            || normalized.contains("check") {
            labels.append("document_extractText")
            labels.append(normalized.contains("query") || normalized.contains("question") ? "document_queryText" : "document_summarize")
        }

        if !openIntent,
           (normalized.contains("send")
            || normalized.contains("imessage")
            || normalized.contains("message")
            || normalized.contains("email")
            || normalized.contains("mail")) {
            if labels.isEmpty {
                labels.append("context_resolveReference")
            }
            labels.append(normalized.contains("email") || normalized.contains("mail") ? "mail_prepareSend" : "message_prepareSend")
            labels.append("confirm_send")
            return uniqueStageLabels(labels)
        }

        if openIntent {
            if normalized.contains("http") || normalized.contains(".com") || normalized.contains(".org") || normalized.contains(".net") {
                labels.append("browser_open")
            } else if normalized.contains("app") || normalized.contains("mail") || normalized.contains("messages") || normalized.contains("finder") || normalized.contains("calendar") || normalized.contains("preview") {
                labels.append("app_open")
            } else {
                labels.append("file_search")
                labels.append("file_open")
            }
            labels.append("verify_open")
            return uniqueStageLabels(labels)
        }

        if normalized.contains("search") || normalized.contains("find") || normalized.contains("look up") || normalized.contains("google") {
            labels.append("browser_search")
            labels.append("browser_extractLinks")
            labels.append("document_summarize")
            return uniqueStageLabels(labels)
        }

        if normalized.contains("list") || normalized.contains("folder") {
            labels.append("folder_list")
            labels.append("verify_result")
            return uniqueStageLabels(labels)
        }

        if normalized.contains("zip") || normalized.contains("archive") {
            labels.append("archive_zip")
            labels.append("file_stat")
            return uniqueStageLabels(labels)
        }

        if normalized.contains("csv") {
            labels.append("artifact_writeCsv")
            labels.append("file_stat")
            return uniqueStageLabels(labels)
        }

        if normalized.contains("convert") || normalized.contains("docx") || normalized.contains("word") {
            labels.append("document_extractText")
            labels.append("document_convert")
            labels.append("file_stat")
            return uniqueStageLabels(labels)
        }

        labels.append("agent_plan")
        labels.append("agent_execute")
        labels.append("agent_verify")
        return uniqueStageLabels(labels)
    }

    private func uniqueStageLabels(_ labels: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for label in labels where !seen.contains(label) {
            seen.insert(label)
            result.append(label)
        }
        return result
    }

    private func promptContainsAny(_ prompt: String, words: [String]) -> Bool {
        let tokens = prompt.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.contains { tokens.contains($0) }
    }
}

public struct OpenAILocalActionInterpretation: Equatable {
    public let route: String
    public let normalizedPrompt: String
    public let confidence: Double
    public let targetApp: String?
    public let query: String?
    public let folder: String?
    public let fileType: String?
    public let ordering: String?
    public let recipient: String?
    public let messageBody: String?
    public let requiresConfirmation: Bool

    public var shouldUseLocal: Bool {
        route != "none" && confidence >= 0.55
    }

    public var metadata: [String: String] {
        var values: [String: String] = [
            "local.route": route,
            "local.normalizedPrompt": normalizedPrompt,
            "local.confidence": String(confidence),
            "local.requiresConfirmation": requiresConfirmation ? "true" : "false"
        ]
        [
            "local.targetApp": targetApp,
            "local.query": query,
            "local.folder": folder,
            "local.fileType": fileType,
            "local.ordering": ordering,
            "local.recipient": recipient,
            "local.messageBody": messageBody
        ].forEach { key, value in
            if let cleaned = value?.trimmingCharacters(in: .whitespacesAndNewlines), !cleaned.isEmpty {
                values[key] = cleaned
            }
        }
        return values
    }
}

public final class OpenAILocalActionInterpreter {
    private let endpoint: URL
    private let session: URLSession

    public init(
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!,
        session: URLSession = .shared
    ) {
        self.endpoint = endpoint
        self.session = session
    }

    public func interpret(
        prompt: String,
        contextItems: [RecentContextItem],
        context: AgentContext
    ) async throws -> OpenAILocalActionInterpretation? {
        guard let apiKey = PlannerCredentialStore.configuredOpenAIAPIKey(), !apiKey.isEmpty else {
            return nil
        }

        let contextSummary = contextItems.prefix(8).map { item in
            [
                "id": item.id,
                "kind": item.kind.rawValue,
                "label": item.label,
                "path": item.path ?? "",
                "value": item.value,
                "isActive": item.isActive,
                "supportedActions": item.supportedActions.joined(separator: ",")
            ] as [String: Any]
        }

        let systemPrompt = """
        You map messy user text into a native AUC local Mac action.
        Return only compact JSON matching the schema. Do not answer the user.
        Valid routes: open_file, inspect_file, convert_pdf_to_docx, send_message, share_draft, save_csv, reveal_artifact, open_app, open_folder, open_url, web_search, none.
        Use route inspect_file when the user says check/read/inspect/summarize the contents of this/it/current file and context has a file path.
        Use route open_file when the user asks to open a named local file, even if they also name an app such as Preview.
        For local files, extract constraints. Example: "open latest Northstar PDF in Downloads" => route open_file, query northstar, folder ~/Downloads, file_type pdf, ordering latest.
        Use route send_message when the user asks to send via Messages, iMessage, SMS, text, or Mail. Extract recipient and message_body. Set requires_confirmation true.
        Use route share_draft only when the user explicitly says draft or compose draft. Drafts do not send.
        Preserve app hints in target_app and normalized_prompt, for example: open northstar file in Preview.
        Do not invent files. If context is needed, refer to this/current/active file in normalized_prompt.
        """

        var body: [String: Any] = [
            "model": PlannerCredentialStore.resolvedModel(),
            "input": [
                [
                    "role": "system",
                    "content": [
                        ["type": "input_text", "text": systemPrompt]
                    ]
                ],
                [
                    "role": "user",
                    "content": [
                        [
                            "type": "input_text",
                            "text": """
                            Prompt: \(prompt)
                            Managed output root: \(context.outputRoot.path)
                            Recent context JSON: \(jsonString(contextSummary))
                            """
                        ]
                    ]
                ]
            ],
            "text": [
                "format": [
                    "type": "json_schema",
                    "name": "auc_local_action",
                    "strict": true,
                    "schema": [
                        "type": "object",
                        "additionalProperties": false,
                        "properties": [
                            "route": [
                                "type": "string",
                                "enum": [
                                    "open_file",
                                    "inspect_file",
                                    "convert_pdf_to_docx",
                                    "send_message",
                                    "share_draft",
                                    "save_csv",
                                    "reveal_artifact",
                                    "open_app",
                                    "open_folder",
                                    "open_url",
                                    "web_search",
                                    "none"
                                ]
                            ],
                            "normalized_prompt": ["type": "string"],
                            "confidence": ["type": "number"],
                            "target_app": ["type": "string"],
                            "query": ["type": "string"],
                            "folder": ["type": "string"],
                            "file_type": ["type": "string"],
                            "ordering": ["type": "string"],
                            "recipient": ["type": "string"],
                            "message_body": ["type": "string"],
                            "requires_confirmation": ["type": "boolean"]
                        ],
                        "required": [
                            "route",
                            "normalized_prompt",
                            "confidence",
                            "target_app",
                            "query",
                            "folder",
                            "file_type",
                            "ordering",
                            "recipient",
                            "message_body",
                            "requires_confirmation"
                        ]
                    ]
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
            return nil
        }
        guard let outputText = Self.outputText(from: data),
              let payload = outputText.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: payload) as? [String: Any],
              let route = object["route"] as? String,
              let normalized = object["normalized_prompt"] as? String else {
            return nil
        }
        let confidence = object["confidence"] as? Double ?? 0
        let cleaned = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        func optionalString(_ key: String) -> String? {
            guard let value = object[key] as? String else { return nil }
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? nil : cleaned
        }
        return OpenAILocalActionInterpretation(
            route: route,
            normalizedPrompt: cleaned.isEmpty ? prompt : cleaned,
            confidence: confidence,
            targetApp: optionalString("target_app"),
            query: optionalString("query"),
            folder: optionalString("folder"),
            fileType: optionalString("file_type"),
            ordering: optionalString("ordering"),
            recipient: optionalString("recipient"),
            messageBody: optionalString("message_body"),
            requiresConfirmation: object["requires_confirmation"] as? Bool ?? false
        )
    }

    private func jsonString(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              let string = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return string
    }

    private static func outputText(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else {
            return nil
        }
        var matches: [String] = []
        collectOutputText(root, into: &matches)
        return matches.first?.trimmingCharacters(in: .whitespacesAndNewlines)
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

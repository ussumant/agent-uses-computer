import Foundation

public final class OpenAIRuntimeExecutor: RuntimeTaskExecutor {
    private let endpoint: URL
    private let session: URLSession

    public init(
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!,
        session: URLSession = .shared
    ) {
        self.endpoint = endpoint
        self.session = session
    }

    public func execute(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        guard let apiKey = PlannerCredentialStore.configuredOpenAIAPIKey(), !apiKey.isEmpty else {
            throw AgentError.missingDependency(
                "OpenAI API key is missing. Open Settings, paste your key in OpenAI Runtime, and save it."
            )
        }

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "openai.start",
            message: "Asking OpenAI runtime",
            progress: 0.30
        ))

        let envelope = try await createResponse(
            prompt: request.prompt,
            apiKey: apiKey,
            context: context,
            contextItems: request.contextItems
        )

        var answer = envelope.outputText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if answer.isEmpty {
            answer = "OpenAI completed the task but did not return display text."
        }

        var artifacts: [URL] = []
        var contextItems: [RecentContextItem] = []
        if shouldDownload(for: request.prompt),
           let remoteURL = downloadURL(from: answer, envelope: envelope) {
            emit(TaskEvent(
                kind: .stageChanged,
                stage: "openai.download",
                message: "Downloading \(remoteURL.absoluteString)",
                progress: 0.70
            ))
            let downloaded = try await download(remoteURL, outputRoot: request.outputRoot)
            artifacts.append(downloaded)
            contextItems.append(RecentContextItem(
                id: "artifact:\(downloaded.path)",
                kind: .artifact,
                label: downloaded.lastPathComponent,
                value: downloaded.path,
                path: downloaded.path,
                source: "Downloaded by OpenAI runtime",
                supportedActions: ["open", "reveal", "summarize"]
            ))
            answer += "\n\nDownloaded: \(downloaded.path)"
        }

        _ = try writeTranscript(
            answer: answer,
            outputRoot: request.outputRoot,
            taskID: request.taskID
        )

        return RuntimeExecutionResult(
            answer: answer,
            artifacts: artifacts.filter(DisplayArtifactResolver.isUserVisibleArtifact),
            contextItems: contextItems,
            verifierMessage: "OpenAI response completed."
        )
    }

    private func createResponse(
        prompt: String,
        apiKey: String,
        context: AgentContext,
        contextItems: [RecentContextItem]
    ) async throws -> OpenAIResponsesEnvelope {
        let contextSummary = contextItems.prefix(8).map { item in
            "- \(item.isActive ? "active " : "")\(item.kind.rawValue): \(item.label)\(item.path.map { " at \($0)" } ?? "")"
        }.joined(separator: "\n")
        let systemPrompt = """
        You are the AUC native Swift runtime using the OpenAI Responses API.
        Help the user complete Mac tasks by finding accurate information and producing concrete next steps.
        AUC is a real native Mac app with a Swift tool layer. It can open apps, URLs, folders, and local files; inspect active local files; convert active PDFs to DOCX; draft Mail or Messages shares; save CSV artifacts; reveal outputs; and download files after you identify a direct URL.
        Never say that AUC cannot open apps, click UI, modify files, or use local tools because "I am not the Mac app." If a prompt requires a supported local action, describe the intended AUC action route and the needed target/context instead of refusing as a chatbot.
        Use web search for web/current information.
        If recent local context is provided, treat words like this, it, current, selected, or opened as references to that context.
        Do not ask the user to upload local context that AUC has already provided.
        If the user asks to download a file, identify the best direct downloadable URL and include it on its own line as:
        DOWNLOAD_URL: https://example.com/file.pdf
        Do not claim a local file was downloaded. The Swift app will perform the download after your response.
        Keep the answer concise and proof-oriented.
        Managed output root: \(context.outputRoot.path)
        Recent local context:
        \(contextSummary.isEmpty ? "none" : contextSummary)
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
                        ["type": "input_text", "text": prompt]
                    ]
                ]
            ],
            "tools": [
                [
                    "type": "web_search",
                    "search_context_size": "medium"
                ]
            ],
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
        if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
            let message = String(data: data, encoding: .utf8) ?? "OpenAI request failed."
            throw AgentError.executionFailed("OpenAI request failed: \(message)")
        }
        return try JSONDecoder().decode(OpenAIResponsesEnvelope.self, from: data)
    }

    private func shouldDownload(for prompt: String) -> Bool {
        let normalized = prompt.lowercased()
        return normalized.contains("download") || normalized.contains("save the file")
    }

    private func downloadURL(from answer: String, envelope: OpenAIResponsesEnvelope) -> URL? {
        if let explicit = answer
            .components(separatedBy: .newlines)
            .first(where: { $0.localizedCaseInsensitiveContains("DOWNLOAD_URL:") }) {
            let raw = explicit
                .replacingOccurrences(of: "DOWNLOAD_URL:", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased()) {
                return url
            }
        }

        for url in envelope.citedURLs {
            if preferredDownloadURL(url) {
                return url
            }
        }

        return extractURLs(from: answer).first(where: preferredDownloadURL)
            ?? extractURLs(from: answer).first
    }

    private func preferredDownloadURL(_ url: URL) -> Bool {
        let text = url.absoluteString.lowercased()
        return text.hasSuffix(".pdf")
            || text.hasSuffix(".csv")
            || text.hasSuffix(".zip")
            || text.contains("arxiv.org/pdf")
    }

    private func extractURLs(from text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return detector.matches(in: text, range: range).compactMap(\.url)
    }

    private func download(_ url: URL, outputRoot: URL) async throws -> URL {
        let (temporaryURL, response) = try await session.download(from: url)
        let suggestedName = (response.suggestedFilename?.isEmpty == false ? response.suggestedFilename : nil)
            ?? url.lastPathComponent.nonEmpty
            ?? "download-\(UUID().uuidString).dat"
        let directory = outputRoot.appendingPathComponent("openai-downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(sanitizeFileName(suggestedName))
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        return destination
    }

    private func writeTranscript(answer: String, outputRoot: URL, taskID: UUID) throws -> URL {
        let directory = outputRoot.appendingPathComponent("openai-runs", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileURL = directory.appendingPathComponent("\(taskID.uuidString).md")
        try answer.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    private func sanitizeFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        return name.components(separatedBy: invalid).joined(separator: "-")
    }
}

private struct OpenAIResponsesEnvelope: Decodable {
    let output: [OpenAIResponseOutputItem]

    var outputText: String? {
        for item in output {
            for content in item.content ?? [] where content.type == "output_text" {
                if let text = content.text {
                    return text
                }
            }
        }
        return nil
    }

    var citedURLs: [URL] {
        output.flatMap { item in
            (item.content ?? []).flatMap { content in
                (content.annotations ?? []).compactMap { annotation in
                    guard let rawURL = annotation.url else { return nil }
                    return URL(string: rawURL)
                }
            }
        }
    }
}

private struct OpenAIResponseOutputItem: Decodable {
    let content: [OpenAIResponseOutputContent]?
}

private struct OpenAIResponseOutputContent: Decodable {
    let type: String
    let text: String?
    let annotations: [OpenAIResponseAnnotation]?
}

private struct OpenAIResponseAnnotation: Decodable {
    let url: String?
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}

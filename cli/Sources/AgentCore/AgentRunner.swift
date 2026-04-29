import Foundation

public final class AgentRunner {
    private let recipes: [any Recipe]
    private let context: AgentContext

    public init(
        recipes: [any Recipe]? = nil,
        context: AgentContext = .live()
    ) {
        self.recipes = recipes ?? [
            LargestFilesZipRecipe(),
            DocxToPdfRecipe(),
            HackerNewsToMarkdownRecipe(),
            GenericMacActionRecipe()
        ]
        self.context = context
    }

    public func prepare(prompt: String) async throws -> PreparedTask {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else {
            throw AgentError.invalidPrompt("Enter a task before preparing a run.")
        }

        if isUnsafeOrOpenEnded(trimmedPrompt) {
            throw AgentError.unsupportedPromptWithSuggestion(
                "I cannot run shell commands, delete/move files, send messages, or perform open-ended app control. For V1, try a verified recipe or a safe generic action like `open my Downloads folder`, `open https://example.com`, or `search the web for Swift menu bar apps`."
            )
        }

        try context.ensureManagedDirectories()

        for recipe in recipes {
            if let task = try recipe.prepare(prompt: trimmedPrompt, context: context) {
                return task
            }
        }

        if let guidance = bestGuidance(for: trimmedPrompt) {
            throw AgentError.unsupportedPromptWithSuggestion(guidance.message)
        }

        throw AgentError.unsupportedPrompt
    }

    public func run(task: PreparedTask) -> AsyncStream<TaskEvent> {
        AsyncStream { continuation in
            Task {
                func emit(_ event: TaskEvent) {
                    continuation.yield(event)
                }

                do {
                    guard let recipe = recipes.first(where: { $0.name == task.recipeName }) else {
                        throw AgentError.unsupportedPrompt
                    }

                    try context.ensureManagedDirectories()
                    emit(TaskEvent(
                        kind: .started,
                        stage: "start",
                        message: "Starting \(task.recipeName)",
                        progress: 0.0
                    ))

                    let artifacts = try await recipe.run(task: task, context: context, emit: emit)

                    emit(TaskEvent(
                        kind: .completed,
                        stage: "complete",
                        message: "Completed \(task.recipeName)",
                        progress: 1.0,
                        artifactPaths: artifacts
                    ))
                } catch {
                    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    emit(TaskEvent(
                        kind: .verificationFailed,
                        stage: "failed",
                        message: message,
                        progress: 1.0
                    ))
                    emit(TaskEvent(
                        kind: .completed,
                        stage: "failed",
                        message: "Run failed",
                        progress: 1.0
                    ))
                }

                continuation.finish()
            }
        }
    }

    public func runDoctor(networkCheck: @escaping Doctor.NetworkCheck = Doctor.defaultNetworkCheck) async -> DoctorReport {
        await Doctor(context: context, networkCheck: networkCheck).run()
    }

    public func createDemoData() throws -> DemoDataSet {
        try DemoDataBuilder(context: context).create()
    }

    private func bestGuidance(for prompt: String) -> RecipePromptGuidance? {
        recipes
            .compactMap { $0.descriptor.guidance(for: prompt) }
            .sorted {
                if $0.score == $1.score {
                    return $0.recipeName < $1.recipeName
                }
                return $0.score > $1.score
            }
            .first
    }

    private func isUnsafeOrOpenEnded(_ prompt: String) -> Bool {
        let patterns = [
            #"(?i)\brm\s+-"#,
            #"(?i)\b(delete|remove|trash|move|rename|copy)\b"#,
            #"(?i)\b(run|execute)\s+(a\s+)?(shell|terminal|command|script)\b"#,
            #"(?i)\b(send|reply|email|message|text)\b"#,
            #"(?i)\b(control|click|type|press)\b"#
        ]

        return patterns.contains { pattern in
            prompt.range(of: pattern, options: .regularExpression) != nil
        }
    }
}

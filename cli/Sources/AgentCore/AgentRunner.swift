import Foundation

public final class AgentRunner {
    private let recipes: [any Recipe]
    private let context: AgentContext
    private let planningPipeline: PlanningPipeline

    public init(
        recipes: [any Recipe]? = nil,
        context: AgentContext = .live(),
        llmPlanClient: (any LLMPlanClient)? = nil
    ) {
        self.recipes = recipes ?? [
            LargestFilesZipRecipe(),
            DocxToPdfRecipe(),
            HackerNewsToMarkdownRecipe(),
            DynamicFileWorkflowRecipe(),
            MediaPlaybackRecipe(),
            VisualExtractionRecipe(),
            GenericMacActionRecipe()
        ]
        self.context = context
        self.planningPipeline = PlanningPipeline(context: context, llmClient: llmPlanClient)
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

        if let clarification = planningPipeline.preflightClarificationIfNeeded(for: trimmedPrompt) {
            return clarification
        }

        for recipe in recipes {
            if let task = try recipe.prepare(prompt: trimmedPrompt, context: context) {
                let category: IntentCategory = recipe.name == "GenericMacAction" ? .genericMacAction : .v1Recipe
                let planning = PlanningPipeline.cannedPlan(for: task, category: category)
                return task.withPlanning(
                    intentAnalysis: planning.0,
                    executionPlan: planning.1
                )
            }
        }

        if let plannedTask = try await planningPipeline.prepare(prompt: trimmedPrompt) {
            return plannedTask
        }

        if let guidance = bestGuidance(for: trimmedPrompt) {
            throw AgentError.unsupportedPromptWithSuggestion(guidance.message)
        }

        throw AgentError.unsupportedPrompt
    }

    public func run(task: PreparedTask) -> AsyncStream<TaskEvent> {
        AsyncStream { continuation in
            let worker = Task {
                func emit(_ event: TaskEvent) {
                    continuation.yield(event)
                }

                do {
                    try Task.checkCancellation()
                    guard task.isExecutable else {
                        throw AgentError.invalidPrompt("This plan needs clarification before it can run.")
                    }

                    guard let recipe = recipes.first(where: { $0.name == task.recipeName }) else {
                        throw AgentError.unsupportedPrompt
                    }

                    try context.ensureManagedDirectories()
                    try Task.checkCancellation()
                    emit(TaskEvent(
                        kind: .started,
                        stage: "start",
                        message: "Starting \(task.recipeName)",
                        progress: 0.0
                    ))

                    let artifacts = try await recipe.run(task: task, context: context, emit: emit)

                    try Task.checkCancellation()
                    emit(TaskEvent(
                        kind: .completed,
                        stage: "complete",
                        message: "Completed \(task.recipeName)",
                        progress: 1.0,
                        artifactPaths: artifacts
                    ))
                } catch is CancellationError {
                    emit(TaskEvent(
                        kind: .cancelled,
                        stage: "cancelled",
                        message: "Cancelled by user.",
                        progress: 1.0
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
            continuation.onTermination = { _ in
                worker.cancel()
            }
        }
    }

    public func saveExtractionPreview(_ preview: ExtractionPreview, for task: PreparedTask) throws -> TaskRunSummary {
        guard task.recipeName == PlanningPipeline.visualExtractionRecipeName else {
            throw AgentError.invalidPrompt("Save CSV is only available for visual extraction previews.")
        }
        guard preview.taskID == task.id else {
            throw AgentError.invalidPrompt("This preview does not belong to the prepared task.")
        }
        guard preview.saveRecommendation != .blocked else {
            throw AgentError.verificationFailed(
                preview.understandingResult?.recommendedRetryAction
                    ?? "The preview is blocked because the captured text does not look like valid Spotify liked-song rows."
            )
        }

        try context.ensureManagedDirectories()
        let output = try context.csvWriter.write(preview: preview, context: context)
        let screenshot = preview.sourceScreenshotPath
        if FileManager.default.fileExists(atPath: screenshot.path) {
            try context.pathPolicy.ensureAllowedOutput(screenshot)
        }

        return TaskRunSummary(
            id: task.id,
            recipeName: task.recipeName,
            prompt: task.prompt,
            inputs: task.inputSummary + [
                "Rows saved: \(preview.rows.count)",
                "Save recommendation: \(preview.saveRecommendation.rawValue)",
                "Semantic confidence: \(preview.semanticConfidence.map { String(format: "%.0f%%", $0 * 100) } ?? "not available")",
                "Screenshot proof: \(screenshot.path)"
            ],
            plannedOutputs: [preview.proposedOutputPath],
            artifactPaths: FileManager.default.fileExists(atPath: screenshot.path) ? [output, screenshot] : [output],
            verificationStatus: .passed,
            verifierMessage: "Verified \(preview.rows.count) Spotify liked song row\(preview.rows.count == 1 ? "" : "s") in CSV.",
            errorMessage: nil,
            intentSummary: task.intentAnalysis?.normalizedIntent,
            intentConfidence: task.intentAnalysis?.confidence,
            intentConfidenceBand: task.intentAnalysis?.confidenceBand,
            planTitle: task.executionPlan?.title,
            startedAt: preview.createdAt,
            finishedAt: context.dateProvider()
        )
    }

    public func runDoctor(
        includeAdvanced: Bool = false,
        networkCheck: @escaping Doctor.NetworkCheck = Doctor.defaultNetworkCheck
    ) async -> DoctorReport {
        await Doctor(context: context, networkCheck: networkCheck).run(includeAdvanced: includeAdvanced)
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

import Foundation

public final class AgentRunner {
    private let context: AgentContext
    private let toolPlannerExecutor: any ToolPlannerExecutor

    public init(
        context: AgentContext = .live(),
        llmPlanClient: (any LLMPlanClient)? = nil,
        toolPlannerExecutor: any ToolPlannerExecutor = LiveToolPlannerExecutor()
    ) {
        self.context = context
        self.toolPlannerExecutor = toolPlannerExecutor
    }

    public func prepare(
        prompt: String,
        recentContext: [RecentContextItem] = [],
        activeContextID: String? = nil,
        activeTask: TaskThread? = nil,
        riskOverride: ToolPlannerRiskOverride? = nil
    ) async throws -> PreparedTask {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else {
            throw AgentError.invalidPrompt("Enter a task before preparing a run.")
        }

        try context.ensureManagedDirectories()

        let plan = try await toolPlannerExecutor.plan(
            prompt: trimmedPrompt,
            context: context,
            recentContext: recentContext,
            activeContextID: activeContextID,
            activeTask: activeTask,
            riskOverride: riskOverride
        )
        return try ToolPlannerTaskBuilder.makeTask(
            prompt: trimmedPrompt,
            plan: plan,
            createdAt: context.dateProvider(),
            recentContext: recentContext,
            activeContextID: activeContextID,
            activeTask: activeTask,
            riskOverride: riskOverride
        )
    }

    public func run(task: PreparedTask) -> AsyncStream<TaskEvent> {
        AsyncStream { continuation in
            let worker = Task {
                var sawConfirmationRequired = false

                func emit(_ event: TaskEvent) {
                    if event.kind == .confirmationRequired {
                        sawConfirmationRequired = true
                    }
                    continuation.yield(event)
                }

                do {
                    try Task.checkCancellation()
                    guard task.isExecutable else {
                        throw AgentError.invalidPrompt("This plan needs clarification before it can run.")
                    }

                    try context.ensureManagedDirectories()
                    try Task.checkCancellation()
                    emit(TaskEvent(
                        kind: .started,
                        stage: "start",
                        message: "Starting auc task",
                        progress: 0.0
                    ))

                    let artifacts: [URL]
                    if task.recipeName == ToolPlannerTaskBuilder.recipeName {
                        artifacts = try await toolPlannerExecutor.run(task: task, context: context, emit: emit)
                    } else {
                        throw AgentError.unsupportedPromptWithSuggestion(
                            "This build only runs validated task workflows. Please prepare the task again."
                        )
                    }

                    try Task.checkCancellation()
                    if !sawConfirmationRequired {
                        emit(TaskEvent(
                            kind: .completed,
                            stage: "complete",
                            message: "Completed auc task",
                            progress: 1.0,
                            artifactPaths: artifacts
                        ))
                    }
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

}

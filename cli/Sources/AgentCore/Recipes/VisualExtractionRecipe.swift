import Foundation

public struct VisualExtractionRecipe: Recipe {
    public let name = PlanningPipeline.visualExtractionRecipeName
    public let descriptor = RecipeDescriptor(
        name: PlanningPipeline.visualExtractionRecipeName,
        displayName: "Visual Extraction",
        summary: "capture app windows, OCR visible data, preview it, then save verified exports",
        examples: [
            "go to my liked songs and create a csv of my first 10 liked songs on Spotify",
            "export first 10 Spotify liked songs to csv"
        ],
        intentKeywords: ["spotify", "liked songs", "csv", "export", "screenshot", "ocr"],
        missingParameterMessage: "Ask for Spotify Liked Songs as CSV, like `export first 10 Spotify liked songs to csv`."
    )

    public init() {}

    public func prepare(prompt: String, context: AgentContext) throws -> PreparedTask? {
        nil
    }

    public func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL] {
        guard
            let requestedCountValue = task.metadata["requestedCount"],
            let requestedCount = Int(requestedCountValue),
            let outputPath = task.metadata["proposedOutputPath"]
        else {
            throw AgentError.executionFailed("Prepared visual extraction metadata is missing.")
        }

        let output = URL(fileURLWithPath: outputPath).standardizedFileURL
        let workspace = context.workspace(for: task)
        let screenshot = workspace.appendingPathComponent("spotify-liked-songs.png")

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Open Liked Songs",
            message: "Opening Spotify Liked Songs",
            progress: 0.12
        ))
        try context.spotifyLibraryClient.openLikedSongs()

        try await Task.sleep(nanoseconds: 1_200_000_000)

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Capture Spotify window",
            message: "Finding and capturing the Spotify window",
            progress: 0.30
        ))
        let window = try context.windowLocator.locateWindow(ownerName: "Spotify")
        let screenshotURL = try context.screenCaptureClient.capture(window: window, to: screenshot)

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "OCR screenshot",
            message: "Reading visible text with Apple Vision",
            progress: 0.52,
            artifactPaths: [screenshotURL]
        ))
        let observations = try context.ocrClient.recognizeText(in: screenshotURL)

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Extract visible tracks",
            message: "Grouping OCR into visible track rows",
            progress: 0.66,
            artifactPaths: [screenshotURL]
        ))
        let parseResult = VisualRowParser().parseSpotifyLikedSongs(
            observations: observations,
            requestedCount: requestedCount
        )

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Understand screenshot",
            message: "Checking whether the captured text is actually the Liked Songs table",
            progress: 0.78,
            artifactPaths: [screenshotURL]
        ))
        let understanding = try await context.understandingConnector.analyzeVisualExtraction(
            VisualUnderstandingRequest(
                prompt: task.prompt,
                targetTask: "Export visible Spotify Liked Songs rows to CSV.",
                requestedCount: requestedCount,
                screenshotPath: screenshotURL,
                observations: observations,
                parserResult: parseResult
            )
        )

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Prepare CSV preview",
            message: "Preparing preview for \(understanding.rows.count) row\(understanding.rows.count == 1 ? "" : "s")",
            progress: 0.90,
            artifactPaths: [screenshotURL]
        ))

        let warnings = Array(Set(parseResult.warnings + understanding.warnings)).sorted()
        let preview = ExtractionPreview(
            taskID: task.id,
            requestedCount: requestedCount,
            rows: understanding.rows,
            warnings: warnings,
            sourceScreenshotPath: screenshotURL,
            proposedOutputPath: output,
            understandingResult: understanding,
            createdAt: context.dateProvider()
        )

        let isBlocked = understanding.saveRecommendation == .blocked
        let message: String
        if isBlocked {
            message = understanding.recommendedRetryAction
                ?? "Preview is blocked because the visible text does not look like Spotify Liked Songs rows."
        } else {
            message = "Preview ready with \(preview.rows.count) visible Spotify row\(preview.rows.count == 1 ? "" : "s"). CSV not written yet."
        }

        emit(TaskEvent(
            kind: isBlocked ? .verificationFailed : .verificationPassed,
            stage: "Prepare CSV preview",
            message: message,
            progress: 1.0,
            artifactPaths: [screenshotURL],
            extractionPreview: preview
        ))

        return []
    }
}

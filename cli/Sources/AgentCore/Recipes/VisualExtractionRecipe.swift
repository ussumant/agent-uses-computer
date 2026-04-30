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
            progress: 0.72,
            artifactPaths: [screenshotURL]
        ))
        let parseResult = VisualRowParser().parseSpotifyLikedSongs(
            observations: observations,
            requestedCount: requestedCount
        )

        guard !parseResult.rows.isEmpty else {
            throw AgentError.verificationFailed(
                "I could not extract any visible Spotify track rows. Make sure Liked Songs is visible, then run again."
            )
        }

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Prepare CSV preview",
            message: "Preparing preview for \(parseResult.rows.count) row\(parseResult.rows.count == 1 ? "" : "s")",
            progress: 0.90,
            artifactPaths: [screenshotURL]
        ))

        let preview = ExtractionPreview(
            taskID: task.id,
            requestedCount: requestedCount,
            rows: parseResult.rows,
            warnings: parseResult.warnings,
            sourceScreenshotPath: screenshotURL,
            proposedOutputPath: output,
            createdAt: context.dateProvider()
        )

        emit(TaskEvent(
            kind: .verificationPassed,
            stage: "Prepare CSV preview",
            message: "Preview ready with \(preview.rows.count) visible Spotify row\(preview.rows.count == 1 ? "" : "s"). CSV not written yet.",
            progress: 1.0,
            artifactPaths: [screenshotURL],
            extractionPreview: preview
        ))

        return []
    }
}

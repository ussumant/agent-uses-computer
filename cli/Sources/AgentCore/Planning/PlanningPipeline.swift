import Foundation

public final class PlanningPipeline {
    public static let dynamicRecipeName = "DynamicFileWorkflow"
    public static let clarificationRecipeName = "PlanningClarification"
    public static let mediaRecipeName = "MediaPlayback"
    public static let visualExtractionRecipeName = "VisualExtraction"

    private let context: AgentContext
    private let actionRegistry: ActionRegistry
    private let capabilityRegistry: CapabilityRegistry
    private let llmClient: (any LLMPlanClient)?
    private let promptUnderstanding: PromptUnderstanding

    public init(
        context: AgentContext,
        actionRegistry: ActionRegistry = ActionRegistry(),
        capabilityRegistry: CapabilityRegistry = CapabilityRegistry(),
        llmClient: (any LLMPlanClient)? = nil
    ) {
        self.context = context
        self.actionRegistry = actionRegistry
        self.capabilityRegistry = capabilityRegistry
        self.llmClient = llmClient
        self.promptUnderstanding = PromptUnderstanding(context: context)
    }

    public func preflightClarificationIfNeeded(for prompt: String) -> PreparedTask? {
        let understanding = promptUnderstanding.analyze(prompt: prompt)
        guard let request = understanding.clarificationRequest else {
            return nil
        }

        return clarificationTask(
            prompt: prompt,
            normalizedIntent: understanding.normalizedIntent ?? "File workflow needs clarification",
            missingSlots: request.missingSlots,
            reasons: understanding.reasons,
            confidence: understanding.confidence,
            riskLevel: .medium,
            recommendedAction: .clarify,
            executionPlan: nil,
            clarificationRequest: request
        )
    }

    public func prepare(prompt: String) async throws -> PreparedTask? {
        if let visualTask = try spotifyLikedSongsCSVTask(for: prompt) {
            return visualTask
        }

        if let mediaTask = try await mediaPlaybackTask(for: prompt) {
            return mediaTask
        }

        if let task = try deterministicDynamicPlan(for: prompt) {
            return task
        }

        if let clarification = clarificationTaskIfNeeded(for: prompt) {
            return clarification
        }

        guard let llmClient else {
            return nil
        }

        let draft = try await llmClient.draftPlan(
            prompt: prompt,
            actionRegistry: actionRegistry,
            planningContext: LLMPlanningContext(
                outputRoot: context.outputRoot.path,
                workspaceRoot: context.workspaceRoot.path,
                timestamp: PromptParsing.fileTimestamp(context.dateProvider())
            )
        )
        return try task(from: draft, prompt: prompt)
    }

    public func task(from draft: LLMPlanDraft, prompt: String) throws -> PreparedTask {
        let intent = draft.intentAnalysis
        if !intent.canExecute {
            return clarificationTask(
                prompt: prompt,
                normalizedIntent: intent.normalizedIntent,
                missingSlots: intent.missingSlots,
                reasons: intent.reasons,
                confidence: intent.confidence,
                riskLevel: intent.riskLevel,
                recommendedAction: intent.recommendedAction,
                executionPlan: draft.executionPlan
            )
        }

        try capabilityRegistry.validate(plan: draft.executionPlan)
        try actionRegistry.validate(plan: draft.executionPlan, context: context)
        return makeDynamicTask(
            prompt: prompt,
            intentAnalysis: intent,
            executionPlan: draft.executionPlan,
            inputSummary: inputSummary(for: draft.executionPlan),
            outputPaths: outputPaths(for: draft.executionPlan),
            dryRunSummary: dryRunSummary(for: draft.executionPlan),
            safetyWarnings: safetyWarnings(for: draft.executionPlan),
            createdAt: context.dateProvider()
        )
    }

    public static func cannedPlan(for task: PreparedTask, category: IntentCategory) -> (IntentAnalysis, ExecutionPlan) {
        let intent = IntentAnalysis.highConfidence(
            prompt: task.prompt,
            normalizedIntent: task.recipeName,
            category: category,
            reasons: [
                "Matched an allowlisted legacy deterministic workflow.",
                "Required inputs were resolved during dry run."
            ],
            riskLevel: task.outputPaths.isEmpty ? .low : .medium
        )

        let steps = task.stageLabels.enumerated().map { index, label in
            PlanStep(
                id: "v1-\(index + 1)",
                title: label,
                actionID: "v1.\(task.recipeName)",
                expectedResult: label
            )
        }

        let plan = ExecutionPlan(
            title: task.recipeName,
            summary: task.dryRunSummary.first ?? "Run deterministic workflow.",
            steps: steps,
            expectedOutputs: task.outputPaths.map(\.path),
            verifierExpectations: ["The existing workflow verifier must pass before completion."],
            riskNotes: task.safetyWarnings
        )

        return (intent, plan)
    }

    private func spotifyLikedSongsCSVTask(for prompt: String) throws -> PreparedTask? {
        let lowercased = prompt.lowercased()
        let spotifyIntent = lowercased.contains("spotify")
        let likedSongsIntent = lowercased.contains("liked song")
            || lowercased.contains("liked songs")
            || lowercased.contains("collection")
        let csvIntent = lowercased.contains("csv")
            || lowercased.contains("spreadsheet")
            || lowercased.contains("export")
            || lowercased.contains("create")
            || lowercased.contains("write")
            || lowercased.contains("save")

        guard spotifyIntent, likedSongsIntent, csvIntent else {
            return nil
        }

        let count = max(1, PromptParsing.integer(in: prompt, default: 10))

        guard context.spotifyLibraryClient.isInstalled else {
            return visualExtractionClarificationTask(
                prompt: prompt,
                normalizedIntent: "Export Spotify Liked Songs to CSV",
                missingSlots: ["Spotify app"],
                reasons: ["Spotify desktop app is required for M5 visual extraction."],
                confidence: 0.74
            )
        }

        let id = UUID()
        let stamp = PromptParsing.fileTimestamp(context.dateProvider())
        let output = context.outputRoot
            .appendingPathComponent("spotify-liked-songs-\(count)-\(stamp)-\(PromptParsing.shortID(id))")
            .appendingPathExtension("csv")
        try context.pathPolicy.ensureAllowedOutput(output)

        let intent = IntentAnalysis.highConfidence(
            prompt: prompt,
            normalizedIntent: "Export Spotify Liked Songs to CSV",
            category: .visualExtraction,
            reasons: [
                "Detected Spotify Liked Songs export intent.",
                "Detected CSV output request.",
                "M5 uses preview-first OCR extraction before writing any CSV."
            ],
            riskLevel: .medium
        )

        let plan = ExecutionPlan(
            title: "Preview Spotify Liked Songs CSV",
            summary: "Open Spotify Liked Songs, capture the Spotify window, OCR visible rows, and preview \(count) row\(count == 1 ? "" : "s") before saving CSV.",
            steps: [
                PlanStep(
                    id: "open-liked-songs",
                    title: "Open Liked Songs",
                    actionID: "spotify.library.openLikedSongs",
                    expectedResult: "Spotify opens to the current user's Liked Songs collection."
                ),
                PlanStep(
                    id: "capture-window",
                    title: "Capture Spotify window",
                    actionID: "mac.window.capture",
                    arguments: ["ownerName": .string("Spotify")],
                    expectedResult: "Only the Spotify window is captured into a task workspace screenshot."
                ),
                PlanStep(
                    id: "ocr",
                    title: "OCR screenshot",
                    actionID: "mac.vision.ocrText",
                    expectedResult: "Apple Vision returns visible text observations from the screenshot."
                ),
                PlanStep(
                    id: "extract",
                    title: "Extract visible tracks",
                    actionID: "spotify.library.extractVisibleTracks",
                    arguments: ["requestedCount": .number(Double(count))],
                    expectedResult: "Visible OCR text is grouped into Spotify track rows."
                ),
                PlanStep(
                    id: "preview",
                    title: "Prepare CSV preview",
                    actionID: "file.prepareCSVPreview",
                    arguments: ["outputPath": .string(output.path)],
                    expectedResult: "A preview is shown. The CSV is not written until Save CSV is clicked."
                )
            ],
            expectedOutputs: [output.path],
            verifierExpectations: [
                "At least one visible row must be extracted before preview.",
                "Save CSV verifies schema, row count, non-empty titles, and screenshot proof."
            ],
            riskNotes: [
                "No Spotify OAuth, client secrets, or web fallback are used.",
                "Run captures only the Spotify window and does not write the CSV.",
                "CSV writes are allowed only under \(context.outputRoot.path)."
            ]
        )
        try capabilityRegistry.validate(plan: plan)

        return PreparedTask(
            id: id,
            recipeName: Self.visualExtractionRecipeName,
            prompt: prompt,
            inputSummary: [
                "App: Spotify",
                "Library: Liked Songs",
                "Requested rows: \(count)"
            ],
            outputPaths: [output],
            dryRunSummary: plan.steps.map { "\($0.title): \($0.expectedResult)" },
            safetyWarnings: plan.riskNotes,
            stageLabels: plan.steps.map(\.title),
            metadata: [
                "requestedCount": String(count),
                "proposedOutputPath": output.path
            ],
            createdAt: context.dateProvider(),
            intentAnalysis: intent,
            executionPlan: plan
        )
    }

    private func visualExtractionClarificationTask(
        prompt: String,
        normalizedIntent: String,
        missingSlots: [String],
        reasons: [String],
        confidence: Double
    ) -> PreparedTask {
        let intent = IntentAnalysis(
            originalPrompt: prompt,
            normalizedIntent: normalizedIntent,
            category: .visualExtraction,
            confidence: confidence,
            missingSlots: missingSlots,
            riskLevel: .medium,
            reasons: reasons,
            recommendedAction: .clarify
        )
        let plan = ExecutionPlan(
            title: "Set up visual extraction",
            summary: "Spotify Liked Songs CSV needs the Spotify desktop app before Run can be enabled.",
            steps: [],
            expectedOutputs: [],
            verifierExpectations: ["Run remains disabled until visual extraction can be performed."],
            riskNotes: ["No files will be written."]
        )

        return PreparedTask(
            recipeName: Self.clarificationRecipeName,
            prompt: prompt,
            inputSummary: ["Prompt: \(prompt)"],
            outputPaths: [],
            dryRunSummary: [
                "I understood: \(normalizedIntent)",
                "Missing: \(missingSlots.joined(separator: ", "))"
            ],
            safetyWarnings: ["Run is disabled until Spotify desktop visual extraction is available."],
            stageLabels: [],
            metadata: ["missingSlots": PromptParsing.metadataList(missingSlots)],
            createdAt: context.dateProvider(),
            intentAnalysis: intent,
            executionPlan: plan
        )
    }

    private func mediaPlaybackTask(for prompt: String) async throws -> PreparedTask? {
        let lowercased = prompt.lowercased()
        let playIntent = PromptParsing.containsAny(["play", "listen to", "start"], in: prompt)
        let knownMediaApp = lowercased.contains("spotify")
        let unsupportedMediaApp = lowercased.contains("apple music")
            || lowercased.contains("youtube music")
            || lowercased.contains("tidal")
            || lowercased.contains("soundcloud")

        guard playIntent, knownMediaApp || unsupportedMediaApp || lowercased.contains("song") || lowercased.contains("track") else {
            return nil
        }

        if unsupportedMediaApp, !knownMediaApp {
            throw AgentError.unsupportedPromptWithSuggestion(
                "Media playback is currently registered for Spotify only. Try: `play Shoot to Thrill on Spotify`."
            )
        }

        guard knownMediaApp else {
            return mediaClarificationTask(
                prompt: prompt,
                normalizedIntent: "Play media",
                missingSlots: ["app"],
                reasons: ["I can plan media playback, but M4 needs an explicit supported app: Spotify."],
                confidence: 0.72
            )
        }

        guard context.spotifyAppClient.isInstalled else {
            return mediaClarificationTask(
                prompt: prompt,
                normalizedIntent: "Play track on Spotify",
                missingSlots: ["Spotify app"],
                reasons: ["Spotify is not installed, so playback cannot be verified."],
                confidence: 0.74
            )
        }

        guard context.spotifyAppClient.scriptingSupported else {
            return mediaClarificationTask(
                prompt: prompt,
                normalizedIntent: "Play track on Spotify",
                missingSlots: ["Spotify AppleScript playback"],
                reasons: ["Spotify is installed, but its playback scripting commands were not detected."],
                confidence: 0.74
            )
        }

        if let directURI = spotifyTrackURI(in: prompt) {
            let query = trackQuery(in: prompt) ?? directURI
            let candidate = SpotifyTrackCandidate(
                query: query,
                name: query == directURI ? "Spotify track URI" : query,
                artist: "",
                album: "",
                uri: directURI
            )
            return try mediaTask(prompt: prompt, candidate: candidate, resolvedBy: "direct Spotify track URI")
        }

        guard let query = trackQuery(in: prompt), !query.isEmpty else {
            return mediaClarificationTask(
                prompt: prompt,
                normalizedIntent: "Play track on Spotify",
                missingSlots: ["trackQuery"],
                reasons: ["I found Spotify playback intent, but not the song or track to play."],
                confidence: 0.77
            )
        }

        guard context.spotifyCatalogResolver.isConfigured else {
            guard context.permissionChecker.accessibilityTrusted else {
                return mediaClarificationTask(
                    prompt: prompt,
                    normalizedIntent: "Play track on Spotify",
                    missingSlots: ["Computer Use permission"],
                    reasons: [
                        "No Spotify catalog credentials are configured, so I would need to search inside the local Spotify app.",
                        "macOS blocks fixed keystroke automation until Computer Use permission is granted through Accessibility."
                    ],
                    confidence: 0.78
                )
            }
            return try mediaLocalSearchTask(
                prompt: prompt,
                query: query,
                reason: "No Spotify catalog credentials are configured, so I will search inside the local Spotify app instead."
            )
        }

        do {
            let candidate = try await context.spotifyCatalogResolver.resolveTrack(query: query)
            return try mediaTask(prompt: prompt, candidate: candidate, resolvedBy: "Spotify catalog search")
        } catch {
            guard context.permissionChecker.accessibilityTrusted else {
                return mediaClarificationTask(
                    prompt: prompt,
                    normalizedIntent: "Play track on Spotify",
                    missingSlots: ["Computer Use permission"],
                    reasons: [
                        "Spotify catalog search failed, so the fallback would need to search inside the local Spotify app.",
                        "macOS blocks fixed keystroke automation until Computer Use permission is granted through Accessibility."
                    ],
                    confidence: 0.78
                )
            }
            return try mediaLocalSearchTask(
                prompt: prompt,
                query: query,
                reason: "Spotify catalog search failed, so I will search inside the local Spotify app instead."
            )
        }
    }

    private func mediaTask(
        prompt: String,
        candidate: SpotifyTrackCandidate,
        resolvedBy: String
    ) throws -> PreparedTask {
        let intent = IntentAnalysis.highConfidence(
            prompt: prompt,
            normalizedIntent: "Play track on Spotify",
            category: .mediaPlayback,
            reasons: [
                "Detected Spotify playback intent.",
                "Resolved a track URI via \(resolvedBy).",
                "Spotify is installed and exposes playback scripting."
            ],
            riskLevel: .low
        )

        let trackLabel = candidate.artist.isEmpty ? candidate.name : "\(candidate.name) by \(candidate.artist)"
        let plan = ExecutionPlan(
            title: "Play track on Spotify",
            summary: "Open Spotify, play \(trackLabel), and verify playback.",
            steps: [
                PlanStep(
                    id: "resolve",
                    title: "Resolve track",
                    actionID: "media.spotify.resolveTrack",
                    arguments: [
                        "query": .string(candidate.query),
                        "uri": .string(candidate.uri),
                        "trackName": .string(candidate.name),
                        "artist": .string(candidate.artist),
                        "album": .string(candidate.album)
                    ],
                    expectedResult: "Resolved \(trackLabel) to \(candidate.uri)."
                ),
                PlanStep(
                    id: "open",
                    title: "Open Spotify",
                    actionID: "media.spotify.openApp",
                    expectedResult: "Spotify is opened."
                ),
                PlanStep(
                    id: "play",
                    title: "Play track",
                    actionID: "media.spotify.playTrackURI",
                    arguments: ["uri": .string(candidate.uri)],
                    expectedResult: "Spotify receives a play request for \(candidate.uri)."
                ),
                PlanStep(
                    id: "verify",
                    title: "Verify playback",
                    actionID: "media.spotify.verifyPlayback",
                    arguments: [
                        "uri": .string(candidate.uri),
                        "trackName": .string(candidate.name),
                        "artist": .string(candidate.artist)
                    ],
                    expectedResult: "Spotify reports that \(trackLabel) is playing."
                )
            ],
            expectedOutputs: [],
            verifierExpectations: ["Spotify player state is playing and current track matches \(trackLabel)."],
            riskNotes: ["Uses fixed Spotify AppleScript templates only; no files are written."]
        )
        try capabilityRegistry.validate(plan: plan)

        return PreparedTask(
            recipeName: Self.mediaRecipeName,
            prompt: prompt,
            inputSummary: [
                "App: Spotify",
                "Requested track: \(candidate.query)",
                "Resolved track: \(trackLabel)",
                "Album: \(candidate.album.isEmpty ? "Unknown" : candidate.album)",
                "URI: \(candidate.uri)"
            ],
            outputPaths: [],
            dryRunSummary: plan.steps.map { "\($0.title): \($0.expectedResult)" },
            safetyWarnings: [
                "No files will be written.",
                "Uses fixed Spotify AppleScript templates and verifies playback before reporting success."
            ],
            stageLabels: plan.steps.map(\.title),
            metadata: [
                "trackQuery": candidate.query,
                "trackName": candidate.name,
                "trackArtist": candidate.artist,
                "trackAlbum": candidate.album,
                "trackURI": candidate.uri
            ],
            createdAt: context.dateProvider(),
            intentAnalysis: intent,
            executionPlan: plan
        )
    }

    private func mediaLocalSearchTask(
        prompt: String,
        query: String,
        reason: String
    ) throws -> PreparedTask {
        let intent = IntentAnalysis(
            originalPrompt: prompt,
            normalizedIntent: "Play track on Spotify",
            category: .mediaPlayback,
            confidence: 0.88,
            riskLevel: .medium,
            reasons: [
                "Detected Spotify playback intent.",
                reason,
                "Spotify is installed and exposes playback inspection."
            ],
            recommendedAction: .run
        )

        let plan = ExecutionPlan(
            title: "Play track on Spotify",
            summary: "Open Spotify, search for \(query), play the top local result, and verify playback.",
            steps: [
                PlanStep(
                    id: "open",
                    title: "Open Spotify",
                    actionID: "media.spotify.openApp",
                    expectedResult: "Spotify is opened."
                ),
                PlanStep(
                    id: "search",
                    title: "Search and play",
                    actionID: "media.spotify.searchAndPlayTopResult",
                    arguments: ["query": .string(query)],
                    expectedResult: "Spotify receives a fixed local search/play request for \(query)."
                ),
                PlanStep(
                    id: "verify",
                    title: "Verify playback",
                    actionID: "media.spotify.verifyPlayback",
                    arguments: ["trackName": .string(query)],
                    expectedResult: "Spotify reports a playing track matching \(query)."
                )
            ],
            expectedOutputs: [],
            verifierExpectations: ["Spotify player state is playing and current track matches the requested title."],
            riskNotes: [
                "Uses fixed Spotify and System Events automation only; no arbitrary scripts are generated.",
                "The first run may require macOS Accessibility/Automation permission."
            ]
        )
        try capabilityRegistry.validate(plan: plan)

        return PreparedTask(
            recipeName: Self.mediaRecipeName,
            prompt: prompt,
            inputSummary: [
                "App: Spotify",
                "Requested track: \(query)",
                "Resolver: local Spotify search"
            ],
            outputPaths: [],
            dryRunSummary: plan.steps.map { "\($0.title): \($0.expectedResult)" },
            safetyWarnings: [
                "No files will be written.",
                "Uses a fixed local Spotify search flow, then verifies playback before reporting success.",
                "macOS may ask for Accessibility or Automation permission on first run."
            ],
            stageLabels: plan.steps.map(\.title),
            metadata: [
                "trackQuery": query,
                "trackName": query,
                "trackArtist": "",
                "trackAlbum": "",
                "resolutionMode": "localSearch"
            ],
            createdAt: context.dateProvider(),
            intentAnalysis: intent,
            executionPlan: plan
        )
    }

    private func mediaClarificationTask(
        prompt: String,
        normalizedIntent: String,
        missingSlots: [String],
        reasons: [String],
        confidence: Double
    ) -> PreparedTask {
        let intent = IntentAnalysis(
            originalPrompt: prompt,
            normalizedIntent: normalizedIntent,
            category: .mediaPlayback,
            confidence: confidence,
            missingSlots: missingSlots,
            riskLevel: .medium,
            reasons: reasons,
            recommendedAction: .clarify
        )
        let plan = ExecutionPlan(
            title: "Clarify Spotify playback",
            summary: "Spotify playback needs setup or a clearer track before Run can be enabled.",
            steps: [],
            expectedOutputs: [],
            verifierExpectations: ["Run remains disabled until playback can be verified."],
            riskNotes: ["No files will be written."]
        )

        return PreparedTask(
            recipeName: Self.clarificationRecipeName,
            prompt: prompt,
            inputSummary: ["Prompt: \(prompt)"],
            outputPaths: [],
            dryRunSummary: [
                "I understood: \(normalizedIntent)",
                "Missing: \(missingSlots.joined(separator: ", "))"
            ],
            safetyWarnings: ["Run is disabled until Spotify playback can be resolved and verified."],
            stageLabels: [],
            metadata: ["missingSlots": PromptParsing.metadataList(missingSlots)],
            createdAt: context.dateProvider(),
            intentAnalysis: intent,
            executionPlan: plan
        )
    }

    private func deterministicDynamicPlan(for prompt: String) throws -> PreparedTask? {
        if let zipTask = try pdfZipTask(for: prompt) {
            return zipTask
        }

        if let summaryTask = try extensionSummaryTask(for: prompt) {
            return summaryTask
        }

        return nil
    }

    private func pdfZipTask(for prompt: String) throws -> PreparedTask? {
        let lowercased = prompt.lowercased()
        let zipIntent = PromptParsing.containsAny(["zip", "archive", "compress"], in: prompt)
        let fileIntent = PromptParsing.containsAny(["file", "files", "pdf", "pdfs", ".pdf"], in: prompt)
        guard zipIntent, fileIntent else {
            return nil
        }

        guard let folderToken = context.pathPolicy.folderCandidate(in: prompt) else {
            return nil
        }

        let fileExtension = fileExtensionCandidate(in: lowercased)
        let minBytes = minimumByteSize(in: lowercased)
        guard fileExtension != nil || minBytes != nil else {
            return nil
        }

        let folder = try context.pathPolicy.requireReadableFolder(folderToken)
        let id = UUID()
        let stamp = PromptParsing.fileTimestamp(context.dateProvider())
        let output = context.outputRoot
            .appendingPathComponent("dynamic-files-\(stamp)-\(PromptParsing.shortID(id))")
            .appendingPathExtension("zip")
        try context.pathPolicy.ensureAllowedOutput(output)

        var filterArgs: [String: JSONValue] = [:]
        if let fileExtension {
            filterArgs["extension"] = .string(fileExtension)
        }
        if let minBytes {
            filterArgs["minBytes"] = .number(Double(minBytes))
        }

        var selectArgs: [String: JSONValue] = [:]
        if let requestedCount = selectionCount(in: prompt), requestedCount > 0 {
            selectArgs["count"] = .number(Double(requestedCount))
        }

        let plan = ExecutionPlan(
            title: "Zip matching files",
            summary: "Find files matching the requested filters and write one zip archive.",
            steps: [
                PlanStep(
                    id: "list",
                    title: "List files",
                    actionID: "listFiles",
                    arguments: [
                        "folderPath": .string(folder.path),
                        "recursive": .bool(true)
                    ],
                    expectedResult: "Readable files are loaded from \(folder.path)."
                ),
                PlanStep(
                    id: "filter",
                    title: "Filter files",
                    actionID: "filterFiles",
                    arguments: filterArgs,
                    expectedResult: "Only files matching the requested extension or size remain."
                ),
                PlanStep(
                    id: "sort",
                    title: "Sort files",
                    actionID: "sortFiles",
                    arguments: [
                        "sortBy": .string("size"),
                        "descending": .bool(true)
                    ],
                    expectedResult: "Files are sorted by size."
                ),
                PlanStep(
                    id: "select",
                    title: "Select files",
                    actionID: "selectFiles",
                    arguments: selectArgs,
                    expectedResult: selectArgs["count"] == nil ? "All matching files are selected." : "The requested number of files is selected."
                ),
                PlanStep(
                    id: "zip",
                    title: "Create zip",
                    actionID: "zipFiles",
                    arguments: [
                        "folderPath": .string(folder.path),
                        "outputPath": .string(output.path)
                    ],
                    expectedResult: "A zip archive is written under managed outputs."
                )
            ],
            expectedOutputs: [output.path],
            verifierExpectations: ["Zip exists and contains exactly the selected files."],
            riskNotes: ["Writes only to \(context.outputRoot.path)."]
        )

        try actionRegistry.validate(plan: plan, context: context)
        let intent = IntentAnalysis.highConfidence(
            prompt: prompt,
            normalizedIntent: "Find matching files and zip them",
            category: .fileWorkflow,
            reasons: [
                "Detected a file-filtering request.",
                "Detected a zip output request.",
                "Resolved a readable folder."
            ],
            riskLevel: .medium
        )

        return makeDynamicTask(
            id: id,
            prompt: prompt,
            intentAnalysis: intent,
            executionPlan: plan,
            inputSummary: [
                "Folder: \(folder.path)",
                "Filter: \(filterDescription(extension: fileExtension, minBytes: minBytes))"
            ],
            outputPaths: [output],
            dryRunSummary: dryRunSummary(for: plan),
            safetyWarnings: safetyWarnings(for: plan),
            createdAt: context.dateProvider()
        )
    }

    private func extensionSummaryTask(for prompt: String) throws -> PreparedTask? {
        let summaryIntent = PromptParsing.containsAny(["summarize", "summary", "report", "inventory", "group"], in: prompt)
        let extensionIntent = PromptParsing.containsAny(["extension", "extensions", "file type", "file types", "kind", "kinds"], in: prompt)
        guard summaryIntent, extensionIntent else {
            return nil
        }

        guard let folderToken = context.pathPolicy.folderCandidate(in: prompt) else {
            return nil
        }

        let folder = try context.pathPolicy.requireReadableFolder(folderToken)
        let id = UUID()
        let stamp = PromptParsing.fileTimestamp(context.dateProvider())
        let output = context.outputRoot
            .appendingPathComponent("file-extension-summary-\(stamp)-\(PromptParsing.shortID(id))")
            .appendingPathExtension("md")
        try context.pathPolicy.ensureAllowedOutput(output)

        let plan = ExecutionPlan(
            title: "Summarize files by extension",
            summary: "List files and write a Markdown summary grouped by extension.",
            steps: [
                PlanStep(
                    id: "list",
                    title: "List files",
                    actionID: "listFiles",
                    arguments: [
                        "folderPath": .string(folder.path),
                        "recursive": .bool(true)
                    ],
                    expectedResult: "Readable files are loaded from \(folder.path)."
                ),
                PlanStep(
                    id: "write",
                    title: "Write Markdown summary",
                    actionID: "writeMarkdownSummary",
                    arguments: [
                        "outputPath": .string(output.path),
                        "groupBy": .string("extension"),
                        "title": .string("File summary by extension")
                    ],
                    expectedResult: "A Markdown summary is written under managed outputs."
                )
            ],
            expectedOutputs: [output.path],
            verifierExpectations: ["Markdown exists, is non-empty, and includes extension counts."],
            riskNotes: ["Writes only to \(context.outputRoot.path)."]
        )

        try actionRegistry.validate(plan: plan, context: context)
        let intent = IntentAnalysis.highConfidence(
            prompt: prompt,
            normalizedIntent: "Summarize files by extension",
            category: .fileWorkflow,
            reasons: [
                "Detected a file summary request.",
                "Detected grouping by extension.",
                "Resolved a readable folder."
            ],
            riskLevel: .medium
        )

        return makeDynamicTask(
            id: id,
            prompt: prompt,
            intentAnalysis: intent,
            executionPlan: plan,
            inputSummary: [
                "Folder: \(folder.path)",
                "Grouping: extension"
            ],
            outputPaths: [output],
            dryRunSummary: dryRunSummary(for: plan),
            safetyWarnings: safetyWarnings(for: plan),
            createdAt: context.dateProvider()
        )
    }

    private func clarificationTaskIfNeeded(for prompt: String) -> PreparedTask? {
        let understanding = promptUnderstanding.analyze(prompt: prompt)
        guard let request = understanding.clarificationRequest else {
            return nil
        }

        return clarificationTask(
            prompt: prompt,
            normalizedIntent: understanding.normalizedIntent ?? "File workflow needs clarification",
            missingSlots: request.missingSlots,
            reasons: understanding.reasons,
            confidence: understanding.confidence,
            riskLevel: .medium,
            recommendedAction: .clarify,
            executionPlan: nil,
            clarificationRequest: request
        )
    }

    private func clarificationTask(
        prompt: String,
        normalizedIntent: String,
        missingSlots: [String],
        reasons: [String],
        confidence: Double,
        riskLevel: IntentRiskLevel,
        recommendedAction: IntentRecommendedAction,
        executionPlan: ExecutionPlan?,
        clarificationRequest: ClarificationRequest? = nil
    ) -> PreparedTask {
        let intent = IntentAnalysis(
            originalPrompt: prompt,
            normalizedIntent: normalizedIntent,
            category: .fileWorkflow,
            confidence: confidence,
            missingSlots: missingSlots,
            riskLevel: riskLevel,
            reasons: reasons,
            recommendedAction: recommendedAction
        )

        let plan = executionPlan ?? ExecutionPlan(
            title: "Clarify file workflow",
            summary: "I need a little more information before this can become an executable plan.",
            steps: [],
            expectedOutputs: [],
            verifierExpectations: [],
            riskNotes: ["Run is disabled until confidence is high and required slots are resolved."]
        )

        let missing = missingSlots.isEmpty ? ["No specific missing fields reported."] : missingSlots
        let dryRunSummary = clarificationRequest.map { request in
            [
                "I understood: \(normalizedIntent)",
                request.message,
                "Options: \(request.options.map(\.label).joined(separator: ", "))"
            ]
        } ?? [
            "I understood: \(normalizedIntent)",
            "Missing: \(missing.joined(separator: ", "))"
        ]

        return PreparedTask(
            recipeName: Self.clarificationRecipeName,
            prompt: prompt,
            inputSummary: ["Prompt: \(prompt)"],
            outputPaths: [],
            dryRunSummary: dryRunSummary,
            safetyWarnings: ["Run is disabled until the plan is high-confidence and fully specified."],
            stageLabels: [],
            metadata: ["missingSlots": PromptParsing.metadataList(missingSlots)],
            createdAt: context.dateProvider(),
            intentAnalysis: intent,
            executionPlan: plan,
            clarificationRequest: clarificationRequest
        )
    }

    private func makeDynamicTask(
        id: UUID = UUID(),
        prompt: String,
        intentAnalysis: IntentAnalysis,
        executionPlan: ExecutionPlan,
        inputSummary: [String],
        outputPaths: [URL],
        dryRunSummary: [String],
        safetyWarnings: [String],
        createdAt: Date
    ) -> PreparedTask {
        PreparedTask(
            id: id,
            recipeName: Self.dynamicRecipeName,
            prompt: prompt,
            inputSummary: inputSummary,
            outputPaths: outputPaths,
            dryRunSummary: dryRunSummary,
            safetyWarnings: safetyWarnings,
            stageLabels: executionPlan.steps.map(\.title) + ["Verify outputs"],
            metadata: [:],
            createdAt: createdAt,
            intentAnalysis: intentAnalysis,
            executionPlan: executionPlan
        )
    }

    private func inputSummary(for plan: ExecutionPlan) -> [String] {
        let folders = Set(plan.steps.compactMap { $0.arguments.string("folderPath") })
        guard !folders.isEmpty else {
            return ["Plan: \(plan.title)"]
        }
        return folders.sorted().map { "Folder: \($0)" }
    }

    private func outputPaths(for plan: ExecutionPlan) -> [URL] {
        var paths: [URL] = []
        for step in plan.steps {
            if let outputPath = step.arguments.string("outputPath") {
                paths.append(URL(fileURLWithPath: outputPath).standardizedFileURL)
            }
            if let outputDirectory = step.arguments.string("outputDirectory") {
                paths.append(URL(fileURLWithPath: outputDirectory, isDirectory: true).standardizedFileURL)
            }
        }
        return paths
    }

    private func dryRunSummary(for plan: ExecutionPlan) -> [String] {
        plan.steps.map { "\($0.title): \($0.expectedResult)" }
    }

    private func safetyWarnings(for plan: ExecutionPlan) -> [String] {
        var warnings = plan.riskNotes
        if plan.steps.contains(where: { $0.actionID == "convertDocxToPdf" }), !context.docConverter.isAvailable {
            warnings.append("LibreOffice is not installed; DOCX conversion will fail unless mock conversion is enabled.")
        }
        warnings.append("Dynamic M3 plan can only execute registered file-workflow actions.")
        return Array(NSOrderedSet(array: warnings)) as? [String] ?? warnings
    }

    private func fileExtensionCandidate(in prompt: String) -> String? {
        if prompt.range(of: #"\.([a-z0-9]{2,8})"#, options: .regularExpression) != nil {
            let regex = try? NSRegularExpression(pattern: #"\.([a-z0-9]{2,8})"#)
            let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
            if
                let match = regex?.firstMatch(in: prompt, range: range),
                let capture = Range(match.range(at: 1), in: prompt)
            {
                return String(prompt[capture]).lowercased()
            }
        }

        let aliases = [
            "pdf": ["pdf", "pdfs"],
            "docx": ["docx", "word docs", "word documents"],
            "jpg": ["jpg", "jpeg", "photos", "images"],
            "png": ["png"],
            "txt": ["txt", "text files"],
            "md": ["markdown", "md"],
            "csv": ["csv"],
            "json": ["json"]
        ]

        for (fileExtension, words) in aliases where words.contains(where: { prompt.contains($0) }) {
            return fileExtension
        }

        return nil
    }

    private func minimumByteSize(in prompt: String) -> Int? {
        let pattern = #"(?i)\b(?:over|above|larger\s+than|bigger\s+than|greater\s+than|more\s+than)\s+([0-9]+(?:\.[0-9]+)?)\s*(kb|mb|gb|bytes?|b)\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
        guard
            let match = regex.firstMatch(in: prompt, range: range),
            let numberRange = Range(match.range(at: 1), in: prompt),
            let unitRange = Range(match.range(at: 2), in: prompt),
            let value = Double(prompt[numberRange])
        else {
            return nil
        }

        let unit = String(prompt[unitRange]).lowercased()
        let multiplier: Double
        switch unit {
        case "gb":
            multiplier = 1_024 * 1_024 * 1_024
        case "mb":
            multiplier = 1_024 * 1_024
        case "kb":
            multiplier = 1_024
        default:
            multiplier = 1
        }
        return Int(value * multiplier)
    }

    private func selectionCount(in prompt: String) -> Int? {
        let patterns = [
            #"(?i)\b(?:top|first|largest|biggest|heaviest)\s+(\d+)\b"#,
            #"(?i)\b(\d+)\s+(?:largest|biggest|heaviest)\b"#
        ]

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
            guard
                let match = regex.firstMatch(in: prompt, range: range),
                let capture = Range(match.range(at: 1), in: prompt)
            else {
                continue
            }
            return Int(prompt[capture])
        }

        return nil
    }

    private func spotifyTrackURI(in prompt: String) -> String? {
        guard let range = prompt.range(of: #"spotify:track:[A-Za-z0-9]+"#, options: .regularExpression) else {
            return nil
        }
        return String(prompt[range])
    }

    private func trackQuery(in prompt: String) -> String? {
        let patterns = [
            #"(?i)\bplay\s+(.+?)\s+(?:on|in)\s+spotify\b"#,
            #"(?i)\blisten\s+to\s+(.+?)\s+(?:on|in)\s+spotify\b"#,
            #"(?i)\bspotify\s+(?:play|start)\s+(.+)$"#
        ]

        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(prompt.startIndex..<prompt.endIndex, in: prompt)
            guard
                let match = regex.firstMatch(in: prompt, range: range),
                let capture = Range(match.range(at: 1), in: prompt)
            else {
                continue
            }
            let query = cleanTrackQuery(String(prompt[capture]))
            if !query.isEmpty && spotifyTrackURI(in: query) == nil {
                return query
            }
        }

        return nil
    }

    private func cleanTrackQuery(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: #"(?i)\b(song|track)\b"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " \n\t\"'.,;!?"))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private func filterDescription(extension fileExtension: String?, minBytes: Int?) -> String {
        var parts: [String] = []
        if let fileExtension {
            parts.append(".\(fileExtension)")
        }
        if let minBytes {
            parts.append("over \(ByteCountFormatter.string(fromByteCount: Int64(minBytes), countStyle: .file))")
        }
        return parts.isEmpty ? "none" : parts.joined(separator: ", ")
    }
}

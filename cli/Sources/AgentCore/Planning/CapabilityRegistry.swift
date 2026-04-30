import Foundation

public struct CapabilityActionDefinition: Equatable {
    public let id: String
    public let domain: String
    public let displayName: String
    public let summary: String
    public let requiredArguments: [String]

    public init(
        id: String,
        domain: String,
        displayName: String,
        summary: String,
        requiredArguments: [String]
    ) {
        self.id = id
        self.domain = domain
        self.displayName = displayName
        self.summary = summary
        self.requiredArguments = requiredArguments
    }
}

public struct CapabilityRegistry: Equatable {
    public let definitions: [CapabilityActionDefinition]

    public init(definitions: [CapabilityActionDefinition] = CapabilityRegistry.defaultDefinitions) {
        self.definitions = definitions
    }

    public static let spotifyDefinitions: [CapabilityActionDefinition] = [
        CapabilityActionDefinition(
            id: "media.spotify.resolveTrack",
            domain: "media.spotify",
            displayName: "Resolve Track",
            summary: "Resolve a track query to a Spotify track URI.",
            requiredArguments: ["query", "uri"]
        ),
        CapabilityActionDefinition(
            id: "media.spotify.openApp",
            domain: "media.spotify",
            displayName: "Open Spotify",
            summary: "Open the Spotify desktop app.",
            requiredArguments: []
        ),
        CapabilityActionDefinition(
            id: "media.spotify.playTrackURI",
            domain: "media.spotify",
            displayName: "Play Track URI",
            summary: "Ask Spotify to play a resolved track URI.",
            requiredArguments: ["uri"]
        ),
        CapabilityActionDefinition(
            id: "media.spotify.searchAndPlayTopResult",
            domain: "media.spotify",
            displayName: "Search and Play",
            summary: "Search inside the Spotify app and play the top local result.",
            requiredArguments: ["query"]
        ),
        CapabilityActionDefinition(
            id: "media.spotify.verifyPlayback",
            domain: "media.spotify",
            displayName: "Verify Playback",
            summary: "Verify Spotify is playing the expected track.",
            requiredArguments: ["trackName"]
        )
    ]

    public static let visualExtractionDefinitions: [CapabilityActionDefinition] = [
        CapabilityActionDefinition(
            id: "spotify.library.openLikedSongs",
            domain: "spotify.library",
            displayName: "Open Liked Songs",
            summary: "Open the Spotify desktop app to the current user's Liked Songs collection.",
            requiredArguments: []
        ),
        CapabilityActionDefinition(
            id: "mac.window.capture",
            domain: "mac.window",
            displayName: "Capture Window",
            summary: "Capture a registered app window into a managed task workspace.",
            requiredArguments: ["ownerName"]
        ),
        CapabilityActionDefinition(
            id: "mac.vision.ocrText",
            domain: "mac.vision",
            displayName: "OCR Text",
            summary: "Use Apple Vision OCR on a managed screenshot.",
            requiredArguments: []
        ),
        CapabilityActionDefinition(
            id: "spotify.library.extractVisibleTracks",
            domain: "spotify.library",
            displayName: "Extract Visible Tracks",
            summary: "Group OCR observations into visible Spotify track rows.",
            requiredArguments: ["requestedCount"]
        ),
        CapabilityActionDefinition(
            id: "file.prepareCSVPreview",
            domain: "file",
            displayName: "Prepare CSV Preview",
            summary: "Prepare a reviewable CSV preview without writing the CSV yet.",
            requiredArguments: ["outputPath"]
        ),
        CapabilityActionDefinition(
            id: "file.writeCSV",
            domain: "file",
            displayName: "Write CSV",
            summary: "Write a previewed CSV under managed outputs after explicit confirmation.",
            requiredArguments: ["outputPath"]
        ),
        CapabilityActionDefinition(
            id: "file.verifyCSV",
            domain: "file",
            displayName: "Verify CSV",
            summary: "Verify CSV schema, row count, and non-empty titles.",
            requiredArguments: ["outputPath", "expectedRows"]
        )
    ]

    public static let defaultDefinitions: [CapabilityActionDefinition] =
        ActionRegistry.fileWorkflowDefinitions.map {
            CapabilityActionDefinition(
                id: $0.id,
                domain: "fileWorkflow",
                displayName: $0.displayName,
                summary: $0.summary,
                requiredArguments: $0.requiredArguments
            )
        } + spotifyDefinitions + visualExtractionDefinitions

    public var actionIDs: [String] {
        definitions.map(\.id)
    }

    public func definition(for id: String) -> CapabilityActionDefinition? {
        definitions.first { $0.id == id }
    }

    public func validate(plan: ExecutionPlan) throws {
        for step in plan.steps {
            guard let definition = definition(for: step.actionID) else {
                throw AgentError.unsupportedPromptWithSuggestion(
                    "Unsupported action `\(step.actionID)`. Registered actions are: \(actionIDs.joined(separator: ", "))."
                )
            }

            for required in definition.requiredArguments where step.arguments[required]?.isNull != false {
                throw AgentError.invalidPrompt("The plan omitted required argument `\(required)` for action `\(step.actionID)`.")
            }
        }
    }
}

import Foundation

public struct MediaPlaybackRecipe: Recipe {
    public let name = PlanningPipeline.mediaRecipeName
    public let descriptor = RecipeDescriptor(
        name: PlanningPipeline.mediaRecipeName,
        displayName: "Media Playback",
        summary: "play verified tracks in registered media apps",
        examples: [
            "play Shoot to Thrill on Spotify",
            "play spotify:track:1234567890 on Spotify"
        ],
        intentKeywords: ["play", "listen", "spotify", "song", "track"],
        missingParameterMessage: "Use a Spotify prompt with a clear track name, like `play Shoot to Thrill on Spotify`."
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
            let trackName = task.metadata["trackName"],
            let trackArtist = task.metadata["trackArtist"]
        else {
            throw AgentError.executionFailed("Prepared media task metadata is missing.")
        }
        let trackURI = task.metadata["trackURI"] ?? ""
        let trackQuery = task.metadata["trackQuery"] ?? trackName
        let usesLocalSearch = trackURI.isEmpty

        emit(TaskEvent(
            kind: usesLocalSearch ? .log : .stageChanged,
            stage: usesLocalSearch ? nil : "Resolve track",
            message: usesLocalSearch
                ? "Using local Spotify search for \(trackQuery)"
                : "Using resolved Spotify track \(trackURI)",
            progress: 0.15
        ))

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Open Spotify",
            message: "Opening Spotify",
            progress: 0.35
        ))
        try context.spotifyAppClient.open()

        emit(TaskEvent(
            kind: .stageChanged,
            stage: usesLocalSearch ? "Search and play" : "Play track",
            message: usesLocalSearch
                ? "Searching Spotify for \(trackQuery)"
                : "Asking Spotify to play \(trackName)",
            progress: 0.60
        ))
        if usesLocalSearch {
            try context.spotifyAppClient.searchAndPlayTopResult(query: trackQuery)
        } else {
            try context.spotifyAppClient.playTrack(uri: trackURI)
        }

        emit(TaskEvent(
            kind: .stageChanged,
            stage: "Verify playback",
            message: "Checking Spotify player state",
            progress: 0.86
        ))
        let playback = try await waitForVerifiedPlayback(
            context: context,
            expectedURI: trackURI,
            expectedName: trackName,
            expectedArtist: trackArtist,
            allowFuzzyQueryMatch: usesLocalSearch,
            emit: emit
        )

        let displayName = playback.artist.isEmpty ? playback.trackName : "\(playback.trackName) by \(playback.artist)"
        emit(TaskEvent(
            kind: .verificationPassed,
            stage: "Verify playback",
            message: "Spotify is playing \(displayName).",
            progress: 1.0
        ))

        return []
    }

    private func waitForVerifiedPlayback(
        context: AgentContext,
        expectedURI: String,
        expectedName: String,
        expectedArtist: String,
        allowFuzzyQueryMatch: Bool,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> SpotifyPlaybackState {
        let maxAttempts = 10
        let intervalNanoseconds: UInt64 = 500_000_000
        var lastError: Error?
        var lastPlayback: SpotifyPlaybackState?

        for attempt in 1...maxAttempts {
            let playback = try context.spotifyAppClient.currentPlayback()
            lastPlayback = playback

            do {
                try verify(
                    playback: playback,
                    expectedURI: expectedURI,
                    expectedName: expectedName,
                    expectedArtist: expectedArtist,
                    allowFuzzyQueryMatch: allowFuzzyQueryMatch
                )
                return playback
            } catch {
                lastError = error
                if attempt < maxAttempts {
                    emit(TaskEvent(
                        kind: .log,
                        stage: "Verify playback",
                        message: "Spotify is still settling; retrying verification (\(attempt)/\(maxAttempts)).",
                        progress: min(0.86 + (Double(attempt) * 0.012), 0.98)
                    ))
                    try await Task.sleep(nanoseconds: intervalNanoseconds)
                }
            }
        }

        if let lastError {
            throw lastError
        }

        throw AgentError.verificationFailed(
            "Spotify playback could not be verified. Last state was \(lastPlayback?.playerState ?? "unknown")."
        )
    }

    private func verify(
        playback: SpotifyPlaybackState,
        expectedURI: String,
        expectedName: String,
        expectedArtist: String,
        allowFuzzyQueryMatch: Bool
    ) throws {
        guard playback.isPlaying else {
            throw AgentError.verificationFailed("Spotify is not playing; state is \(playback.playerState).")
        }

        if !expectedURI.isEmpty, !playback.uri.isEmpty, playback.uri == expectedURI {
            return
        }

        let actualTitle = normalized(playback.trackName)
        let expectedTitle = normalized(expectedName)
        let actualCombined = normalized("\(playback.trackName) \(playback.artist)")
        let titleMatches = actualTitle == expectedTitle
            || (allowFuzzyQueryMatch && queryTokens(expectedTitle).isSubset(of: queryTokens(actualCombined)))

        guard titleMatches else {
            throw AgentError.verificationFailed("Spotify is playing \(playback.trackName), expected \(expectedName).")
        }

        if !expectedArtist.isEmpty {
            guard normalized(playback.artist).contains(normalized(expectedArtist))
                || normalized(expectedArtist).contains(normalized(playback.artist)) else {
                throw AgentError.verificationFailed("Spotify artist is \(playback.artist), expected \(expectedArtist).")
            }
        }
    }

    private func normalized(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func queryTokens(_ value: String) -> Set<String> {
        let ignored: Set<String> = ["a", "an", "the", "song", "track", "spotify", "on", "by"]
        return Set(value
            .split(separator: " ")
            .map(String.init)
            .filter { !ignored.contains($0) }
        )
    }
}

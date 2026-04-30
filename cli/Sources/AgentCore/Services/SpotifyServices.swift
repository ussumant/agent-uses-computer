import Foundation
#if os(macOS)
import AppKit
#endif

public struct SpotifyTrackCandidate: Codable, Equatable {
    public let query: String
    public let name: String
    public let artist: String
    public let album: String
    public let uri: String
    public let externalURL: URL?

    public init(
        query: String,
        name: String,
        artist: String,
        album: String,
        uri: String,
        externalURL: URL? = nil
    ) {
        self.query = query
        self.name = name
        self.artist = artist
        self.album = album
        self.uri = uri
        self.externalURL = externalURL
    }
}

public struct SpotifyPlaybackState: Equatable {
    public let playerState: String
    public let trackName: String
    public let artist: String
    public let album: String
    public let uri: String

    public init(
        playerState: String,
        trackName: String,
        artist: String,
        album: String,
        uri: String
    ) {
        self.playerState = playerState
        self.trackName = trackName
        self.artist = artist
        self.album = album
        self.uri = uri
    }

    public var isPlaying: Bool {
        playerState.caseInsensitiveCompare("playing") == .orderedSame
    }
}

public protocol SpotifyCatalogResolver {
    var isConfigured: Bool { get }
    func resolveTrack(query: String) async throws -> SpotifyTrackCandidate
}

public protocol SpotifyAppClient {
    var isInstalled: Bool { get }
    var scriptingSupported: Bool { get }
    func open() throws
    func playTrack(uri: String) throws
    func searchAndPlayTopResult(query: String) throws
    func currentPlayback() throws -> SpotifyPlaybackState
}

public final class LiveSpotifyCatalogResolver: SpotifyCatalogResolver {
    private let clientID: String?
    private let clientSecret: String?
    private let session: URLSession

    public init(
        clientID: String? = ProcessInfo.processInfo.environment["SPOTIFY_CLIENT_ID"],
        clientSecret: String? = ProcessInfo.processInfo.environment["SPOTIFY_CLIENT_SECRET"],
        session: URLSession = .shared
    ) {
        self.clientID = clientID
        self.clientSecret = clientSecret
        self.session = session
    }

    public var isConfigured: Bool {
        clientID?.isEmpty == false && clientSecret?.isEmpty == false
    }

    public func resolveTrack(query: String) async throws -> SpotifyTrackCandidate {
        guard isConfigured, let clientID, let clientSecret else {
            throw AgentError.missingDependency("SPOTIFY_CLIENT_ID and SPOTIFY_CLIENT_SECRET are required to search Spotify tracks.")
        }

        let token = try await accessToken(clientID: clientID, clientSecret: clientSecret)
        var components = URLComponents(string: "https://api.spotify.com/v1/search")!
        components.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "type", value: "track"),
            URLQueryItem(name: "limit", value: "1")
        ]

        var request = URLRequest(url: components.url!)
        request.addValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data, label: "Spotify search")

        let payload = try JSONDecoder().decode(SpotifySearchResponse.self, from: data)
        guard let track = payload.tracks.items.first else {
            throw AgentError.invalidPrompt("No Spotify track matched `\(query)`.")
        }

        return SpotifyTrackCandidate(
            query: query,
            name: track.name,
            artist: track.artists.map(\.name).joined(separator: ", "),
            album: track.album.name,
            uri: track.uri,
            externalURL: track.external_urls.spotify.flatMap(URL.init(string:))
        )
    }

    private func accessToken(clientID: String, clientSecret: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.addValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let credentials = Data("\(clientID):\(clientSecret)".utf8).base64EncodedString()
        request.addValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data("grant_type=client_credentials".utf8)

        let (data, response) = try await session.data(for: request)
        try validateHTTP(response: response, data: data, label: "Spotify token")

        let payload = try JSONDecoder().decode(SpotifyTokenResponse.self, from: data)
        return payload.access_token
    }

    private func validateHTTP(response: URLResponse, data: Data, label: String) throws {
        guard let http = response as? HTTPURLResponse else {
            throw AgentError.executionFailed("\(label) returned a non-HTTP response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AgentError.executionFailed("\(label) failed with HTTP \(http.statusCode): \(body)")
        }
    }
}

public struct LiveSpotifyAppClient: SpotifyAppClient {
    public init() {}

    public var isInstalled: Bool {
        spotifyAppPath != nil
    }

    public var scriptingSupported: Bool {
        guard let spotifyAppPath else { return false }
        guard let result = try? ProcessRunner.run("/usr/bin/sdef", arguments: [spotifyAppPath]) else {
            return false
        }
        return result.terminationStatus == 0 && result.standardOutput.contains("play track")
    }

    public func open() throws {
        let result = try ProcessRunner.run("/usr/bin/open", arguments: ["-a", "Spotify"])
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("Could not open Spotify: \(result.standardError)")
        }
    }

    public func playTrack(uri: String) throws {
        guard isSafeTrackURI(uri) else {
            throw AgentError.invalidPrompt("Only spotify:track URIs can be played.")
        }

        let script = """
        tell application "Spotify"
            play track "\(uri)"
        end tell
        """
        do {
            _ = try runAppleScript(script)
        } catch {
            throw AgentError.executionFailed("Spotify could not play \(uri): \(error.localizedDescription)")
        }
    }

    public func searchAndPlayTopResult(query: String) throws {
        let cleanedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedQuery.isEmpty else {
            throw AgentError.invalidPrompt("Spotify search needs a track name.")
        }

        // Spotify exposes exact URI playback through AppleScript, but not a first-class
        // search-and-play command. This fixed UI automation is the local fallback.
        let script = """
        tell application "Spotify" to activate
        delay 0.7
        tell application "System Events"
            if not (exists process "Spotify") then error "Spotify process is not available."
            tell process "Spotify"
                set frontmost to true
                delay 0.3
                keystroke "l" using command down
                delay 0.2
                keystroke "a" using command down
                delay 0.1
                keystroke \(appleScriptStringLiteral(cleanedQuery))
                delay 1.1
                key code 36
                delay 0.4
                key code 36
            end tell
        end tell
        """
        do {
            _ = try runAppleScript(script)
        } catch {
            throw AgentError.executionFailed(
                "Spotify local search could not be automated. Click Enable Computer Use in Settings, allow Agent Uses Computer or Xcode in System Settings > Privacy & Security > Accessibility and Automation, then try again. Details: \(error.localizedDescription)"
            )
        }
    }

    public func currentPlayback() throws -> SpotifyPlaybackState {
        let script = """
        tell application "Spotify"
            set currentState to player state as string
            set currentName to ""
            set currentArtist to ""
            set currentAlbum to ""
            set currentURI to ""
            if currentState is "playing" then
                set currentTrack to current track
                set currentName to name of currentTrack
                set currentArtist to artist of currentTrack
                set currentAlbum to album of currentTrack
                set currentURI to id of currentTrack
            end if
            return currentState & linefeed & currentName & linefeed & currentArtist & linefeed & currentAlbum & linefeed & currentURI
        end tell
        """
        let output: String
        do {
            output = try runAppleScript(script)
        } catch {
            throw AgentError.executionFailed("Could not inspect Spotify playback: \(error.localizedDescription)")
        }

        let lines = output
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .newlines)

        return SpotifyPlaybackState(
            playerState: lines.indices.contains(0) ? lines[0] : "unknown",
            trackName: lines.indices.contains(1) ? lines[1] : "",
            artist: lines.indices.contains(2) ? lines[2] : "",
            album: lines.indices.contains(3) ? lines[3] : "",
            uri: lines.indices.contains(4) ? lines[4] : ""
        )
    }

    private var spotifyAppPath: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/Applications/Spotify.app",
            "\(home)/Applications/Spotify.app"
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    private func isSafeTrackURI(_ uri: String) -> Bool {
        uri.range(of: #"^spotify:track:[A-Za-z0-9]+$"#, options: .regularExpression) != nil
    }

    private func appleScriptStringLiteral(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    private func runAppleScript(_ source: String) throws -> String {
        #if os(macOS)
        var errorInfo: NSDictionary?
        guard let script = NSAppleScript(source: source) else {
            throw AgentError.executionFailed("Could not compile AppleScript.")
        }
        let descriptor = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let message = [
                errorInfo[NSAppleScript.errorMessage] as? String,
                errorInfo[NSAppleScript.errorNumber].map { "(\($0))" }
            ]
            .compactMap { $0 }
            .joined(separator: " ")
            throw AgentError.executionFailed(message.isEmpty ? "AppleScript failed." : message)
        }
        return descriptor.stringValue ?? ""
        #else
        throw AgentError.executionFailed("AppleScript is only available on macOS.")
        #endif
    }
}

private struct SpotifyTokenResponse: Decodable {
    let access_token: String
}

private struct SpotifySearchResponse: Decodable {
    let tracks: SpotifyTrackPage
}

private struct SpotifyTrackPage: Decodable {
    let items: [SpotifyTrackObject]
}

private struct SpotifyTrackObject: Decodable {
    let name: String
    let uri: String
    let artists: [SpotifyArtistObject]
    let album: SpotifyAlbumObject
    let external_urls: SpotifyExternalURLs
}

private struct SpotifyArtistObject: Decodable {
    let name: String
}

private struct SpotifyAlbumObject: Decodable {
    let name: String
}

private struct SpotifyExternalURLs: Decodable {
    let spotify: String?
}

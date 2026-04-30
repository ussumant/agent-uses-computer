import Foundation
#if os(macOS)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Vision
#endif

public struct MacWindowInfo: Codable, Equatable {
    public let windowID: UInt32
    public let ownerName: String
    public let title: String
    public let bounds: CGRect

    public init(windowID: UInt32, ownerName: String, title: String, bounds: CGRect) {
        self.windowID = windowID
        self.ownerName = ownerName
        self.title = title
        self.bounds = bounds
    }
}

public struct OCRObservation: Codable, Equatable {
    public let text: String
    public let confidence: Double
    public let boundingBox: CGRect

    public init(text: String, confidence: Double, boundingBox: CGRect) {
        self.text = text
        self.confidence = min(max(confidence, 0.0), 1.0)
        self.boundingBox = boundingBox
    }
}

public struct VisualRowParseResult: Equatable {
    public let rows: [ExtractedTrackRow]
    public let warnings: [String]

    public init(rows: [ExtractedTrackRow], warnings: [String]) {
        self.rows = rows
        self.warnings = warnings
    }
}

public protocol SpotifyLibraryClient {
    var isInstalled: Bool { get }
    func openLikedSongs() throws
}

public protocol WindowLocator {
    func locateWindow(ownerName: String) throws -> MacWindowInfo
}

public protocol ScreenCaptureClient {
    func capture(window: MacWindowInfo, to outputURL: URL) throws -> URL
}

public protocol OCRClient {
    var isAvailable: Bool { get }
    func recognizeText(in imageURL: URL) throws -> [OCRObservation]
}

public struct LiveSpotifyLibraryClient: SpotifyLibraryClient {
    public init() {}

    public var isInstalled: Bool {
        spotifyAppPath != nil
    }

    public func openLikedSongs() throws {
        guard isInstalled else {
            throw AgentError.missingDependency("Spotify is not installed.")
        }

        let openApp = try ProcessRunner.run("/usr/bin/open", arguments: ["-a", "Spotify"])
        guard openApp.terminationStatus == 0 else {
            throw AgentError.executionFailed("Could not open Spotify: \(openApp.standardError)")
        }

        let openCollection = try ProcessRunner.run("/usr/bin/open", arguments: ["spotify:collection:tracks"])
        guard openCollection.terminationStatus == 0 else {
            throw AgentError.executionFailed("Could not open Spotify Liked Songs: \(openCollection.standardError)")
        }
    }

    private var spotifyAppPath: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/Applications/Spotify.app",
            "\(home)/Applications/Spotify.app"
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }
}

public struct LiveWindowLocator: WindowLocator {
    public init() {}

    public func locateWindow(ownerName: String) throws -> MacWindowInfo {
        #if os(macOS)
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            throw AgentError.executionFailed("Could not inspect macOS windows.")
        }

        let matching = windows.compactMap { dictionary -> MacWindowInfo? in
            guard
                let owner = dictionary[kCGWindowOwnerName as String] as? String,
                owner.caseInsensitiveCompare(ownerName) == .orderedSame,
                let number = dictionary[kCGWindowNumber as String] as? NSNumber,
                let boundsDictionary = dictionary[kCGWindowBounds as String] as? [String: Any],
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary),
                bounds.width > 80,
                bounds.height > 80
            else {
                return nil
            }

            let title = dictionary[kCGWindowName as String] as? String ?? owner
            return MacWindowInfo(
                windowID: number.uint32Value,
                ownerName: owner,
                title: title,
                bounds: bounds
            )
        }

        guard let window = matching.max(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) else {
            throw AgentError.executionFailed("Could not find an on-screen \(ownerName) window.")
        }
        return window
        #else
        throw AgentError.executionFailed("Window capture is available on macOS only.")
        #endif
    }
}

public struct LiveScreenCaptureClient: ScreenCaptureClient {
    public init() {}

    public func capture(window: MacWindowInfo, to outputURL: URL) throws -> URL {
        #if os(macOS)
        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }

        guard let image = CGWindowListCreateImage(
            .null,
            [.optionIncludingWindow],
            CGWindowID(window.windowID),
            [.boundsIgnoreFraming, .bestResolution]
        ) else {
            throw AgentError.executionFailed(
                "Could not capture the Spotify window. Click Enable Screen Recording, allow Agent Uses Computer or Xcode in System Settings > Privacy & Security > Screen Recording, then quit and relaunch the app."
            )
        }

        let destinationURL = outputURL as CFURL
        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw AgentError.executionFailed("Could not create screenshot writer for \(outputURL.path).")
        }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw AgentError.executionFailed("Could not write screenshot to \(outputURL.path).")
        }

        guard FileManager.default.fileExists(atPath: outputURL.path) else {
            throw AgentError.executionFailed("Screen capture did not create \(outputURL.path).")
        }

        return outputURL
        #else
        throw AgentError.executionFailed("Window capture is available on macOS only.")
        #endif
    }
}

public struct VisionOCRClient: OCRClient {
    public init() {}

    public var isAvailable: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    public func recognizeText(in imageURL: URL) throws -> [OCRObservation] {
        #if os(macOS)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(url: imageURL, options: [:])
        try handler.perform([request])

        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else {
                return nil
            }
            return OCRObservation(
                text: candidate.string,
                confidence: Double(candidate.confidence),
                boundingBox: observation.boundingBox
            )
        }
        #else
        throw AgentError.missingDependency("Apple Vision OCR is available on macOS only.")
        #endif
    }
}

public struct VisualRowParser {
    public init() {}

    public func parseSpotifyLikedSongs(
        observations: [OCRObservation],
        requestedCount: Int
    ) -> VisualRowParseResult {
        let requestedCount = max(1, requestedCount)
        let meaningful = observations
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .filter { !isChrome(text: $0.text) }

        let grouped = groupByRow(meaningful)
        var rows: [ExtractedTrackRow] = []

        for group in grouped {
            let sorted = group.sorted { lhs, rhs in
                lhs.boundingBox.minX < rhs.boundingBox.minX
            }
            let parts = sorted
                .map { cleanText($0.text) }
                .filter { !$0.isEmpty }

            guard let parsed = parseRowParts(parts) else {
                continue
            }

            let confidence = sorted.isEmpty
                ? 0.0
                : sorted.map(\.confidence).reduce(0.0, +) / Double(sorted.count)
            let rawOCR = parts.joined(separator: " | ")

            rows.append(ExtractedTrackRow(
                index: rows.count + 1,
                title: parsed.title,
                artists: parsed.artists,
                albumOrSource: parsed.albumOrSource,
                confidence: confidence,
                rawOCR: rawOCR
            ))

            if rows.count == requestedCount {
                break
            }
        }

        var warnings: [String] = []
        if rows.count < requestedCount {
            warnings.append("Only \(rows.count) visible row\(rows.count == 1 ? "" : "s") could be extracted. Scroll Spotify and run again to capture more.")
        }
        let lowConfidenceRows = rows.filter { $0.confidence < 0.55 }
        if !lowConfidenceRows.isEmpty {
            warnings.append("\(lowConfidenceRows.count) row\(lowConfidenceRows.count == 1 ? "" : "s") had low OCR confidence. Review the preview before saving.")
        }

        return VisualRowParseResult(rows: rows, warnings: warnings)
    }

    private func groupByRow(_ observations: [OCRObservation]) -> [[OCRObservation]] {
        let sorted = observations.sorted { lhs, rhs in
            if abs(lhs.boundingBox.midY - rhs.boundingBox.midY) > 0.012 {
                return lhs.boundingBox.midY > rhs.boundingBox.midY
            }
            return lhs.boundingBox.minX < rhs.boundingBox.minX
        }

        var groups: [[OCRObservation]] = []
        for observation in sorted {
            if let index = groups.firstIndex(where: { group in
                guard let first = group.first else { return false }
                return abs(first.boundingBox.midY - observation.boundingBox.midY) < 0.024
            }) {
                groups[index].append(observation)
            } else {
                groups.append([observation])
            }
        }
        return groups
    }

    private func parseRowParts(_ parts: [String]) -> (title: String, artists: String, albumOrSource: String)? {
        let filtered = parts.filter { !isChrome(text: $0) }
        guard !filtered.isEmpty else { return nil }

        let expanded = filtered.count == 1 ? splitCombinedRow(filtered[0]) : filtered
        guard let title = expanded.first(where: { isLikelyTitle($0) }) else {
            return nil
        }

        let remainder = expanded.drop(while: { $0 != title }).dropFirst()
        let artists = remainder.first ?? ""
        let album = remainder.dropFirst().first ?? ""

        return (
            title: title,
            artists: artists,
            albumOrSource: album
        )
    }

    private func splitCombinedRow(_ text: String) -> [String] {
        let separators = [" | ", " • ", " — ", " – ", "\t", ","]
        for separator in separators where text.contains(separator) {
            let parts = text
                .components(separatedBy: separator)
                .map(cleanText)
                .filter { !$0.isEmpty }
            if parts.count > 1 {
                return parts
            }
        }
        return [cleanText(text)]
    }

    private func isLikelyTitle(_ text: String) -> Bool {
        let normalized = text.lowercased()
        guard normalized.count > 1 else { return false }
        guard normalized.range(of: #"\d+:\d{2}"#, options: .regularExpression) == nil else { return false }
        return !isChrome(text: text)
    }

    private func isChrome(text: String) -> Bool {
        let normalized = cleanText(text).lowercased()
        let blockedExact: Set<String> = [
            "liked songs",
            "title",
            "album",
            "date added",
            "duration",
            "search",
            "your library",
            "home",
            "premium",
            "install app",
            "what do you want to play?",
            "what do you want to play",
            "create",
            "playlists",
            "recents",
            "running",
            "new run"
        ]
        if blockedExact.contains(normalized) {
            return true
        }
        if normalized.range(of: #"^\d+$"#, options: .regularExpression) != nil {
            return true
        }
        if normalized.range(of: #"^\$ ?\d+"#, options: .regularExpression) != nil {
            return true
        }
        if normalized.hasPrefix("spotify") {
            return true
        }
        if normalized.contains("by you")
            || normalized.contains("by spotify")
            || normalized.contains("playlist")
            || normalized.contains("songs")
            || normalized.contains("switch to video") {
            return true
        }
        return false
    }

    private func cleanText(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

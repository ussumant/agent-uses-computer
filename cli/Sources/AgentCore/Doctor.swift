import Foundation
#if os(macOS)
import ApplicationServices
import CoreGraphics
#endif

public enum DoctorCheckStatus: String, Codable, Equatable {
    case passed
    case warning
    case failed
}

public struct DoctorCheck: Identifiable, Codable, Equatable {
    public let id: String
    public let name: String
    public let status: DoctorCheckStatus
    public let message: String

    public init(id: String, name: String, status: DoctorCheckStatus, message: String) {
        self.id = id
        self.name = name
        self.status = status
        self.message = message
    }
}

public struct DoctorReport: Codable, Equatable {
    public let generatedAt: Date
    public let checks: [DoctorCheck]

    public var hasFailures: Bool {
        checks.contains { $0.status == .failed }
    }

    public var hasWarnings: Bool {
        checks.contains { $0.status == .warning }
    }

    public var summary: String {
        if hasFailures {
            return "Preflight found blockers."
        }
        if hasWarnings {
            return "Preflight has warnings."
        }
        return "Preflight looks ready."
    }

    public init(generatedAt: Date, checks: [DoctorCheck]) {
        self.generatedAt = generatedAt
        self.checks = checks
    }
}

public struct Doctor {
    public typealias NetworkCheck = () async -> Bool

    private let context: AgentContext
    private let networkCheck: NetworkCheck

    public init(
        context: AgentContext,
        networkCheck: @escaping NetworkCheck = Doctor.defaultNetworkCheck
    ) {
        self.context = context
        self.networkCheck = networkCheck
    }

    public func run() async -> DoctorReport {
        var checks: [DoctorCheck] = []

        checks.append(outputFolderCheck())
        checks.append(executableCheck(path: "/usr/bin/zip", name: "zip"))
        checks.append(executableCheck(path: "/usr/bin/unzip", name: "unzip"))

        let networkReady = await networkCheck()
        checks.append(DoctorCheck(
            id: "network",
            name: "Hacker News network",
            status: networkReady ? .passed : .failed,
            message: networkReady
                ? "Network check passed for the Hacker News recipe."
                : "Network check failed; Hacker News may not run."
        ))

        checks.append(DoctorCheck(
            id: "doc-converter",
            name: "DOCX to PDF converter",
            status: context.docConverter.isAvailable ? .passed : .warning,
            message: context.docConverter.isAvailable
                ? "\(context.docConverter.modeDescription) is available."
                : "LibreOffice is missing. Install it or launch with AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1 for demo mode."
        ))

        checks.append(DoctorCheck(
            id: "spotify-app",
            name: "Spotify app",
            status: context.spotifyAppClient.isInstalled ? .passed : .warning,
            message: context.spotifyAppClient.isInstalled
                ? "Spotify is installed."
                : "Spotify is missing; media playback prompts cannot run."
        ))

        checks.append(DoctorCheck(
            id: "spotify-scripting",
            name: "Spotify playback scripting",
            status: context.spotifyAppClient.scriptingSupported ? .passed : .warning,
            message: context.spotifyAppClient.scriptingSupported
                ? "Spotify exposes AppleScript playback commands."
                : "Spotify playback scripting was not detected; Automation permission may also be requested on first run."
        ))

        checks.append(DoctorCheck(
            id: "apple-events",
            name: "Apple Events purpose string",
            status: .passed,
            message: "The app declares why it sends Apple Events. macOS may still ask for Automation permission on first Spotify control."
        ))

        checks.append(DoctorCheck(
            id: "spotify-credentials",
            name: "Spotify exact catalog search",
            status: context.spotifyCatalogResolver.isConfigured ? .passed : .warning,
            message: context.spotifyCatalogResolver.isConfigured
                ? "SPOTIFY_CLIENT_ID and SPOTIFY_CLIENT_SECRET are configured for exact URI resolution."
                : "Spotify credentials are optional. Without them, track-name prompts use local Spotify search and verification."
        ))

        checks.append(DoctorCheck(
            id: "spotify-ui-automation",
            name: "Spotify local search permission",
            status: Doctor.accessibilityTrusted ? .passed : .warning,
            message: Doctor.accessibilityTrusted
                ? "Accessibility permission is available for local Spotify search."
                : "Local Spotify search may ask for Accessibility permission on first run."
        ))

        checks.append(DoctorCheck(
            id: "spotify-library",
            name: "Spotify library extraction",
            status: context.spotifyLibraryClient.isInstalled ? .passed : .warning,
            message: context.spotifyLibraryClient.isInstalled
                ? "Spotify desktop app is available for Liked Songs extraction."
                : "Spotify desktop app is required for Liked Songs CSV extraction."
        ))

        checks.append(DoctorCheck(
            id: "screen-recording",
            name: "Screen Recording permission",
            status: Doctor.screenCaptureTrusted ? .passed : .warning,
            message: Doctor.screenCaptureTrusted
                ? "Screen Recording permission is available for window capture."
                : "Spotify window capture may ask for Screen Recording permission on first run."
        ))

        checks.append(DoctorCheck(
            id: "vision-ocr",
            name: "Apple Vision OCR",
            status: context.ocrClient.isAvailable ? .passed : .failed,
            message: context.ocrClient.isAvailable
                ? "Apple Vision OCR is available."
                : "Apple Vision OCR is unavailable on this machine."
        ))

        return DoctorReport(generatedAt: context.dateProvider(), checks: checks)
    }

    private static var accessibilityTrusted: Bool {
        #if os(macOS)
        AXIsProcessTrusted()
        #else
        false
        #endif
    }

    private static var screenCaptureTrusted: Bool {
        #if os(macOS)
        CGPreflightScreenCaptureAccess()
        #else
        false
        #endif
    }

    private func outputFolderCheck() -> DoctorCheck {
        do {
            try context.ensureManagedDirectories()
            let probe = context.outputRoot.appendingPathComponent(".doctor-write-test")
            try Data("ok".utf8).write(to: probe, options: .atomic)
            try? FileManager.default.removeItem(at: probe)
            return DoctorCheck(
                id: "output-folder",
                name: "Managed outputs",
                status: .passed,
                message: "Can write to \(context.outputRoot.path)."
            )
        } catch {
            return DoctorCheck(
                id: "output-folder",
                name: "Managed outputs",
                status: .failed,
                message: "Cannot write to \(context.outputRoot.path): \(error.localizedDescription)"
            )
        }
    }

    private func executableCheck(path: String, name: String) -> DoctorCheck {
        let exists = FileManager.default.isExecutableFile(atPath: path)
        return DoctorCheck(
            id: name,
            name: name,
            status: exists ? .passed : .failed,
            message: exists ? "\(path) is available." : "\(path) is missing."
        )
    }

    public static func defaultNetworkCheck() async -> Bool {
        guard let url = URL(string: "https://news.ycombinator.com") else {
            return false
        }

        do {
            let (_, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse else {
                return false
            }
            return (200..<400).contains(http.statusCode)
        } catch {
            return false
        }
    }
}

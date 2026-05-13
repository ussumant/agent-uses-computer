import Foundation
#if os(macOS)
import ApplicationServices
import Contacts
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

    public func run(includeAdvanced: Bool = false) async -> DoctorReport {
        var checks: [DoctorCheck] = []

        checks.append(outputFolderCheck())
        checks.append(readableWhitelistCheck())
        checks.append(executableCheck(path: "/usr/bin/zip", name: "zip"))
        checks.append(executableCheck(path: "/usr/bin/unzip", name: "unzip"))

        let networkReady = await networkCheck()
        checks.append(DoctorCheck(
            id: "network",
            name: "Hacker News network",
            status: networkReady ? .passed : .failed,
            message: networkReady
                ? "Network check passed."
                : "Network check failed; Hacker News may not run."
        ))

        checks.append(DoctorCheck(
            id: "doc-converter",
            name: "DOCX to PDF converter",
            status: context.docConverter.isAvailable ? .passed : .warning,
            message: context.docConverter.isAvailable
                ? docConverterMessage()
                : "LibreOffice is missing. Install it or launch with AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1 for demo mode."
        ))

        if includeAdvanced {
            checks.append(contentsOf: advancedCapabilityChecks())
        }

        return DoctorReport(generatedAt: context.dateProvider(), checks: checks)
    }

    private func docConverterMessage() -> String {
        if context.docConverter.modeDescription.localizedCaseInsensitiveContains("mock") {
            return "Documented mock PDF converter is available. LibreOffice is not required for the assignment demo, but outputs are demo PDFs."
        }
        return "\(context.docConverter.modeDescription) is available."
    }

    private func advancedCapabilityChecks() -> [DoctorCheck] {
        var checks: [DoctorCheck] = []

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
            message: "The app declares why it sends Apple Events. macOS may still ask for Automation permission the first time auc controls Mail, Messages, or another app."
        ))

        checks.append(DoctorCheck(
            id: "spotify-credentials",
            name: "Spotify exact catalog search",
            status: context.spotifyCatalogResolver.isConfigured ? .passed : .warning,
            message: context.spotifyCatalogResolver.isConfigured
                ? "SPOTIFY_CLIENT_ID and SPOTIFY_CLIENT_SECRET are configured for exact URI resolution."
                : "Spotify credentials are optional. Without them, track-name prompts use local Spotify search and verification."
        ))

        let accessibilityTrusted = context.permissionChecker.accessibilityTrusted
        checks.append(DoctorCheck(
            id: "spotify-ui-automation",
            name: "Spotify local search permission",
            status: accessibilityTrusted ? .passed : .warning,
            message: accessibilityTrusted
                ? "Accessibility permission is available for local Spotify search."
                : "Local Spotify search needs Computer Use permission through Accessibility before it can send fixed keystrokes to Spotify. Click Enable Computer Use, then allow auc or Xcode depending on how you launched it."
        ))

        checks.append(DoctorCheck(
            id: "spotify-library",
            name: "Spotify library extraction",
            status: context.spotifyLibraryClient.isInstalled ? .passed : .warning,
            message: context.spotifyLibraryClient.isInstalled
                ? "Spotify desktop app is available for Liked Songs extraction."
                : "Spotify desktop app is required for Liked Songs CSV extraction."
        ))

        let screenCaptureTrusted = context.permissionChecker.screenCaptureTrusted
        let screenCaptureProbe = screenCaptureTrusted
            ? context.screenCapturePermissionProbe.probe(workspaceRoot: context.workspaceRoot)
            : ScreenCaptureProbeResult(
                status: .notGranted,
                message: "Screen Recording is not granted yet. Click Enable Screen Recording so macOS can add this app to the Screen Recording list."
            )
        checks.append(DoctorCheck(
            id: "screen-recording",
            name: "Screen Recording permission",
            status: screenCaptureProbe.passed ? .passed : .warning,
            message: screenCaptureProbe.passed
                ? "\(screenCaptureProbe.message)\(screenCaptureProbe.evidencePath.map { " Probe: \($0.path)." } ?? "")"
                : screenCaptureProbe.message
        ))

        let contactsTrusted = context.permissionChecker.contactsTrusted
        checks.append(DoctorCheck(
            id: "contacts",
            name: "Contacts permission",
            status: contactsTrusted ? .passed : .warning,
            message: contactsTrusted
                ? "Contacts access is available for recipient lookup."
                : "Contacts access is optional, but needed to resolve names to phone numbers or email addresses. You can still type exact recipients."
        ))

        checks.append(DoctorCheck(
            id: "vision-ocr",
            name: "Apple Vision OCR",
            status: context.ocrClient.isAvailable ? .passed : .failed,
            message: context.ocrClient.isAvailable
                ? "Apple Vision OCR is available."
                : "Apple Vision OCR is unavailable on this machine."
        ))

        let codexStatus = UnderstandingCLIProbe.detect(.codex)
        checks.append(understandingEngineCheck(status: codexStatus))

        let claudeStatus = UnderstandingCLIProbe.detect(.claude)
        checks.append(understandingEngineCheck(status: claudeStatus))

        let selected = context.understandingConnector.selectedEngine?.serviceLabel ?? "Vision-only fallback"
        checks.append(DoctorCheck(
            id: "understanding-mode",
            name: "Screenshot understanding mode",
            status: context.understandingConnector.isAvailable ? .passed : .warning,
            message: "\(context.understandingConnector.modeDescription). Selected engine: \(selected)."
        ))

        return checks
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

    private func readableWhitelistCheck() -> DoctorCheck {
        let roots = context.allowedReadRoots
        guard !roots.isEmpty else {
            return DoctorCheck(
                id: "readable-whitelist",
                name: "Readable input whitelist",
                status: .warning,
                message: "No readable input folders are configured. Add folders in Settings > Safety Whitelist before running file workflows."
            )
        }

        let readableCount = roots.filter { FileManager.default.isReadableFile(atPath: $0.path) }.count
        return DoctorCheck(
            id: "readable-whitelist",
            name: "Readable input whitelist",
            status: readableCount > 0 ? .passed : .warning,
            message: readableCount > 0
                ? "\(readableCount) allowed input folder(s) are readable."
                : "Allowed input folders are configured, but none are currently readable."
        )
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

    private func understandingEngineCheck(status: UnderstandingCLIStatus) -> DoctorCheck {
        let id = "understanding-\(status.kind.rawValue)"
        let name = "\(status.kind.serviceLabel) understanding"
        if let path = status.path, status.isAuthenticated {
            let version = status.version.isEmpty ? "" : " Version: \(status.version)."
            return DoctorCheck(
                id: id,
                name: name,
                status: .passed,
                message: "\(path) is installed and local auth was found.\(version)"
            )
        }
        if let path = status.path {
            return DoctorCheck(
                id: id,
                name: name,
                status: .warning,
                message: "\(path) is installed, but local auth was not detected. Visual extraction will fall back if this CLI cannot run."
            )
        }
        return DoctorCheck(
            id: id,
            name: name,
            status: .warning,
            message: "\(status.kind.serviceLabel) is not installed. Install with `\(status.kind.installCommand)` to use it for screenshot understanding."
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

import Foundation
#if os(macOS)
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#endif

public enum ScreenCaptureProbeStatus: String, Codable, Equatable, Sendable {
    case passed
    case notGranted
    case failed
    case unavailable
}

public struct ScreenCaptureProbeResult: Codable, Equatable, Sendable {
    public let status: ScreenCaptureProbeStatus
    public let message: String
    public let evidencePath: URL?

    public init(status: ScreenCaptureProbeStatus, message: String, evidencePath: URL? = nil) {
        self.status = status
        self.message = message
        self.evidencePath = evidencePath
    }

    public var passed: Bool {
        status == .passed
    }
}

public protocol ScreenCapturePermissionProbe: Sendable {
    func probe(workspaceRoot: URL) -> ScreenCaptureProbeResult
}

public struct StaticScreenCapturePermissionProbe: ScreenCapturePermissionProbe {
    private let result: ScreenCaptureProbeResult

    public init(result: ScreenCaptureProbeResult = ScreenCaptureProbeResult(
        status: .passed,
        message: "Screen capture probe was skipped in this test context."
    )) {
        self.result = result
    }

    public func probe(workspaceRoot: URL) -> ScreenCaptureProbeResult {
        result
    }
}

public struct LiveScreenCapturePermissionProbe: ScreenCapturePermissionProbe {
    public init() {}

    public func probe(workspaceRoot: URL) -> ScreenCaptureProbeResult {
        #if os(macOS)
        guard CGPreflightScreenCaptureAccess() else {
            return ScreenCaptureProbeResult(
                status: .notGranted,
                message: "Screen Recording is not granted yet. Click Enable Screen Recording, allow Agent Uses Computer or Xcode, then quit/reopen and recheck."
            )
        }

        let probeDirectory = workspaceRoot
            .appendingPathComponent("permission-probes", isDirectory: true)
        let outputURL = probeDirectory.appendingPathComponent("screen-recording-probe.png")

        do {
            try FileManager.default.createDirectory(
                at: probeDirectory,
                withIntermediateDirectories: true
            )
            try? FileManager.default.removeItem(at: outputURL)

            guard let image = CGWindowListCreateImage(
                CGRect(x: 0, y: 0, width: 96, height: 96),
                .optionOnScreenOnly,
                kCGNullWindowID,
                [.bestResolution]
            ) else {
                return ScreenCaptureProbeResult(
                    status: .failed,
                    message: "macOS says Screen Recording is granted, but an actual capture returned no image. Toggle the app in Screen Recording, then quit/reopen."
                )
            }

            guard let destination = CGImageDestinationCreateWithURL(
                outputURL as CFURL,
                UTType.png.identifier as CFString,
                1,
                nil
            ) else {
                return ScreenCaptureProbeResult(
                    status: .failed,
                    message: "Could not create a probe screenshot writer at \(outputURL.path)."
                )
            }

            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else {
                return ScreenCaptureProbeResult(
                    status: .failed,
                    message: "Could not write the probe screenshot to \(outputURL.path)."
                )
            }

            let attributes = try FileManager.default.attributesOfItem(atPath: outputURL.path)
            let size = attributes[.size] as? NSNumber
            guard (size?.intValue ?? 0) > 0 else {
                return ScreenCaptureProbeResult(
                    status: .failed,
                    message: "The probe screenshot was empty. Toggle Screen Recording permission, then quit/reopen."
                )
            }

            return ScreenCaptureProbeResult(
                status: .passed,
                message: "Screen Recording is granted and a real probe screenshot was written.",
                evidencePath: outputURL
            )
        } catch {
            return ScreenCaptureProbeResult(
                status: .failed,
                message: "Screen Recording probe failed: \(error.localizedDescription)"
            )
        }
        #else
        return ScreenCaptureProbeResult(
            status: .unavailable,
            message: "Screen Recording is available on macOS only."
        )
        #endif
    }
}

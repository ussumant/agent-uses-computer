import Foundation

public protocol DocConverter {
    var modeDescription: String { get }
    var isAvailable: Bool { get }

    func convertDocxToPdf(input: URL, outputDirectory: URL) throws -> URL
}

public struct LibreOfficeDocConverter: DocConverter {
    public let modeDescription = "LibreOffice soffice"

    public init() {}

    public var isAvailable: Bool {
        executablePath() != nil
    }

    public func convertDocxToPdf(input: URL, outputDirectory: URL) throws -> URL {
        guard let soffice = executablePath() else {
            throw AgentError.missingDependency(
                "LibreOffice is required for .docx to .pdf conversion. Install it with `brew install --cask libreoffice`, or set AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1 for a demo-only mock."
            )
        }

        let result = try ProcessRunner.run(
            soffice,
            arguments: [
                "--headless",
                "--convert-to",
                "pdf",
                "--outdir",
                outputDirectory.path,
                input.path
            ]
        )

        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed(
                "LibreOffice failed converting \(input.lastPathComponent): \(result.standardError.isEmpty ? result.standardOutput : result.standardError)"
            )
        }

        return outputDirectory
            .appendingPathComponent(input.deletingPathExtension().lastPathComponent)
            .appendingPathExtension("pdf")
    }

    private func executablePath() -> String? {
        let candidates = [
            "/opt/homebrew/bin/soffice",
            "/usr/local/bin/soffice",
            "/Applications/LibreOffice.app/Contents/MacOS/soffice"
        ]

        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }
}

public struct MockDocConverter: DocConverter {
    public let modeDescription = "mock PDF converter"
    public let isAvailable = true

    public init() {}

    public func convertDocxToPdf(input: URL, outputDirectory: URL) throws -> URL {
        let output = outputDirectory
            .appendingPathComponent(input.deletingPathExtension().lastPathComponent)
            .appendingPathExtension("pdf")
        let pdf = """
        %PDF-1.4
        1 0 obj
        << /Type /Catalog >>
        endobj
        trailer
        << /Root 1 0 R >>
        %%EOF
        """
        try pdf.data(using: .utf8)?.write(to: output, options: .atomic)
        return output
    }
}

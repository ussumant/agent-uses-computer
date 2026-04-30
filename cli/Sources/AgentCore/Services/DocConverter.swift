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
        let pdf = makePreviewReadablePDF(sourceName: input.lastPathComponent)
        try Data(pdf.utf8).write(to: output, options: .atomic)
        return output
    }

    private func makePreviewReadablePDF(sourceName: String) -> String {
        let safeName = escapePDFText(sourceName)
        let content = """
        BT
        /F1 18 Tf
        72 720 Td
        (Mock DOCX to PDF conversion) Tj
        /F1 12 Tf
        0 -32 Td
        (Source: \(safeName)) Tj
        0 -22 Td
        (LibreOffice was unavailable, so Agent Uses Computer generated this assignment demo PDF.) Tj
        ET
        """

        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Length \(Data(content.utf8).count) >>\nstream\n\(content)\nendstream"
        ]

        var pdf = "%PDF-1.4\n"
        var offsets = [0]
        for (index, object) in objects.enumerated() {
            offsets.append(Data(pdf.utf8).count)
            pdf += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }

        let xrefOffset = Data(pdf.utf8).count
        pdf += "xref\n"
        pdf += "0 \(objects.count + 1)\n"
        pdf += "0000000000 65535 f \n"
        for offset in offsets.dropFirst() {
            pdf += String(format: "%010d 00000 n \n", offset)
        }
        pdf += """
        trailer
        << /Size \(objects.count + 1) /Root 1 0 R >>
        startxref
        \(xrefOffset)
        %%EOF
        """
        return pdf
    }

    private func escapePDFText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "(", with: "\\(")
            .replacingOccurrences(of: ")", with: "\\)")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
    }
}

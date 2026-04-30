import Foundation

public struct CSVWriter {
    public init() {}

    public func write(preview: ExtractionPreview, context: AgentContext) throws -> URL {
        try context.pathPolicy.ensureAllowedOutput(preview.proposedOutputPath)
        try FileManager.default.createDirectory(
            at: preview.proposedOutputPath.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        var lines = [
            ["index", "title", "artists", "album_or_source", "confidence", "raw_ocr"]
        ]
        lines.append(contentsOf: preview.rows.map { row in
            [
                String(row.index),
                row.title,
                row.artists,
                row.albumOrSource,
                String(format: "%.2f", row.confidence),
                row.rawOCR
            ]
        })

        let payload = lines
            .map { fields in fields.map(escape).joined(separator: ",") }
            .joined(separator: "\n") + "\n"
        try payload.write(to: preview.proposedOutputPath, atomically: true, encoding: .utf8)

        try verifyCSV(at: preview.proposedOutputPath, expectedRowCount: preview.rows.count)
        return preview.proposedOutputPath
    }

    public func verifyCSV(at url: URL, expectedRowCount: Int) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AgentError.verificationFailed("CSV was not written: \(url.path)")
        }

        let data = try Data(contentsOf: url)
        guard !data.isEmpty else {
            throw AgentError.verificationFailed("CSV is empty: \(url.path)")
        }

        let text = String(data: data, encoding: .utf8) ?? ""
        let rows = parseCSV(text)
        guard let header = rows.first else {
            throw AgentError.verificationFailed("CSV is missing a header row.")
        }
        guard header == ["index", "title", "artists", "album_or_source", "confidence", "raw_ocr"] else {
            throw AgentError.verificationFailed("CSV header did not match the expected visible-core schema.")
        }

        let dataRows = Array(rows.dropFirst())
        guard dataRows.count == expectedRowCount else {
            throw AgentError.verificationFailed("CSV row count was \(dataRows.count), expected \(expectedRowCount).")
        }

        for row in dataRows {
            guard row.indices.contains(1), !row[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw AgentError.verificationFailed("CSV contains a row with an empty title.")
            }
        }
    }

    private func escape(_ value: String) -> String {
        let needsQuoting = value.contains(",")
            || value.contains("\"")
            || value.contains("\n")
            || value.contains("\r")
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        return needsQuoting ? "\"\(escaped)\"" : escaped
    }

    private func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var isQuoted = false
        var index = text.startIndex

        while index < text.endIndex {
            let character = text[index]

            if isQuoted {
                if character == "\"" {
                    let next = text.index(after: index)
                    if next < text.endIndex, text[next] == "\"" {
                        field.append("\"")
                        index = next
                    } else {
                        isQuoted = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    isQuoted = true
                case ",":
                    row.append(field)
                    field = ""
                case "\n":
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                case "\r":
                    break
                default:
                    field.append(character)
                }
            }

            index = text.index(after: index)
        }

        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }

        return rows.filter { !$0.allSatisfy(\.isEmpty) }
    }
}

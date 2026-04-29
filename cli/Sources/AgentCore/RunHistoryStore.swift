import Foundation

public final class RunHistoryStore {
    private let fileURL: URL

    public init(outputRoot: URL) {
        self.fileURL = outputRoot.appendingPathComponent("run-history.jsonl")
    }

    public func load(limit: Int = 10) -> [TaskRunSummary] {
        guard
            let contents = try? String(contentsOf: fileURL, encoding: .utf8),
            !contents.isEmpty
        else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let summaries = contents
            .split(separator: "\n")
            .compactMap { line in
                try? decoder.decode(TaskRunSummary.self, from: Data(line.utf8))
            }
            .suffix(limit)
            .reversed()
        return Array(summaries)
    }

    public func append(_ summary: TaskRunSummary) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(summary)
        var line = data
        line.append(10)

        if FileManager.default.fileExists(atPath: fileURL.path) {
            let handle = try FileHandle(forWritingTo: fileURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } else {
            try line.write(to: fileURL, options: .atomic)
        }
    }
}

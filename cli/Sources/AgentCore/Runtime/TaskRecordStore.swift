import Foundation

public actor TaskRecordStore {
    private let fileURL: URL
    private var cache: [TaskRecord]?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func live(context: AgentContext) -> TaskRecordStore {
        TaskRecordStore(fileURL: context.workspaceRoot.deletingLastPathComponent().appendingPathComponent("task-records.json"))
    }

    public func load() throws -> [TaskRecord] {
        if let cache {
            return cache.sortedForDisplay
        }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            cache = []
            return []
        }
        let data = try Data(contentsOf: fileURL)
        let records = try Self.decoder.decode([TaskRecord].self, from: data)
        cache = records
        return records.sortedForDisplay
    }

    public func upsert(_ record: TaskRecord) throws {
        var records = try load()
        if let index = records.firstIndex(where: { $0.id == record.id }) {
            records[index] = record
        } else {
            records.append(record)
        }
        try save(records)
    }

    public func update(_ id: UUID, mutate: (inout TaskRecord) -> Void) throws {
        var records = try load()
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        mutate(&records[index])
        try save(records)
    }

    public func record(id: UUID) throws -> TaskRecord? {
        try load().first { $0.id == id }
    }

    public func mostRecentContextItem(where predicate: (RecentContextItem) -> Bool) throws -> RecentContextItem? {
        try load()
            .flatMap(\.contextItems)
            .first(where: predicate)
    }

    private func save(_ records: [TaskRecord]) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try Self.encoder.encode(records.sortedForDisplay)
        try data.write(to: fileURL, options: [.atomic])
        cache = records
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

private extension Array where Element == TaskRecord {
    var sortedForDisplay: [TaskRecord] {
        sorted {
            ($0.completedAt ?? $0.startedAt ?? $0.createdAt) > ($1.completedAt ?? $1.startedAt ?? $1.createdAt)
        }
    }
}

import Foundation

public enum RecentContextKind: String, Codable, Equatable {
    case file
    case folder
    case extractedText
    case queryResult
    case records
    case artifact
    case recipient
    case browserObservation

    var canBecomeActiveContext: Bool {
        switch self {
        case .file, .folder, .artifact, .recipient, .browserObservation:
            return true
        case .extractedText, .queryResult, .records:
            return false
        }
    }
}

public struct RecentContextItem: Identifiable, Codable, Equatable {
    public let id: String
    public let kind: RecentContextKind
    public let label: String
    public let value: String
    public let path: String?
    public let source: String
    public let createdAt: Date
    public let confidence: Double
    public let supportedActions: [String]
    public let isActive: Bool

    public init(
        id: String = UUID().uuidString,
        kind: RecentContextKind,
        label: String,
        value: String,
        path: String? = nil,
        source: String,
        createdAt: Date = Date(),
        confidence: Double = 1.0,
        supportedActions: [String] = [],
        isActive: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.label = label
        self.value = value
        self.path = path
        self.source = source
        self.createdAt = createdAt
        self.confidence = min(max(confidence, 0), 1)
        self.supportedActions = supportedActions
        self.isActive = isActive
    }

    enum CodingKeys: String, CodingKey {
        case id
        case kind
        case label
        case value
        case path
        case source
        case createdAt
        case confidence
        case supportedActions
        case isActive
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.kind = try container.decode(RecentContextKind.self, forKey: .kind)
        self.label = try container.decodeIfPresent(String.self, forKey: .label) ?? kind.rawValue
        self.value = try container.decodeIfPresent(String.self, forKey: .value) ?? ""
        self.path = try container.decodeIfPresent(String.self, forKey: .path)
        self.source = try container.decodeIfPresent(String.self, forKey: .source) ?? ""
        self.createdAt = Self.decodeDate(from: container) ?? Date()
        self.confidence = min(max(try container.decodeIfPresent(Double.self, forKey: .confidence) ?? 1.0, 0), 1)
        self.supportedActions = try container.decodeIfPresent([String].self, forKey: .supportedActions) ?? []
        self.isActive = try container.decodeIfPresent(Bool.self, forKey: .isActive) ?? false
    }

    public func withActive(_ isActive: Bool) -> RecentContextItem {
        RecentContextItem(
            id: id,
            kind: kind,
            label: label,
            value: value,
            path: path,
            source: source,
            createdAt: createdAt,
            confidence: confidence,
            supportedActions: supportedActions,
            isActive: isActive
        )
    }

    private static func decodeDate(from container: KeyedDecodingContainer<CodingKeys>) -> Date? {
        if let date = try? container.decode(Date.self, forKey: .createdAt) {
            return date
        }
        if let seconds = try? container.decode(Double.self, forKey: .createdAt) {
            return Date(timeIntervalSinceReferenceDate: seconds)
        }
        if let string = try? container.decode(String.self, forKey: .createdAt) {
            if let date = ISO8601DateFormatter().date(from: string) {
                return date
            }
        }
        return nil
    }
}

public final class RecentContextStore {
    private var items: [RecentContextItem] = []
    private var activeItemID: String?
    private let maxItems: Int

    public init(maxItems: Int = 24) {
        self.maxItems = maxItems
    }

    public func snapshot(limit: Int = 12) -> [RecentContextItem] {
        let active = activeItem
        var snapshot: [RecentContextItem] = []
        var seen = Set<String>()
        if let active {
            snapshot.append(active.withActive(true))
            seen.insert(active.id)
        }
        for item in items where snapshot.count < limit {
            guard !seen.contains(item.id) else { continue }
            snapshot.append(item.withActive(false))
            seen.insert(item.id)
        }
        return snapshot
    }

    public var activeItem: RecentContextItem? {
        guard let activeItemID else { return nil }
        return items.first { $0.id == activeItemID }
    }

    public func remember(_ item: RecentContextItem, promoteToActive: Bool = false) {
        let wasActive = activeItemID == item.id
        items.removeAll { existing in
            existing.id == item.id || (!item.value.isEmpty && existing.value == item.value && existing.kind == item.kind)
        }
        items.insert(item.withActive(false), at: 0)
        if (promoteToActive || item.isActive || wasActive), item.kind.canBecomeActiveContext {
            activeItemID = item.id
        }
        if items.count > maxItems {
            items = Array(items.prefix(maxItems))
        }
        if let activeItemID, !items.contains(where: { $0.id == activeItemID }) {
            self.activeItemID = nil
        }
    }

    public func activateItem(matching text: String) {
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return }
        if let item = items.first(where: { item in
            guard item.kind.canBecomeActiveContext else { return false }
            return needle.contains(item.id.lowercased())
                || needle.contains(item.label.lowercased())
                || needle.contains(item.value.lowercased())
                || item.path.map { needle.contains($0.lowercased()) } == true
        }) {
            activeItemID = item.id
        }
    }

    public func clearActive() {
        activeItemID = nil
    }

    public func clear() {
        items.removeAll()
        activeItemID = nil
    }

    public func ingest(summary: TaskRunSummary) {
        guard summary.succeeded else { return }
        let timestamp = summary.finishedAt
        let shouldPromote = summaryShouldPromoteActiveContext(summary)
        for item in summary.contextItems {
            remember(item, promoteToActive: shouldPromote || item.source.localizedCaseInsensitiveContains("opened by auc"))
        }
        for artifact in summary.primaryArtifactPaths {
            remember(item(for: artifact, source: summary.prompt, createdAt: timestamp), promoteToActive: shouldPromote)
        }
        for output in summary.plannedOutputs where FileManager.default.fileExists(atPath: output.path) {
            remember(item(for: output, source: summary.prompt, createdAt: timestamp), promoteToActive: shouldPromote)
        }
    }

    private func summaryShouldPromoteActiveContext(_ summary: TaskRunSummary) -> Bool {
        let prompt = summary.prompt.lowercased()
        if summary.contextItems.contains(where: { $0.source.localizedCaseInsensitiveContains("opened by auc") }) {
            return true
        }
        let answerOnly = prompt.contains("what") || prompt.contains("which") || prompt.contains("tell me") || prompt.contains("latest")
        if answerOnly {
            return false
        }
        if !summary.primaryArtifactPaths.isEmpty,
           ["convert", "save", "export", "download"].contains(where: { prompt.contains($0) }) {
            return true
        }
        let explicitOpen = ["open", "show", "reveal", "select"].contains { prompt.contains($0) }
        return explicitOpen
    }

    private func item(for url: URL, source: String, createdAt: Date) -> RecentContextItem {
        let standardized = url.standardizedFileURL
        let path = standardized.path
        let ext = standardized.pathExtension.lowercased()
        let kind: RecentContextKind
        let actions: [String]
        switch ext {
        case "pdf", "docx":
            kind = .file
            actions = ["open", "summarize", "query", "send"]
        case "txt":
            kind = .extractedText
            actions = ["summarize", "query", "send"]
        case "json":
            let name = standardized.lastPathComponent.lowercased()
            if name.contains("record") || name.contains("transaction") || name.contains("table") {
                kind = .records
                actions = ["open", "saveCSV", "query", "send"]
            } else if name.contains("query") || name.contains("result") || name.contains("answer") {
                kind = .queryResult
                actions = ["open", "saveCSV", "send"]
            } else {
                kind = .extractedText
                actions = ["summarize", "query", "send"]
            }
        case "csv":
            kind = .artifact
            actions = ["open", "send"]
        case "md":
            kind = .artifact
            actions = ["open", "summarize", "send"]
        default:
            kind = .file
            actions = ["open", "send"]
        }
        return RecentContextItem(
            kind: kind,
            label: standardized.lastPathComponent,
            value: path,
            path: path,
            source: source,
            createdAt: createdAt,
            confidence: 1.0,
            supportedActions: actions
        )
    }
}

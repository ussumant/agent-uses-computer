import Foundation

public enum TaskEventKind: String, Equatable {
    case started
    case stageChanged
    case log
    case progress
    case answer
    case verificationPassed
    case verificationFailed
    case confirmationRequired
    case contextUpdated
    case cancelled
    case completed
}

public struct TaskEvent: Identifiable, Equatable {
    public let id: UUID
    public let kind: TaskEventKind
    public let stage: String?
    public let message: String
    public let progress: Double
    public let artifactPaths: [URL]
    public let contextItems: [RecentContextItem]
    public let extractionPreview: ExtractionPreview?
    public let metadata: [String: String]
    public let date: Date

    public init(
        id: UUID = UUID(),
        kind: TaskEventKind,
        stage: String? = nil,
        message: String,
        progress: Double,
        artifactPaths: [URL] = [],
        contextItems: [RecentContextItem] = [],
        extractionPreview: ExtractionPreview? = nil,
        metadata: [String: String] = [:],
        date: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.stage = stage
        self.message = message
        self.progress = progress
        self.artifactPaths = artifactPaths
        self.contextItems = contextItems
        self.extractionPreview = extractionPreview
        self.metadata = metadata
        self.date = date
    }
}

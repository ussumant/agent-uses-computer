import Foundation

public enum TaskEventKind: String, Equatable {
    case started
    case stageChanged
    case log
    case progress
    case verificationPassed
    case verificationFailed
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
    public let extractionPreview: ExtractionPreview?
    public let date: Date

    public init(
        id: UUID = UUID(),
        kind: TaskEventKind,
        stage: String? = nil,
        message: String,
        progress: Double,
        artifactPaths: [URL] = [],
        extractionPreview: ExtractionPreview? = nil,
        date: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.stage = stage
        self.message = message
        self.progress = progress
        self.artifactPaths = artifactPaths
        self.extractionPreview = extractionPreview
        self.date = date
    }
}

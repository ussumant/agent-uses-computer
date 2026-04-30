import Foundation

public struct ExtractedTrackRow: Identifiable, Codable, Equatable {
    public var id: Int { index }

    public let index: Int
    public let title: String
    public let artists: String
    public let albumOrSource: String
    public let confidence: Double
    public let rawOCR: String

    public init(
        index: Int,
        title: String,
        artists: String,
        albumOrSource: String,
        confidence: Double,
        rawOCR: String
    ) {
        self.index = index
        self.title = title
        self.artists = artists
        self.albumOrSource = albumOrSource
        self.confidence = min(max(confidence, 0.0), 1.0)
        self.rawOCR = rawOCR
    }
}

public struct ExtractionPreview: Identifiable, Codable, Equatable {
    public let id: UUID
    public let taskID: UUID
    public let requestedCount: Int
    public let rows: [ExtractedTrackRow]
    public let warnings: [String]
    public let sourceScreenshotPath: URL
    public let proposedOutputPath: URL
    public let understandingResult: VisualUnderstandingResult?
    public let createdAt: Date

    public var saveRecommendation: VisualSaveRecommendation {
        understandingResult?.saveRecommendation ?? .safeToSave
    }

    public var semanticConfidence: Double? {
        understandingResult?.semanticConfidence
    }

    public var ocrConfidence: Double? {
        understandingResult?.ocrConfidence
    }

    public init(
        id: UUID = UUID(),
        taskID: UUID,
        requestedCount: Int,
        rows: [ExtractedTrackRow],
        warnings: [String],
        sourceScreenshotPath: URL,
        proposedOutputPath: URL,
        understandingResult: VisualUnderstandingResult? = nil,
        createdAt: Date
    ) {
        self.id = id
        self.taskID = taskID
        self.requestedCount = max(1, requestedCount)
        self.rows = rows
        self.warnings = warnings
        self.sourceScreenshotPath = sourceScreenshotPath
        self.proposedOutputPath = proposedOutputPath
        self.understandingResult = understandingResult
        self.createdAt = createdAt
    }
}

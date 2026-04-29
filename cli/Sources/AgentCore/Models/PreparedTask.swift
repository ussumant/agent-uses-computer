import Foundation

public struct PreparedTask: Identifiable, Equatable {
    public let id: UUID
    public let recipeName: String
    public let prompt: String
    public let inputSummary: [String]
    public let outputPaths: [URL]
    public let dryRunSummary: [String]
    public let safetyWarnings: [String]
    public let stageLabels: [String]
    public let metadata: [String: String]
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        recipeName: String,
        prompt: String,
        inputSummary: [String],
        outputPaths: [URL],
        dryRunSummary: [String],
        safetyWarnings: [String] = [],
        stageLabels: [String],
        metadata: [String: String],
        createdAt: Date
    ) {
        self.id = id
        self.recipeName = recipeName
        self.prompt = prompt
        self.inputSummary = inputSummary
        self.outputPaths = outputPaths
        self.dryRunSummary = dryRunSummary
        self.safetyWarnings = safetyWarnings
        self.stageLabels = stageLabels
        self.metadata = metadata
        self.createdAt = createdAt
    }
}

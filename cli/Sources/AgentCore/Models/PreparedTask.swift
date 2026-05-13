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
    public let intentAnalysis: IntentAnalysis?
    public let executionPlan: ExecutionPlan?
    public let clarificationRequest: ClarificationRequest?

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
        createdAt: Date,
        intentAnalysis: IntentAnalysis? = nil,
        executionPlan: ExecutionPlan? = nil,
        clarificationRequest: ClarificationRequest? = nil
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
        self.intentAnalysis = intentAnalysis
        self.executionPlan = executionPlan
        self.clarificationRequest = clarificationRequest
    }

    public var isExecutable: Bool {
        guard let intentAnalysis else { return true }
        if metadata["riskOverride"] != nil {
            return intentAnalysis.recommendedAction == .run
                && intentAnalysis.missingSlots.isEmpty
                && intentAnalysis.riskLevel != .blocked
                && !stageLabels.isEmpty
        }
        return intentAnalysis.canExecute
    }

    public var needsClarification: Bool {
        guard let intentAnalysis else { return false }
        if metadata["riskOverride"] != nil,
           intentAnalysis.recommendedAction == .run,
           intentAnalysis.missingSlots.isEmpty {
            return false
        }
        return intentAnalysis.recommendedAction == .clarify
            || intentAnalysis.confidenceBand == .medium
            || !intentAnalysis.missingSlots.isEmpty
    }

    public func withPlanning(
        intentAnalysis: IntentAnalysis,
        executionPlan: ExecutionPlan
    ) -> PreparedTask {
        PreparedTask(
            id: id,
            recipeName: recipeName,
            prompt: prompt,
            inputSummary: inputSummary,
            outputPaths: outputPaths,
            dryRunSummary: dryRunSummary,
            safetyWarnings: safetyWarnings,
            stageLabels: stageLabels,
            metadata: metadata,
            createdAt: createdAt,
            intentAnalysis: intentAnalysis,
            executionPlan: executionPlan,
            clarificationRequest: clarificationRequest
        )
    }

    public func withMetadata(_ updates: [String: String]) -> PreparedTask {
        PreparedTask(
            id: id,
            recipeName: recipeName,
            prompt: prompt,
            inputSummary: inputSummary,
            outputPaths: outputPaths,
            dryRunSummary: dryRunSummary,
            safetyWarnings: safetyWarnings,
            stageLabels: stageLabels,
            metadata: metadata.merging(updates) { _, new in new },
            createdAt: createdAt,
            intentAnalysis: intentAnalysis,
            executionPlan: executionPlan,
            clarificationRequest: clarificationRequest
        )
    }
}

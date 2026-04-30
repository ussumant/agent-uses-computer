import Foundation

public enum TaskRunVerificationStatus: String, Codable, Equatable {
    case passed
    case failed
    case cancelled
    case notRun
}

public struct TaskRunSummary: Identifiable, Codable, Equatable {
    public let id: UUID
    public let recipeName: String
    public let prompt: String
    public let inputs: [String]
    public let plannedOutputs: [URL]
    public let artifactPaths: [URL]
    public let verificationStatus: TaskRunVerificationStatus
    public let verifierMessage: String
    public let errorMessage: String?
    public let intentSummary: String?
    public let intentConfidence: Double?
    public let intentConfidenceBand: IntentConfidenceBand?
    public let planTitle: String?
    public let startedAt: Date
    public let finishedAt: Date

    public var elapsedSeconds: TimeInterval {
        max(0, finishedAt.timeIntervalSince(startedAt))
    }

    public var succeeded: Bool {
        verificationStatus == .passed && errorMessage == nil
    }

    public init(
        id: UUID,
        recipeName: String,
        prompt: String,
        inputs: [String],
        plannedOutputs: [URL],
        artifactPaths: [URL],
        verificationStatus: TaskRunVerificationStatus,
        verifierMessage: String,
        errorMessage: String?,
        intentSummary: String? = nil,
        intentConfidence: Double? = nil,
        intentConfidenceBand: IntentConfidenceBand? = nil,
        planTitle: String? = nil,
        startedAt: Date,
        finishedAt: Date
    ) {
        self.id = id
        self.recipeName = recipeName
        self.prompt = prompt
        self.inputs = inputs
        self.plannedOutputs = plannedOutputs
        self.artifactPaths = artifactPaths
        self.verificationStatus = verificationStatus
        self.verifierMessage = verifierMessage
        self.errorMessage = errorMessage
        self.intentSummary = intentSummary
        self.intentConfidence = intentConfidence
        self.intentConfidenceBand = intentConfidenceBand
        self.planTitle = planTitle
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }

    public static func make(
        task: PreparedTask,
        events: [TaskEvent],
        finishedAt: Date = Date()
    ) -> TaskRunSummary {
        let startedAt = events.first(where: { $0.kind == .started })?.date ?? task.createdAt
        let verificationPassed = events.last(where: { $0.kind == .verificationPassed })
        let verificationFailed = events.last(where: { $0.kind == .verificationFailed })
        let cancelled = events.last(where: { $0.kind == .cancelled })
        let completed = events.last(where: { $0.kind == .completed })

        let status: TaskRunVerificationStatus
        if cancelled != nil {
            status = .cancelled
        } else if verificationPassed != nil {
            status = .passed
        } else if verificationFailed != nil {
            status = .failed
        } else {
            status = .notRun
        }

        let artifacts = completed?.artifactPaths.isEmpty == false
            ? completed?.artifactPaths ?? []
            : verificationPassed?.artifactPaths ?? []

        return TaskRunSummary(
            id: task.id,
            recipeName: task.recipeName,
            prompt: task.prompt,
            inputs: task.inputSummary,
            plannedOutputs: task.outputPaths,
            artifactPaths: artifacts,
            verificationStatus: status,
            verifierMessage: verificationPassed?.message
                ?? verificationFailed?.message
                ?? cancelled?.message
                ?? "Verifier did not run.",
            errorMessage: verificationFailed?.message,
            intentSummary: task.intentAnalysis?.normalizedIntent,
            intentConfidence: task.intentAnalysis?.confidence,
            intentConfidenceBand: task.intentAnalysis?.confidenceBand,
            planTitle: task.executionPlan?.title,
            startedAt: startedAt,
            finishedAt: finishedAt
        )
    }
}

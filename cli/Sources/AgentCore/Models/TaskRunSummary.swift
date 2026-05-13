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
    public let primaryArtifactPaths: [URL]
    public let sourceArtifactPaths: [URL]
    public let supportingArtifactPaths: [URL]
    public let contextItems: [RecentContextItem]
    public let verificationStatus: TaskRunVerificationStatus
    public let resultMessage: String?
    public let verifierMessage: String
    public let errorMessage: String?
    public let intentSummary: String?
    public let intentConfidence: Double?
    public let intentConfidenceBand: IntentConfidenceBand?
    public let planTitle: String?
    public let taskThreadID: UUID?
    public let parentRunID: UUID?
    public let taskTitle: String?
    public let isFollowUp: Bool
    public let runLogPath: URL?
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
        primaryArtifactPaths: [URL]? = nil,
        sourceArtifactPaths: [URL]? = nil,
        supportingArtifactPaths: [URL]? = nil,
        contextItems: [RecentContextItem] = [],
        verificationStatus: TaskRunVerificationStatus,
        resultMessage: String? = nil,
        verifierMessage: String,
        errorMessage: String?,
        intentSummary: String? = nil,
        intentConfidence: Double? = nil,
        intentConfidenceBand: IntentConfidenceBand? = nil,
        planTitle: String? = nil,
        taskThreadID: UUID? = nil,
        parentRunID: UUID? = nil,
        taskTitle: String? = nil,
        isFollowUp: Bool = false,
        runLogPath: URL? = nil,
        startedAt: Date,
        finishedAt: Date
    ) {
        self.id = id
        self.recipeName = recipeName
        self.prompt = prompt
        self.inputs = inputs
        self.plannedOutputs = plannedOutputs
        self.artifactPaths = artifactPaths
        let displayArtifacts = DisplayArtifactResolver.resolve(
            rawArtifactPaths: artifactPaths,
            plannedOutputs: plannedOutputs,
            contextItems: contextItems,
            prompt: prompt
        )
        self.primaryArtifactPaths = primaryArtifactPaths ?? displayArtifacts.primary
        self.sourceArtifactPaths = sourceArtifactPaths ?? displayArtifacts.source
        self.supportingArtifactPaths = supportingArtifactPaths ?? displayArtifacts.supporting
        self.contextItems = contextItems
        self.verificationStatus = verificationStatus
        self.resultMessage = Self.cleanedResultMessage(resultMessage)
        self.verifierMessage = verifierMessage
        self.errorMessage = errorMessage
        self.intentSummary = intentSummary
        self.intentConfidence = intentConfidence
        self.intentConfidenceBand = intentConfidenceBand
        self.planTitle = planTitle
        self.taskThreadID = taskThreadID
        self.parentRunID = parentRunID
        self.taskTitle = taskTitle
        self.isFollowUp = isFollowUp
        self.runLogPath = runLogPath
        self.startedAt = startedAt
        self.finishedAt = finishedAt
    }

    public static func make(
        task: PreparedTask,
        events: [TaskEvent],
        taskThreadID: UUID? = nil,
        parentRunID: UUID? = nil,
        taskTitle: String? = nil,
        isFollowUp: Bool = false,
        finishedAt: Date = Date()
    ) -> TaskRunSummary {
        let startedAt = events.first(where: { $0.kind == .started })?.date ?? task.createdAt
        let verificationPassed = events.last(where: { $0.kind == .verificationPassed })
        let verificationFailed = events.last(where: { $0.kind == .verificationFailed })
        let cancelled = events.last(where: { $0.kind == .cancelled })
        let completed = events.last(where: { $0.kind == .completed })
        let answer = events.last(where: { $0.kind == .answer })
        let runLogPath = events
            .flatMap(\.artifactPaths)
            .last { $0.pathExtension.lowercased() == "log" && $0.path.contains("planner-runs") }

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
        let contextItems = events.flatMap(\.contextItems)
        let displayArtifacts = DisplayArtifactResolver.resolve(
            rawArtifactPaths: artifacts,
            plannedOutputs: task.outputPaths,
            contextItems: contextItems,
            prompt: task.prompt
        )

        return TaskRunSummary(
            id: task.id,
            recipeName: task.recipeName,
            prompt: task.prompt,
            inputs: task.inputSummary,
            plannedOutputs: task.outputPaths,
            artifactPaths: artifacts,
            primaryArtifactPaths: displayArtifacts.primary,
            sourceArtifactPaths: displayArtifacts.source,
            supportingArtifactPaths: displayArtifacts.supporting,
            contextItems: contextItems,
            verificationStatus: status,
            resultMessage: answer?.message ?? Self.resultFallback(from: verificationPassed?.message),
            verifierMessage: verificationPassed?.message
                ?? verificationFailed?.message
                ?? cancelled?.message
                ?? "Verifier did not run.",
            errorMessage: verificationFailed?.message,
            intentSummary: task.intentAnalysis?.normalizedIntent,
            intentConfidence: task.intentAnalysis?.confidence,
            intentConfidenceBand: task.intentAnalysis?.confidenceBand,
            planTitle: task.executionPlan?.title,
            taskThreadID: taskThreadID,
            parentRunID: parentRunID,
            taskTitle: taskTitle,
            isFollowUp: isFollowUp,
            runLogPath: runLogPath,
            startedAt: startedAt,
            finishedAt: finishedAt
        )
    }

    enum CodingKeys: String, CodingKey {
        case id
        case recipeName
        case prompt
        case inputs
        case plannedOutputs
        case artifactPaths
        case primaryArtifactPaths
        case sourceArtifactPaths
        case supportingArtifactPaths
        case contextItems
        case verificationStatus
        case resultMessage
        case verifierMessage
        case errorMessage
        case intentSummary
        case intentConfidence
        case intentConfidenceBand
        case planTitle
        case taskThreadID
        case parentRunID
        case taskTitle
        case isFollowUp
        case runLogPath
        case startedAt
        case finishedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let recipeName = try container.decode(String.self, forKey: .recipeName)
        let prompt = try container.decode(String.self, forKey: .prompt)
        let inputs = try container.decode([String].self, forKey: .inputs)
        let plannedOutputs = try container.decode([URL].self, forKey: .plannedOutputs)
        let artifactPaths = try container.decode([URL].self, forKey: .artifactPaths)
        let contextItems = try container.decodeIfPresent([RecentContextItem].self, forKey: .contextItems) ?? []
        let displayArtifacts = DisplayArtifactResolver.resolve(
            rawArtifactPaths: artifactPaths,
            plannedOutputs: plannedOutputs,
            contextItems: contextItems,
            prompt: prompt
        )

        self.id = id
        self.recipeName = recipeName
        self.prompt = prompt
        self.inputs = inputs
        self.plannedOutputs = plannedOutputs
        self.artifactPaths = artifactPaths
        self.primaryArtifactPaths = try container.decodeIfPresent([URL].self, forKey: .primaryArtifactPaths) ?? displayArtifacts.primary
        self.sourceArtifactPaths = try container.decodeIfPresent([URL].self, forKey: .sourceArtifactPaths) ?? displayArtifacts.source
        self.supportingArtifactPaths = try container.decodeIfPresent([URL].self, forKey: .supportingArtifactPaths) ?? displayArtifacts.supporting
        self.contextItems = contextItems
        self.verificationStatus = try container.decode(TaskRunVerificationStatus.self, forKey: .verificationStatus)
        self.resultMessage = Self.cleanedResultMessage(try container.decodeIfPresent(String.self, forKey: .resultMessage))
        self.verifierMessage = try container.decode(String.self, forKey: .verifierMessage)
        self.errorMessage = try container.decodeIfPresent(String.self, forKey: .errorMessage)
        self.intentSummary = try container.decodeIfPresent(String.self, forKey: .intentSummary)
        self.intentConfidence = try container.decodeIfPresent(Double.self, forKey: .intentConfidence)
        self.intentConfidenceBand = try container.decodeIfPresent(IntentConfidenceBand.self, forKey: .intentConfidenceBand)
        self.planTitle = try container.decodeIfPresent(String.self, forKey: .planTitle)
        self.taskThreadID = try container.decodeIfPresent(UUID.self, forKey: .taskThreadID)
        self.parentRunID = try container.decodeIfPresent(UUID.self, forKey: .parentRunID)
        self.taskTitle = try container.decodeIfPresent(String.self, forKey: .taskTitle)
        self.isFollowUp = try container.decodeIfPresent(Bool.self, forKey: .isFollowUp) ?? false
        self.runLogPath = try container.decodeIfPresent(URL.self, forKey: .runLogPath)
        self.startedAt = Self.decodeDate(from: container, forKey: .startedAt) ?? Date()
        self.finishedAt = Self.decodeDate(from: container, forKey: .finishedAt) ?? self.startedAt
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(recipeName, forKey: .recipeName)
        try container.encode(prompt, forKey: .prompt)
        try container.encode(inputs, forKey: .inputs)
        try container.encode(plannedOutputs, forKey: .plannedOutputs)
        try container.encode(artifactPaths, forKey: .artifactPaths)
        try container.encode(primaryArtifactPaths, forKey: .primaryArtifactPaths)
        try container.encode(sourceArtifactPaths, forKey: .sourceArtifactPaths)
        try container.encode(supportingArtifactPaths, forKey: .supportingArtifactPaths)
        try container.encode(contextItems, forKey: .contextItems)
        try container.encode(verificationStatus, forKey: .verificationStatus)
        try container.encodeIfPresent(resultMessage, forKey: .resultMessage)
        try container.encode(verifierMessage, forKey: .verifierMessage)
        try container.encodeIfPresent(errorMessage, forKey: .errorMessage)
        try container.encodeIfPresent(intentSummary, forKey: .intentSummary)
        try container.encodeIfPresent(intentConfidence, forKey: .intentConfidence)
        try container.encodeIfPresent(intentConfidenceBand, forKey: .intentConfidenceBand)
        try container.encodeIfPresent(planTitle, forKey: .planTitle)
        try container.encodeIfPresent(taskThreadID, forKey: .taskThreadID)
        try container.encodeIfPresent(parentRunID, forKey: .parentRunID)
        try container.encodeIfPresent(taskTitle, forKey: .taskTitle)
        try container.encode(isFollowUp, forKey: .isFollowUp)
        try container.encodeIfPresent(runLogPath, forKey: .runLogPath)
        try container.encode(startedAt, forKey: .startedAt)
        try container.encode(finishedAt, forKey: .finishedAt)
    }

    private static func resultFallback(from verifierMessage: String?) -> String? {
        guard let verifierMessage = cleanedResultMessage(verifierMessage) else { return nil }
        let lower = verifierMessage.lowercased()
        let genericVerifierPhrases = [
            "validated planner workflow outputs",
            "verifier did not run",
            "verified artifact",
            "verified file"
        ]
        if genericVerifierPhrases.contains(where: { lower.contains($0) }) {
            return nil
        }
        return verifierMessage
    }

    private static func cleanedResultMessage(_ message: String?) -> String? {
        let trimmed = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func decodeDate(from container: KeyedDecodingContainer<CodingKeys>, forKey key: CodingKeys) -> Date? {
        if let date = try? container.decode(Date.self, forKey: key) {
            return date
        }
        if let seconds = try? container.decode(Double.self, forKey: key) {
            return Date(timeIntervalSinceReferenceDate: seconds)
        }
        if let string = try? container.decode(String.self, forKey: key) {
            if let date = ISO8601DateFormatter().date(from: string) {
                return date
            }
            if let seconds = Double(string) {
                return Date(timeIntervalSinceReferenceDate: seconds)
            }
        }
        return nil
    }
}

public struct DisplayArtifactClassification: Equatable {
    public let primary: [URL]
    public let source: [URL]
    public let supporting: [URL]
}

public enum DisplayArtifactResolver {
    static func isUserVisibleArtifact(_ url: URL) -> Bool {
        !isSupportingArtifact(url)
    }

    public static func resolve(
        rawArtifactPaths: [URL],
        plannedOutputs: [URL],
        contextItems: [RecentContextItem],
        prompt: String
    ) -> DisplayArtifactClassification {
        let planned = Set(plannedOutputs.map(normalizedPath))
        let contextArtifacts = Set(
            contextItems
                .filter { $0.kind == .artifact }
                .compactMap(\.path)
                .map { URL(fileURLWithPath: $0) }
                .map(normalizedPath)
        )
        let all = unique(rawArtifactPaths + plannedOutputs)
        var primary: [URL] = []
        var source: [URL] = []
        var supporting: [URL] = []

        for url in all {
            let path = normalizedPath(url)
            if isSupportingArtifact(url) {
                supporting.append(url)
            } else if contextArtifacts.contains(path) || planned.contains(path) || isManagedOutput(url) {
                primary.append(url)
            } else {
                source.append(url)
            }
        }

        if primary.isEmpty, shouldTreatDownloadAsPrimary(prompt: prompt) {
            let downloadable = source.filter { !isSupportingArtifact($0) }
            if !downloadable.isEmpty {
                primary.append(contentsOf: downloadable)
                source.removeAll { candidate in
                    primary.contains { normalizedPath($0) == normalizedPath(candidate) }
                }
            }
        }

        return DisplayArtifactClassification(
            primary: unique(primary),
            source: unique(source),
            supporting: unique(supporting)
        )
    }

    private static func isManagedOutput(_ url: URL) -> Bool {
        let components = url.standardizedFileURL.pathComponents.map { $0.lowercased() }
        return components.contains("outputs")
            || components.contains("dist")
    }

    private static func isSupportingArtifact(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        let components = url.standardizedFileURL.pathComponents.map { $0.lowercased() }
        if components.contains("agent-runs")
            || components.contains("openai-runs")
            || components.contains("planner-runs")
            || components.contains("logs") {
            return true
        }
        if ext == "log" || name.hasSuffix(".tmp") {
            return true
        }
        if components.contains("workspace"), ["json", "txt"].contains(ext) {
            return true
        }
        if name.contains("planner-run")
            || name.contains("execute-")
            || name.contains("extracted")
            || name.contains("pdftext")
            || name.contains("ocr")
            || name.contains("proof")
            || name.contains("transcript")
            || name.contains("trace")
            || name.contains("screenshot") {
            return true
        }
        if ext == "json" {
            return name.contains("text")
                || name.contains("query")
                || name.contains("answer")
                || name.contains("record")
                || name.contains("transaction")
                || name.contains("table")
        }
        return false
    }

    private static func shouldTreatDownloadAsPrimary(prompt: String) -> Bool {
        let normalized = prompt.lowercased()
        return normalized.contains("download")
            || normalized.contains("save as")
            || normalized.contains("save it")
    }

    private static func unique(_ urls: [URL]) -> [URL] {
        var seen: Set<String> = []
        var result: [URL] = []
        for url in urls {
            let path = normalizedPath(url)
            guard seen.insert(path).inserted else { continue }
            result.append(url.standardizedFileURL)
        }
        return result
    }

    private static func normalizedPath(_ url: URL) -> String {
        url.standardizedFileURL.path
    }
}

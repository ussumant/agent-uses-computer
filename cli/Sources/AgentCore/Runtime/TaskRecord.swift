import Foundation

public enum TaskRecordStatus: String, Codable, Equatable {
    case queued
    case running
    case waitingPermission = "waiting_permission"
    case completed
    case failed
    case cancelled
}

public struct TaskMessage: Identifiable, Codable, Equatable {
    public enum Kind: String, Codable {
        case user
        case assistant
        case tool
        case system
    }

    public enum ToolStatus: String, Codable {
        case running
        case completed
        case error
    }

    public let id: UUID
    public let kind: Kind
    public let content: String
    public let toolName: String?
    public let toolStatus: ToolStatus?
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        kind: Kind,
        content: String,
        toolName: String? = nil,
        toolStatus: ToolStatus? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.content = content
        self.toolName = toolName
        self.toolStatus = toolStatus
        self.createdAt = createdAt
    }
}

public struct ArtifactRecord: Identifiable, Codable, Equatable {
    public let id: UUID
    public let path: URL
    public let kind: String
    public let label: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        path: URL,
        kind: String,
        label: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.path = path
        self.kind = kind
        self.label = label
        self.createdAt = createdAt
    }
}

public struct RuntimePermissionRequest: Identifiable, Codable, Equatable {
    public let id: UUID
    public let taskID: UUID
    public let title: String
    public let detail: String
    public let requestedAt: Date

    public init(
        id: UUID = UUID(),
        taskID: UUID,
        title: String,
        detail: String,
        requestedAt: Date = Date()
    ) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.detail = detail
        self.requestedAt = requestedAt
    }
}

public struct TaskRecord: Identifiable, Codable, Equatable {
    public let id: UUID
    public var prompt: String
    public var summary: String?
    public var status: TaskRecordStatus
    public var messages: [TaskMessage]
    public var artifacts: [ArtifactRecord]
    public var contextItems: [RecentContextItem]
    public var verifierMessage: String?
    public var errorMessage: String?
    public var taskThreadID: UUID?
    public var parentTaskID: UUID?
    public var taskTitle: String?
    public var isFollowUp: Bool?
    public let createdAt: Date
    public var startedAt: Date?
    public var completedAt: Date?

    public init(
        id: UUID = UUID(),
        prompt: String,
        summary: String? = nil,
        status: TaskRecordStatus = .queued,
        messages: [TaskMessage] = [],
        artifacts: [ArtifactRecord] = [],
        contextItems: [RecentContextItem] = [],
        verifierMessage: String? = nil,
        errorMessage: String? = nil,
        taskThreadID: UUID? = nil,
        parentTaskID: UUID? = nil,
        taskTitle: String? = nil,
        isFollowUp: Bool? = nil,
        createdAt: Date = Date(),
        startedAt: Date? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.prompt = prompt
        self.summary = summary
        self.status = status
        self.messages = messages
        self.artifacts = artifacts
        self.contextItems = contextItems
        self.verifierMessage = verifierMessage
        self.errorMessage = errorMessage
        self.taskThreadID = taskThreadID
        self.parentTaskID = parentTaskID
        self.taskTitle = taskTitle
        self.isFollowUp = isFollowUp
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.completedAt = completedAt
    }

    public var displayTitle: String {
        let candidate = summary ?? prompt
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "New task" : trimmed
    }

    public var displayThreadTitle: String {
        let candidate = taskTitle ?? displayTitle
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "New task" : trimmed
    }
}

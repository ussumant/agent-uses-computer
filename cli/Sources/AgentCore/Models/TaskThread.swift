import Foundation

public enum TaskThreadStatus: String, Codable, Equatable {
    case active
    case completed
    case needsAttention
    case cancelled
}

public struct TaskThread: Identifiable, Codable, Equatable {
    public let id: UUID
    public let title: String
    public let rootRunID: UUID?
    public let activeContextID: String?
    public let runIDs: [UUID]
    public let lastAnswer: String?
    public let primaryArtifact: URL?
    public let status: TaskThreadStatus
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        rootRunID: UUID? = nil,
        activeContextID: String? = nil,
        runIDs: [UUID] = [],
        lastAnswer: String? = nil,
        primaryArtifact: URL? = nil,
        status: TaskThreadStatus = .active,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.rootRunID = rootRunID
        self.activeContextID = activeContextID
        self.runIDs = runIDs
        self.lastAnswer = lastAnswer
        self.primaryArtifact = primaryArtifact
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func withActiveContextID(_ activeContextID: String?, updatedAt: Date = Date()) -> TaskThread {
        TaskThread(
            id: id,
            title: title,
            rootRunID: rootRunID,
            activeContextID: activeContextID ?? self.activeContextID,
            runIDs: runIDs,
            lastAnswer: lastAnswer,
            primaryArtifact: primaryArtifact,
            status: status,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    public func appending(summary: TaskRunSummary, activeContextID: String?, updatedAt: Date = Date()) -> TaskThread {
        let nextRunIDs = runIDs.contains(summary.id) ? runIDs : runIDs + [summary.id]
        return TaskThread(
            id: id,
            title: title,
            rootRunID: rootRunID ?? summary.id,
            activeContextID: activeContextID ?? self.activeContextID,
            runIDs: nextRunIDs,
            lastAnswer: summary.resultMessage ?? lastAnswer,
            primaryArtifact: summary.primaryArtifactPaths.first ?? primaryArtifact,
            status: Self.status(from: summary),
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    private static func status(from summary: TaskRunSummary) -> TaskThreadStatus {
        switch summary.verificationStatus {
        case .passed:
            return .completed
        case .cancelled:
            return .cancelled
        case .failed, .notRun:
            return .needsAttention
        }
    }
}

public struct TaskThreadPreparation: Equatable {
    public let thread: TaskThread
    public let isFollowUp: Bool
    public let parentRunID: UUID?
}

public final class TaskThreadStore {
    private var threads: [TaskThread] = []
    private var activeThreadID: UUID?
    private let maxThreads: Int

    public init(maxThreads: Int = 12) {
        self.maxThreads = maxThreads
    }

    public var activeThread: TaskThread? {
        guard let activeThreadID else { return nil }
        return threads.first { $0.id == activeThreadID }
    }

    public var allThreads: [TaskThread] {
        threads
    }

    public func prepareRun(prompt: String, activeContextID: String?, now: Date = Date()) -> TaskThreadPreparation {
        if let active = activeThread {
            let updated = active.withActiveContextID(activeContextID, updatedAt: now)
            upsert(updated)
            activeThreadID = updated.id
            return TaskThreadPreparation(
                thread: updated,
                isFollowUp: !updated.runIDs.isEmpty,
                parentRunID: updated.runIDs.last
            )
        }

        let thread = TaskThread(
            title: Self.title(from: prompt),
            activeContextID: activeContextID,
            createdAt: now,
            updatedAt: now
        )
        upsert(thread)
        activeThreadID = thread.id
        return TaskThreadPreparation(thread: thread, isFollowUp: false, parentRunID: nil)
    }

    @discardableResult
    public func append(summary: TaskRunSummary, activeContextID: String?, now: Date = Date()) -> TaskThread? {
        guard let threadID = summary.taskThreadID ?? activeThreadID,
              let existing = threads.first(where: { $0.id == threadID }) else {
            return nil
        }
        let updated = existing.appending(summary: summary, activeContextID: activeContextID, updatedAt: now)
        upsert(updated)
        activeThreadID = updated.id
        return updated
    }

    public func closeActiveThread() {
        activeThreadID = nil
    }

    @discardableResult
    public func resume(record: TaskRecord, relatedRecords: [TaskRecord]) -> TaskThread? {
        guard let threadID = record.taskThreadID else {
            return nil
        }
        let sorted = relatedRecords
            .filter { $0.taskThreadID == threadID }
            .sorted {
                ($0.startedAt ?? $0.createdAt) < ($1.startedAt ?? $1.createdAt)
            }
        guard let root = sorted.first(where: { $0.isFollowUp != true }) ?? sorted.first else {
            return nil
        }
        let latest = sorted.last ?? root
        let activeContextID = latest.contextItems.last(where: { $0.kind.canBecomeActiveContext })?.id
            ?? latest.contextItems.last?.id
            ?? root.contextItems.last(where: { $0.kind.canBecomeActiveContext })?.id
        let thread = TaskThread(
            id: threadID,
            title: root.taskTitle ?? root.displayThreadTitle,
            rootRunID: root.id,
            activeContextID: activeContextID,
            runIDs: sorted.map(\.id),
            lastAnswer: latest.summary ?? latest.messages.last?.content,
            primaryArtifact: latest.artifacts.first?.path ?? root.artifacts.first?.path,
            status: Self.status(from: latest.status),
            createdAt: root.createdAt,
            updatedAt: latest.completedAt ?? latest.startedAt ?? latest.createdAt
        )
        upsert(thread)
        activeThreadID = thread.id
        return thread
    }

    public func clear() {
        threads.removeAll()
        activeThreadID = nil
    }

    public func runs(in thread: TaskThread?, from history: [TaskRunSummary]) -> [TaskRunSummary] {
        guard let thread else { return [] }
        let ids = Set(thread.runIDs)
        return history.filter { ids.contains($0.id) }
            .sorted { $0.startedAt < $1.startedAt }
    }

    private func upsert(_ thread: TaskThread) {
        threads.removeAll { $0.id == thread.id }
        threads.insert(thread, at: 0)
        if threads.count > maxThreads {
            threads = Array(threads.prefix(maxThreads))
        }
    }

    private static func title(from prompt: String) -> String {
        let normalized = prompt
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !normalized.isEmpty else { return "New task" }
        if normalized.count <= 64 { return normalized }
        let cutoff = normalized.index(normalized.startIndex, offsetBy: 61)
        return String(normalized[..<cutoff]) + "..."
    }

    private static func status(from recordStatus: TaskRecordStatus) -> TaskThreadStatus {
        switch recordStatus {
        case .completed:
            return .completed
        case .cancelled:
            return .cancelled
        case .failed:
            return .needsAttention
        case .queued, .running, .waitingPermission:
            return .active
        }
    }
}

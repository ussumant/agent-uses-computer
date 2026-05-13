import Foundation
import Darwin

public struct OpenCodeExecutionRequest: Equatable {
    public let taskID: UUID
    public let prompt: String
    public let workingDirectory: URL
    public let outputRoot: URL
    public let contextItems: [RecentContextItem]
    public let metadata: [String: String]

    public init(
        taskID: UUID,
        prompt: String,
        workingDirectory: URL,
        outputRoot: URL,
        contextItems: [RecentContextItem] = [],
        metadata: [String: String] = [:]
    ) {
        self.taskID = taskID
        self.prompt = prompt
        self.workingDirectory = workingDirectory
        self.outputRoot = outputRoot
        self.contextItems = contextItems
        self.metadata = metadata
    }
}

public struct RuntimeExecutionResult: Equatable {
    public let answer: String
    public let artifacts: [URL]
    public let contextItems: [RecentContextItem]
    public let verifierMessage: String
    public let awaitingConfirmation: Bool
    public let finalStatus: AgentFinalStatus

    public init(
        answer: String,
        artifacts: [URL] = [],
        contextItems: [RecentContextItem] = [],
        verifierMessage: String,
        awaitingConfirmation: Bool = false,
        finalStatus: AgentFinalStatus = .completedVerified
    ) {
        self.answer = answer
        self.artifacts = artifacts
        self.contextItems = contextItems
        self.verifierMessage = verifierMessage
        self.awaitingConfirmation = awaitingConfirmation
        self.finalStatus = finalStatus
    }
}

public enum AgentFinalStatus: String, Codable, Equatable {
    case completedVerified = "completed_verified"
    case needsFollowup = "needs_followup"
    case blockedPermission = "blocked_permission"
    case blockedCapability = "blocked_capability"
    case failedExecution = "failed_execution"
    case unsafeRequiresConfirmation = "unsafe_requires_confirmation"
}

public protocol RuntimeTaskExecutor {
    func execute(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult
}

public final class OpenCodeProcessAdapter: RuntimeTaskExecutor {
    public init() {}

    public func execute(
        request: OpenCodeExecutionRequest,
        context: AgentContext,
        store: TaskRecordStore,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> RuntimeExecutionResult {
        let executable = try resolveOpenCodeExecutable()
        let logFile = try makeLogFile(outputRoot: request.outputRoot, taskID: request.taskID)
        emit(TaskEvent(
            kind: .stageChanged,
            stage: "opencode.start",
            message: "Starting OpenCode subprocess",
            progress: 0.30
        ))

        let result = try await runOpenCode(
            executable: executable,
            prompt: request.prompt,
            workingDirectory: request.workingDirectory,
            logFile: logFile
        )

        let combinedOutput = [result.standardOutput, result.standardError]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
        try combinedOutput.write(to: logFile, atomically: true, encoding: .utf8)

        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed(
                "OpenCode exited with status \(result.terminationStatus). Log: \(logFile.path)"
            )
        }

        let answer = result.standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        return RuntimeExecutionResult(
            answer: answer.isEmpty ? "OpenCode completed the task." : answer,
            artifacts: [logFile],
            verifierMessage: "OpenCode subprocess exited successfully. Log: \(logFile.path)"
        )
    }

    private func runOpenCode(
        executable: String,
        prompt: String,
        workingDirectory: URL,
        logFile: URL
    ) async throws -> ProcessResult {
        try await Task.detached(priority: .userInitiated) {
            try ProcessRunner.run(
                executable,
                arguments: ["run", prompt],
                currentDirectory: workingDirectory,
                environment: ProcessInfo.processInfo.environment
            )
        }.value
    }

    private func resolveOpenCodeExecutable() throws -> String {
        let environment = ProcessInfo.processInfo.environment
        if let configured = environment["AUC_OPENCODE_BIN"], !configured.isEmpty {
            return configured
        }

        let candidates = (environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
            .map { URL(fileURLWithPath: $0).appendingPathComponent("opencode").path }
        + [
            "/opt/homebrew/bin/opencode",
            "/usr/local/bin/opencode"
        ]

        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }

        throw AgentError.missingDependency(
            "OpenCode is not available. Install it or set AUC_OPENCODE_BIN to the executable path."
        )
    }

    private func makeLogFile(outputRoot: URL, taskID: UUID) throws -> URL {
        let directory = outputRoot.appendingPathComponent("opencode-runs", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("\(taskID.uuidString).log")
    }
}

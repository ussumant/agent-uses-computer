import Foundation

public enum ToolPlannerStatus: String, Codable, Equatable {
    case ready
    case needsClarification = "needs_clarification"
    case blocked
}

public struct ToolPlannerStep: Codable, Equatable, Identifiable {
    public let id: String
    public let tool: String
    public let args: [String: JSONValue]

    public init(
        id: String,
        tool: String,
        args: [String: JSONValue] = [:]
    ) {
        self.id = id
        self.tool = tool
        self.args = args.removingNullValues
    }

    enum CodingKeys: String, CodingKey {
        case id
        case tool
        case args
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.tool = try container.decode(String.self, forKey: .tool)
        self.args = (try container.decodeIfPresent([String: JSONValue].self, forKey: .args) ?? [:]).removingNullValues
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(tool, forKey: .tool)
        try container.encode(args, forKey: .args)
    }
}

public struct ToolPlannerClarificationOption: Codable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let detail: String?
    public let prompt: String?

    public init(id: String, label: String, detail: String? = nil, prompt: String? = nil) {
        self.id = id
        self.label = label
        self.detail = detail
        self.prompt = prompt
    }
}

public struct ToolPlannerClarification: Codable, Equatable {
    public let question: String
    public let options: [ToolPlannerClarificationOption]
    public let recommendedOptionID: String?
    public let freeformAllowed: Bool
    public let reason: String

    public init(
        question: String,
        options: [ToolPlannerClarificationOption] = [],
        recommendedOptionID: String? = nil,
        freeformAllowed: Bool = true,
        reason: String = ""
    ) {
        self.question = question
        self.options = options
        self.recommendedOptionID = recommendedOptionID
        self.freeformAllowed = freeformAllowed
        self.reason = reason
    }

    enum CodingKeys: String, CodingKey {
        case question
        case options
        case recommendedOptionID = "recommended_option_id"
        case freeformAllowed = "freeform_allowed"
        case reason
    }
}

public struct ToolPlannerPlan: Codable, Equatable {
    public let status: ToolPlannerStatus
    public let confidence: Double
    public let missingSlots: [String]
    public let ambiguities: [String]
    public let userMessage: String
    public let suggestedPrompt: String?
    public let clarification: ToolPlannerClarification?
    public let steps: [ToolPlannerStep]
    public let verifierExpectations: [String]
    public let riskNotes: [String]

    public init(
        status: ToolPlannerStatus,
        confidence: Double,
        missingSlots: [String] = [],
        ambiguities: [String] = [],
        userMessage: String,
        suggestedPrompt: String? = nil,
        clarification: ToolPlannerClarification? = nil,
        steps: [ToolPlannerStep],
        verifierExpectations: [String] = [],
        riskNotes: [String] = []
    ) {
        self.status = status
        self.confidence = min(max(confidence, 0.0), 1.0)
        self.missingSlots = missingSlots
        self.ambiguities = ambiguities
        self.userMessage = userMessage
        self.suggestedPrompt = suggestedPrompt
        self.clarification = clarification
        self.steps = steps
        self.verifierExpectations = verifierExpectations
        self.riskNotes = riskNotes
    }

    public var canExecute: Bool {
        status == .ready && confidence >= 0.50 && missingSlots.isEmpty && !steps.isEmpty
    }

    public var displayIntent: String {
        userMessage.isEmpty ? "Task" : userMessage
    }

    enum CodingKeys: String, CodingKey {
        case status
        case confidence
        case missingSlots = "missing_slots"
        case ambiguities
        case userMessage = "user_message"
        case suggestedPrompt = "suggested_prompt"
        case clarification
        case steps
        case verifierExpectations = "verifier_expectations"
        case riskNotes = "risk_notes"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(ToolPlannerStatus.self, forKey: .status) ?? .needsClarification
        let rawConfidence = try container.decodeIfPresent(Double.self, forKey: .confidence) ?? 0
        self.confidence = min(max(rawConfidence, 0.0), 1.0)
        self.missingSlots = try container.decodeIfPresent([String].self, forKey: .missingSlots) ?? []
        self.ambiguities = try container.decodeIfPresent([String].self, forKey: .ambiguities) ?? []
        self.userMessage = try container.decodeIfPresent(String.self, forKey: .userMessage) ?? "Task"
        self.suggestedPrompt = try container.decodeIfPresent(String.self, forKey: .suggestedPrompt)
        self.clarification = try container.decodeIfPresent(ToolPlannerClarification.self, forKey: .clarification)
        self.steps = try container.decodeIfPresent([ToolPlannerStep].self, forKey: .steps) ?? []
        self.verifierExpectations = try container.decodeIfPresent([String].self, forKey: .verifierExpectations) ?? []
        self.riskNotes = try container.decodeIfPresent([String].self, forKey: .riskNotes) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encode(confidence, forKey: .confidence)
        try container.encode(missingSlots, forKey: .missingSlots)
        try container.encode(ambiguities, forKey: .ambiguities)
        try container.encode(userMessage, forKey: .userMessage)
        try container.encodeIfPresent(suggestedPrompt, forKey: .suggestedPrompt)
        try container.encodeIfPresent(clarification, forKey: .clarification)
        try container.encode(steps, forKey: .steps)
        try container.encode(verifierExpectations, forKey: .verifierExpectations)
        try container.encode(riskNotes, forKey: .riskNotes)
    }
}

public enum ToolPlannerRiskOverride: String, Codable, CaseIterable, Identifiable {
    case medium
    case high

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .medium:
            return "Medium"
        case .high:
            return "High"
        }
    }
}

public protocol ToolPlannerExecutor {
    func plan(
        prompt: String,
        context: AgentContext,
        recentContext: [RecentContextItem],
        activeContextID: String?,
        activeTask: TaskThread?,
        riskOverride: ToolPlannerRiskOverride?
    ) async throws -> ToolPlannerPlan

    func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL]
}

public struct LiveToolPlannerExecutor: ToolPlannerExecutor {
    public init() {}

    public func plan(
        prompt: String,
        context: AgentContext,
        recentContext: [RecentContextItem] = [],
        activeContextID: String? = nil,
        activeTask: TaskThread? = nil,
        riskOverride: ToolPlannerRiskOverride? = nil
    ) async throws -> ToolPlannerPlan {
        let input = ToolPlannerCommandInput(
            prompt: prompt,
            outputRoot: context.outputRoot.path,
            workspaceRoot: context.workspaceRoot.path,
            allowedReadRoots: context.allowedReadRoots.map(\.path),
            recentContext: recentContext,
            activeContextID: activeContextID,
            activeTask: activeTask,
            plan: nil,
            allowSend: false,
            riskOverride: riskOverride
        )
        let command = try runCommand(mode: "plan", input: input)
        let envelope: ToolPlannerEnvelope
        do {
            envelope = try decodeToolPlannerEnvelope(command.standardOutput)
        } catch {
            throw AgentError.executionFailed(
                "Could not parse Go planner plan output: \(describeDecodingError(error)). Planner log: \(command.logFile.path)"
            )
        }
        if let plan = envelope.plan {
            return plan
        }
        throw AgentError.executionFailed((envelope.error ?? "Go planner did not return a plan.") + " Planner log: \(command.logFile.path)")
    }

    public func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL] {
        guard let plan = try decodePlan(from: task) else {
            throw AgentError.executionFailed("Tool planner task is missing its plan.")
        }

        let input = ToolPlannerCommandInput(
            prompt: task.prompt,
            outputRoot: context.outputRoot.path,
            workspaceRoot: context.workspaceRoot.path,
            allowedReadRoots: context.allowedReadRoots.map(\.path),
            recentContext: recentContext(from: task),
            activeContextID: task.metadata["activeContextID"],
            activeTask: activeTask(from: task),
            plan: plan,
            allowSend: task.metadata["allowSend"] == "true",
            riskOverride: task.metadata["riskOverride"].flatMap(ToolPlannerRiskOverride.init(rawValue:))
        )
        let command = try runCommand(mode: "execute", input: input)
        emit(TaskEvent(
            kind: .log,
            stage: "Run log",
            message: "Run log: \(command.logFile.path)",
            progress: 0,
            artifactPaths: [command.logFile]
        ))
        do {
            return try replayEvents(from: command.standardOutput, logFile: command.logFile, emit: emit)
        } catch {
            throw AgentError.executionFailed(
                "Could not parse Go planner event output: \(describeDecodingError(error)). Planner log: \(command.logFile.path)"
            )
        }
    }

    private func runCommand(mode: String, input: ToolPlannerCommandInput) throws -> ToolPlannerCommandResult {
        let invocation = try resolveInvocation(mode: mode)
        let data = try JSONEncoder().encode(input)
        let payload = String(data: data, encoding: .utf8) ?? "{}"
        let logFile = try plannerLogFile(mode: mode, outputRoot: URL(fileURLWithPath: input.outputRoot, isDirectory: true))
        appendPlannerLog(
            logFile,
            "Swift invoking planner mode=\(mode) executable=\(invocation.executablePath) arguments=\(invocation.arguments.joined(separator: " ")) cwd=\(invocation.currentDirectory?.path ?? "<none>")"
        )
        let result = try ProcessRunner.run(
            invocation.executablePath,
            arguments: invocation.arguments,
            currentDirectory: invocation.currentDirectory,
            environment: plannerProcessEnvironment(logFile: logFile),
            standardInput: payload
        )
        appendPlannerLog(
            logFile,
            "Swift planner process exited status=\(result.terminationStatus) stdoutBytes=\(result.standardOutput.utf8.count) stderrBytes=\(result.standardError.utf8.count)"
        )
        if !result.standardError.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendPlannerLog(logFile, "Captured stderr:\n\(result.standardError)")
        }
        guard result.terminationStatus == 0 else {
            let message = plannerFailureMessage(
                standardOutput: result.standardOutput,
                standardError: result.standardError
            )
            throw AgentError.executionFailed("Go planner failed: \(message). Planner log: \(logFile.path)")
        }
        return ToolPlannerCommandResult(standardOutput: result.standardOutput, standardError: result.standardError, logFile: logFile)
    }

    private func plannerFailureMessage(standardOutput: String, standardError: String) -> String {
        let trimmedOutput = standardOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedError = standardError.trimmingCharacters(in: .whitespacesAndNewlines)

        if let data = trimmedOutput.data(using: .utf8),
           let envelope = try? JSONDecoder().decode(ToolPlannerEnvelope.self, from: data),
           let error = envelope.error,
           !error.isEmpty {
            return error
        }

        if let eventMessage = latestPlannerEventMessage(in: standardOutput) {
            if trimmedError.isEmpty || trimmedError == "exit status 1" {
                return eventMessage
            }
            return "\(eventMessage) (\(trimmedError))"
        }

        if !trimmedError.isEmpty {
            return trimmedError
        }
        if !trimmedOutput.isEmpty {
            return trimmedOutput
        }
        return "planner exited with status 1"
    }

    private func latestPlannerEventMessage(in output: String) -> String? {
        for line in output.split(separator: "\n").reversed() {
            guard let data = String(line).data(using: .utf8),
                  let event = try? JSONDecoder().decode(ToolPlannerCommandEvent.self, from: data),
                  !event.message.isEmpty else {
                continue
            }
            return event.message
        }
        return nil
    }

    private func resolveInvocation(mode: String) throws -> PlannerInvocation {
        let environment = ProcessInfo.processInfo.environment
        if let binary = environment["AUC_GO_PLANNER_BIN"], !binary.isEmpty {
            return PlannerInvocation(executablePath: binary, arguments: [mode], currentDirectory: nil)
        }

        let plannerDirectory: URL
        if let configured = environment["AUC_GO_PLANNER_DIR"], !configured.isEmpty {
            plannerDirectory = URL(fileURLWithPath: configured, isDirectory: true)
        } else {
            plannerDirectory = sourceRepositoryRoot().appendingPathComponent("go-planner", isDirectory: true)
        }

        guard FileManager.default.fileExists(atPath: plannerDirectory.appendingPathComponent("go.mod").path) else {
            throw AgentError.missingDependency(
                "Go planner module was not found. Set AUC_GO_PLANNER_DIR or AUC_GO_PLANNER_BIN."
            )
        }

        return PlannerInvocation(
            executablePath: try resolveGoExecutable(environment: environment),
            arguments: ["run", ".", mode],
            currentDirectory: plannerDirectory
        )
    }

    private func resolveGoExecutable(environment: [String: String]) throws -> String {
        if let configured = environment["AUC_GO_BIN"], !configured.isEmpty {
            return configured
        }

        let pathCandidates = (environment["PATH"] ?? "")
            .split(separator: ":")
            .map { String($0) }
            .map { URL(fileURLWithPath: $0).appendingPathComponent("go").path }
        let commonCandidates = [
            "/opt/homebrew/bin/go",
            "/usr/local/bin/go",
            "/usr/bin/go"
        ]

        for candidate in pathCandidates + commonCandidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }

        throw AgentError.missingDependency(
            "Go was not found. Install Go or set AUC_GO_BIN to the go executable path, for example /opt/homebrew/bin/go."
        )
    }

    private func plannerProcessEnvironment(logFile: URL) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for (key, value) in dotenvEnvironment() where environment[key]?.isEmpty ?? true {
            environment[key] = value
        }
        if environment["OPENAI_API_KEY"]?.isEmpty ?? true,
           let savedKey = PlannerCredentialStore.savedOpenAIAPIKey() {
            environment["OPENAI_API_KEY"] = savedKey
        }
        if environment["OPENAI_MODEL"]?.isEmpty ?? true {
            environment["OPENAI_MODEL"] = PlannerCredentialStore.resolvedModel(environment: environment)
        }
        if environment["OPENAI_REASONING_EFFORT"]?.isEmpty ?? true {
            environment["OPENAI_REASONING_EFFORT"] = PlannerCredentialStore.resolvedReasoningEffort(environment: environment)
        }

        let home = environment["HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()
        environment["HOME"] = home
        if environment["GOCACHE"]?.isEmpty ?? true {
            environment["GOCACHE"] = URL(fileURLWithPath: home)
                .appendingPathComponent("Library", isDirectory: true)
                .appendingPathComponent("Caches", isDirectory: true)
                .appendingPathComponent("go-build", isDirectory: true)
                .path
        }

        let path = environment["PATH"] ?? ""
        let requiredPathEntries = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        let existingEntries = Set(path.split(separator: ":").map(String.init))
        let additions = requiredPathEntries.filter { !existingEntries.contains($0) }
        environment["PATH"] = ([path].filter { !$0.isEmpty } + additions).joined(separator: ":")
        environment["AUC_PLANNER_LOG_FILE"] = logFile.path
        return environment
    }

    private func plannerLogFile(mode: String, outputRoot: URL) throws -> URL {
        let logsDirectory = outputRoot
            .appendingPathComponent("planner-runs", isDirectory: true)
        try FileManager.default.createDirectory(at: logsDirectory, withIntermediateDirectories: true)
        let timestamp = Self.logTimestampFormatter.string(from: Date())
        let suffix = UUID().uuidString.prefix(8)
        return logsDirectory.appendingPathComponent("\(timestamp)-\(mode)-\(suffix).log")
    }

    private func appendPlannerLog(_ file: URL, _ message: String) {
        let line = "\(Self.logTimestampFormatter.string(from: Date())) \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: file.path),
           let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            handle.write(data)
        } else {
            try? data.write(to: file)
        }
    }

    private static let logTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    private func dotenvEnvironment() -> [String: String] {
        let root = sourceRepositoryRoot()
        let candidates = [
            root.appendingPathComponent(".env.local"),
            root.appendingPathComponent(".env")
        ]
        var values: [String: String] = [:]
        for candidate in candidates {
            guard let contents = try? String(contentsOf: candidate, encoding: .utf8) else {
                continue
            }
            for (key, value) in parseDotenv(contents) where values[key]?.isEmpty ?? true {
                values[key] = value
            }
        }
        return values
    }

    private func parseDotenv(_ contents: String) -> [String: String] {
        var values: [String: String] = [:]
        for rawLine in contents.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"), let separator = line.firstIndex(of: "=") else {
                continue
            }
            let key = String(line[..<separator]).trimmingCharacters(in: .whitespacesAndNewlines)
            var value = String(line[line.index(after: separator)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if value.count >= 2,
               let first = value.first,
               let last = value.last,
               (first == "\"" && last == "\"") || (first == "'" && last == "'") {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty {
                values[key] = value
            }
        }
        return values
    }

    private func sourceRepositoryRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func decodeToolPlannerEnvelope(_ output: String) throws -> ToolPlannerEnvelope {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8), !trimmed.isEmpty else {
            throw AgentError.executionFailed("Go planner returned empty output.")
        }
        do {
            return try JSONDecoder().decode(ToolPlannerEnvelope.self, from: data)
        } catch {
            throw AgentError.executionFailed("Planner envelope decode failed: \(describeDecodingError(error)); output preview: \(preview(trimmed))")
        }
    }

    private func replayEvents(
        from output: String,
        logFile: URL,
        emit: @escaping (TaskEvent) -> Void
    ) throws -> [URL] {
        var artifacts: [URL] = []
        for (index, rawLine) in output.split(separator: "\n").enumerated() {
            let line = String(rawLine)
            guard let data = line.data(using: .utf8) else { continue }
            let event: ToolPlannerCommandEvent
            do {
                event = try JSONDecoder().decode(ToolPlannerCommandEvent.self, from: data)
            } catch {
                throw AgentError.executionFailed(
                    "Planner event decode failed on line \(index + 1): \(describeDecodingError(error)); line preview: \(preview(line)); log: \(logFile.path)"
                )
            }
            let urls = event.artifactPaths.map { URL(fileURLWithPath: $0) }
            artifacts.append(contentsOf: urls)
            emit(TaskEvent(
                kind: event.taskEventKind,
                stage: event.stage,
                message: event.message,
                progress: event.progress,
                artifactPaths: urls,
                contextItems: event.contextItems
            ))
        }
        return uniqueURLs(artifacts)
    }

    private func decodePlan(from task: PreparedTask) throws -> ToolPlannerPlan? {
        guard let planJSON = task.metadata["toolPlannerPlanJSON"] else {
            return nil
        }
        guard let data = planJSON.data(using: .utf8) else {
            throw AgentError.executionFailed("Tool planner plan metadata is not valid UTF-8.")
        }
        do {
            return try JSONDecoder().decode(ToolPlannerPlan.self, from: data)
        } catch {
            throw AgentError.executionFailed("Stored tool planner plan decode failed: \(describeDecodingError(error)); plan preview: \(preview(planJSON))")
        }
    }

    private func uniqueURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        return urls.filter { url in
            let path = url.standardizedFileURL.path
            if seen.contains(path) {
                return false
            }
            seen.insert(path)
            return true
        }
    }

    private struct PlannerInvocation {
        let executablePath: String
        let arguments: [String]
        let currentDirectory: URL?
    }

    private struct ToolPlannerCommandResult {
        let standardOutput: String
        let standardError: String
        let logFile: URL
    }
}

public enum ToolPlannerTaskBuilder {
    public static let recipeName = "ToolPlannerWorkflow"

    public static func makeTask(
        prompt: String,
        plan: ToolPlannerPlan,
        createdAt: Date,
        recentContext: [RecentContextItem] = [],
        activeContextID: String? = nil,
        activeTask: TaskThread? = nil,
        riskOverride: ToolPlannerRiskOverride? = nil
    ) throws -> PreparedTask {
        let encodedPlan = try JSONEncoder().encode(plan)
        let planJSON = String(data: encodedPlan, encoding: .utf8) ?? "{}"
        let encodedContext = try JSONEncoder().encode(recentContext)
        let contextJSON = String(data: encodedContext, encoding: .utf8) ?? "[]"
        let taskJSON: String? = try activeTask.map {
            let data = try JSONEncoder().encode($0)
            return String(data: data, encoding: .utf8) ?? "{}"
        }
        let confidenceBand = IntentConfidenceBand.band(for: plan.confidence)
        let overrideAllowsRun = riskOverride != nil
            && plan.status != .blocked
            && plan.missingSlots.isEmpty
            && !plan.steps.isEmpty
        let isClarification = !(plan.canExecute || overrideAllowsRun)
        let intent = IntentAnalysis(
            originalPrompt: prompt,
            normalizedIntent: plan.displayIntent,
            category: .toolPlanner,
            confidence: plan.confidence,
            confidenceBand: confidenceBand,
            missingSlots: plan.missingSlots,
            riskLevel: plan.status == .blocked ? .blocked : (riskOverride == .high ? .high : .medium),
            reasons: plan.verifierExpectations.isEmpty ? ["Ready to run with validated local actions."] : plan.verifierExpectations,
            recommendedAction: plan.status == .blocked ? .unsupported : (isClarification ? .clarify : .run)
        )
        let executionPlan = ExecutionPlan(
            title: "Task steps",
            summary: isClarification
                ? plan.userMessage
                : "Complete \(plan.steps.count) step\(plan.steps.count == 1 ? "" : "s") with local checks.",
            steps: plan.steps.map {
                PlanStep(
                    id: $0.id,
                    title: stageLabel(for: $0.tool),
                    actionID: $0.tool,
                    arguments: $0.args,
                    expectedResult: "\(stageLabel(for: $0.tool)) completes with local validation."
                )
            },
            expectedOutputs: expectedOutputs(in: plan),
            verifierExpectations: plan.verifierExpectations,
            riskNotes: plan.riskNotes
        )

        return PreparedTask(
            recipeName: recipeName,
            prompt: prompt,
            inputSummary: [
                "Task: \(plan.displayIntent)"
            ] + (plan.missingSlots.isEmpty ? [] : ["Missing: \(plan.missingSlots.joined(separator: ", "))"])
              + (plan.ambiguities.isEmpty ? [] : ["Ambiguities: \(plan.ambiguities.joined(separator: ", "))"]),
            outputPaths: expectedOutputs(in: plan).map { URL(fileURLWithPath: $0) },
            dryRunSummary: plan.steps.map { "\($0.id): \($0.tool)" },
            safetyWarnings: plan.riskNotes + runAnywayWarnings(for: riskOverride) + [
                "Planner executes only registered local tools.",
                "Email sending remains blocked until explicit confirmation."
            ],
            stageLabels: plan.steps.map { stageLabel(for: $0.tool) },
            metadata: ["toolPlannerPlanJSON": planJSON, "recentContextJSON": contextJSON]
                .merging(activeContextID.map { ["activeContextID": $0] } ?? [:]) { current, _ in current }
                .merging(taskJSON.map { ["activeTaskJSON": $0] } ?? [:]) { current, _ in current }
                .merging(riskOverride.map { ["riskOverride": $0.rawValue] } ?? [:]) { current, _ in current },
            createdAt: createdAt,
            intentAnalysis: intent,
            executionPlan: executionPlan,
            clarificationRequest: isClarification ? clarificationRequest(for: plan) : nil
        )
    }

    private static func expectedOutputs(in plan: ToolPlannerPlan) -> [String] {
        var seen = Set<String>()
        return plan.steps.compactMap { step in
            guard let outputPath = step.args.string("outputPath"), !outputPath.isEmpty else {
                return nil
            }
            guard !seen.contains(outputPath) else {
                return nil
            }
            seen.insert(outputPath)
            return outputPath
        }
    }

    private static func stageLabel(for tool: String) -> String {
        switch tool {
        case "context.resolveReference":
            return "Use current context"
        case "context.remember":
            return "Remember result"
        case "context.listRecent":
            return "Check recent items"
        case "file.findLatest":
            return "Find latest file"
        case "file.search":
            return "Find matching file"
        case "file.importLocal":
            return "Import file"
        case "file.list":
            return "List files"
        case "file.filter":
            return "Filter files"
        case "file.sort":
            return "Sort files"
        case "file.select":
            return "Choose file"
        case "file.open":
            return "Open file"
        case "file.inspect":
            return "Inspect file"
        case "document.verifyPdf":
            return "Check PDF"
        case "document.extractText", "document.extractPdfText", "file.readText":
            return "Read document"
        case "document.summarize":
            return "Write answer"
        case "document.queryPdfText", "document.queryText":
            return "Answer from evidence"
        case "document.extractRecords":
            return "Extract records"
        case "data.inferTable":
            return "Find important rows"
        case "artifact.writeCsv":
            return "Save CSV"
        case "artifact.writeJson":
            return "Save JSON"
        case "artifact.writePdf":
            return "Save PDF"
        case "artifact.writeMarkdown":
            return "Save report"
        case "artifact.writeZip":
            return "Create archive"
        case "file.verifyExists", "file.verifyNonEmpty":
            return "Check saved file"
        case "contact.resolve":
            return "Find contact"
        case "browser.search":
            return "Search web"
        case "browser.open", "browser.navigate":
            return "Open web page"
        case "browser.observe":
            return "Inspect page"
        case "browser.extractLinks":
            return "Find links"
        case "browser.download", "web.download":
            return "Download file"
        case "browser.screenshot":
            return "Capture page"
        case "mail.composeDraft":
            return "Prepare email"
        case "message.composeDraft":
            return "Prepare message"
        case "mail.sendDraft", "message.sendDraft":
            return "Confirm send"
        case "answer.respond":
            return "Show answer"
        default:
            return tool
        }
    }

    private static func runAnywayWarnings(for riskOverride: ToolPlannerRiskOverride?) -> [String] {
        guard let riskOverride else { return [] }
        switch riskOverride {
        case .high:
            return ["Fast run mode selected for Run Anyway."]
        case .medium:
            return ["Run Anyway selected with conservative tolerance."]
        }
    }

    private static func clarificationRequest(for plan: ToolPlannerPlan) -> ClarificationRequest {
        if let clarification = plan.clarification {
            let recommendedID = clarification.recommendedOptionID
            let options = clarification.options.prefix(4).map { option in
                let prompt = option.prompt?.trimmingCharacters(in: .whitespacesAndNewlines)
                return ClarificationOption(
                    id: option.id,
                    label: option.label,
                    detail: option.detail ?? prompt ?? "",
                    appendText: prompt,
                    replacementPrompt: prompt,
                    isRecommended: option.id == recommendedID,
                    kind: prompt?.isEmpty == false ? .replacePrompt : .appendToPrompt
                )
            }
            return ClarificationRequest(
                id: "tool-planner-clarification",
                title: "Choose the next step",
                message: clarification.question.isEmpty ? plan.userMessage : clarification.question,
                missingSlots: plan.missingSlots.isEmpty ? ["plannerConfidence"] : plan.missingSlots,
                options: Array(options),
                recommendedOptionID: recommendedID,
                freeformAllowed: clarification.freeformAllowed,
                reason: clarification.reason
            )
        }

        let fallbackOptions: [ClarificationOption]
        if let suggestedPrompt = plan.suggestedPrompt?.trimmingCharacters(in: .whitespacesAndNewlines),
           !suggestedPrompt.isEmpty {
            fallbackOptions = [
                ClarificationOption(
                    id: "use-suggested-prompt",
                    label: "Use suggested prompt",
                    detail: suggestedPrompt,
                    appendText: suggestedPrompt,
                    replacementPrompt: suggestedPrompt,
                    isRecommended: true,
                    kind: .replacePrompt
                )
            ]
        } else {
            fallbackOptions = []
        }

        return ClarificationRequest(
            id: "tool-planner-clarification",
            title: "Planner needs clarification",
            message: plan.userMessage.isEmpty ? "I need one more detail before I can run this safely." : plan.userMessage,
            missingSlots: plan.missingSlots.isEmpty ? ["plannerConfidence"] : plan.missingSlots,
            options: fallbackOptions,
            recommendedOptionID: fallbackOptions.first?.id,
            freeformAllowed: true,
            reason: plan.ambiguities.first ?? ""
        )
    }
}

private struct ToolPlannerCommandInput: Encodable {
    let prompt: String
    let outputRoot: String
    let workspaceRoot: String
    let allowedReadRoots: [String]
    let recentContext: [RecentContextItem]
    let activeContextID: String?
    let activeTask: TaskThread?
    let plan: ToolPlannerPlan?
    let allowSend: Bool
    let riskOverride: ToolPlannerRiskOverride?

    enum CodingKeys: String, CodingKey {
        case prompt
        case outputRoot
        case workspaceRoot
        case allowedReadRoots
        case recentContext = "recent_context"
        case activeContextID = "active_context_id"
        case activeTask = "active_task"
        case plan
        case allowSend
        case riskOverride
    }
}

private func recentContext(from task: PreparedTask) -> [RecentContextItem] {
    guard
        let encoded = task.metadata["recentContextJSON"],
        let data = encoded.data(using: .utf8),
        let items = try? JSONDecoder().decode([RecentContextItem].self, from: data)
    else {
        return []
    }
    return items
}

private func activeTask(from task: PreparedTask) -> TaskThread? {
    guard
        let encoded = task.metadata["activeTaskJSON"],
        let data = encoded.data(using: .utf8)
    else {
        return nil
    }
    return try? JSONDecoder().decode(TaskThread.self, from: data)
}

private func describeDecodingError(_ error: Error) -> String {
    if let agentError = error as? AgentError {
        return agentError.localizedDescription
    }
    guard let decodingError = error as? DecodingError else {
        return error.localizedDescription
    }

    func path(_ codingPath: [CodingKey]) -> String {
        let value = codingPath.map(\.stringValue).joined(separator: ".")
        return value.isEmpty ? "<root>" : value
    }

    switch decodingError {
    case let .keyNotFound(key, context):
        let parent = path(context.codingPath)
        return "missing key \(key.stringValue) at \(parent): \(context.debugDescription)"
    case let .typeMismatch(type, context):
        return "type mismatch for \(type) at \(path(context.codingPath)): \(context.debugDescription)"
    case let .valueNotFound(type, context):
        return "missing value for \(type) at \(path(context.codingPath)): \(context.debugDescription)"
    case let .dataCorrupted(context):
        return "data corrupted at \(path(context.codingPath)): \(context.debugDescription)"
    @unknown default:
        return decodingError.localizedDescription
    }
}

private func preview(_ value: String, limit: Int = 700) -> String {
    let collapsed = value
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: "\r", with: "\\r")
    guard collapsed.count > limit else { return collapsed }
    let end = collapsed.index(collapsed.startIndex, offsetBy: limit)
    return String(collapsed[..<end]) + "...<truncated>"
}

private struct ToolPlannerEnvelope: Decodable {
    let plan: ToolPlannerPlan?
    let error: String?
}

private struct ToolPlannerCommandEvent: Decodable {
    let kind: String
    let stage: String?
    let message: String
    let progress: Double
    let artifactPaths: [String]
    let contextItems: [RecentContextItem]

    enum CodingKeys: String, CodingKey {
        case kind
        case stage
        case message
        case progress
        case artifactPaths
        case contextItems
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try container.decode(String.self, forKey: .kind)
        self.stage = try container.decodeIfPresent(String.self, forKey: .stage)
        self.message = try container.decode(String.self, forKey: .message)
        self.progress = try container.decodeIfPresent(Double.self, forKey: .progress) ?? 0
        self.artifactPaths = try container.decodeIfPresent([String].self, forKey: .artifactPaths) ?? []
        self.contextItems = try container.decodeIfPresent([RecentContextItem].self, forKey: .contextItems) ?? []
    }

    var taskEventKind: TaskEventKind {
        switch kind {
        case "started":
            return .started
        case "stageChanged":
            return .stageChanged
        case "progress":
            return .progress
        case "answer":
            return .answer
        case "verificationPassed":
            return .verificationPassed
        case "verificationFailed":
            return .verificationFailed
        case "confirmationRequired":
            return .confirmationRequired
        case "contextUpdated":
            return .contextUpdated
        case "completed":
            return .completed
        default:
            return .log
        }
    }
}

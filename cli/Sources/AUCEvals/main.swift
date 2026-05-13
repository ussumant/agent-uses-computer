import AgentCore
import Foundation

@main
struct AUCEvalsCommand {
    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            let fixtureURL = try fixtureURL(from: arguments)
            let mode = try EvalMode(arguments: arguments)
            let suite = try EvalSuite.load(from: fixtureURL)
            let report = try await EvalRunner(suite: suite, mode: mode).run()
            print(report.consoleSummary)

            if report.failedCount > 0 {
                Foundation.exit(1)
            }
        } catch {
            fputs("AUCEvals failed: \(error.localizedDescription)\n", stderr)
            Foundation.exit(1)
        }
    }

    private static func fixtureURL(from arguments: [String]) throws -> URL {
        if let explicit = optionValue("--fixtures", in: arguments) {
            return URL(fileURLWithPath: explicit).standardizedFileURL
        }

        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let candidates = [
            cwd.appendingPathComponent("Evals/agent-loop-evals.json"),
            cwd.appendingPathComponent("cli/Evals/agent-loop-evals.json")
        ]
        if let candidate = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            return candidate.standardizedFileURL
        }
        throw EvalError("Could not find Evals/agent-loop-evals.json. Run from repo root or cli/, or pass --fixtures <path>.")
    }

    fileprivate static func optionValue(_ option: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: option), arguments.indices.contains(index + 1) else {
            return nil
        }
        return arguments[index + 1]
    }
}

private enum EvalMode: String {
    case fast
    case model
    case live

    init(arguments: [String]) throws {
        let value = AUCEvalsCommand.optionValue("--mode", in: arguments) ?? "fast"
        guard let mode = EvalMode(rawValue: value) else {
            throw EvalError("Unknown eval mode `\(value)`. Use fast, model, or live.")
        }
        self = mode
    }
}

private struct EvalSuite: Decodable {
    let version: Int
    let cases: [EvalCase]

    static func load(from url: URL) throws -> EvalSuite {
        let data = try Data(contentsOf: url)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(EvalSuite.self, from: data)
    }
}

private struct EvalCase: Decodable {
    let id: String
    let description: String
    let prompt: String
    let contextItems: [EvalContextItem]?
    let openAIResponses: [JSONValue]
    let tools: [String: EvalToolDefinition]
    let expect: EvalExpectations
}

private struct EvalExpectations: Decodable {
    let toolCalls: [String]?
    let forbiddenToolCalls: [String]?
    let answerContains: String?
    let awaitingConfirmation: Bool?
    let finalStatus: AgentFinalStatus?
    let confirmationContains: [String: String]?
    let artifactSuffixes: [String]?
    let contextLabels: [String]?
    let eventStages: [String]?
    let effectKinds: [String]?
    let activeArtifactSuffix: String?
    let errorContains: String?
}

private struct EvalToolDefinition: Decodable {
    let displayMessage: String
    let status: String?
    let structuredData: [String: JSONValue]?
    let artifacts: [EvalArtifact]?
    let contextItems: [EvalContextItem]?
    let requiresConfirmation: Bool?
    let confirmationPayload: [String: String]?
}

private struct EvalArtifact: Decodable {
    let path: String
    let contents: String?
}

private struct EvalContextItem: Decodable {
    let id: String?
    let kind: RecentContextKind
    let label: String
    let value: String
    let path: String?
    let source: String?
    let supportedActions: [String]?
    let isActive: Bool?

    func makeItem(root: URL, outputRoot: URL, workspaceRoot: URL) -> RecentContextItem {
        let resolvedPath = path.map {
            resolvePlaceholders($0, root: root, outputRoot: outputRoot, workspaceRoot: workspaceRoot)
        }
        let resolvedValue = resolvePlaceholders(value, root: root, outputRoot: outputRoot, workspaceRoot: workspaceRoot)
        return RecentContextItem(
            id: id ?? "\(kind.rawValue):\(resolvedValue)",
            kind: kind,
            label: label,
            value: resolvedValue,
            path: resolvedPath,
            source: source ?? "auc eval fixture",
            confidence: 0.95,
            supportedActions: supportedActions ?? [],
            isActive: isActive ?? false
        )
    }
}

private struct EvalReport {
    let mode: EvalMode
    let results: [EvalResult]

    var failedCount: Int {
        results.filter { !$0.passed }.count
    }

    var consoleSummary: String {
        var lines: [String] = []
        lines.append("AUC agent-loop evals [\(mode.rawValue)]")
        lines.append("Passed \(results.count - failedCount)/\(results.count)")
        for result in results {
            lines.append("\(result.passed ? "PASS" : "FAIL") \(result.id) - \(result.description)")
            if !result.failures.isEmpty {
                for failure in result.failures {
                    lines.append("  - \(failure)")
                }
            }
            if !result.toolCalls.isEmpty {
                lines.append("  tools: \(result.toolCalls.joined(separator: " -> "))")
            }
        }
        return lines.joined(separator: "\n")
    }
}

private struct EvalResult {
    let id: String
    let description: String
    let passed: Bool
    let failures: [String]
    let toolCalls: [String]
}

private final class EvalRunner {
    private let suite: EvalSuite
    private let mode: EvalMode

    init(suite: EvalSuite, mode: EvalMode) {
        self.suite = suite
        self.mode = mode
    }

    func run() async throws -> EvalReport {
        var results: [EvalResult] = []
        for testCase in suite.cases {
            results.append(try await run(testCase))
        }
        return EvalReport(mode: mode, results: results)
    }

    private func run(_ testCase: EvalCase) async throws -> EvalResult {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AUCEvals-\(testCase.id)-\(UUID().uuidString)", isDirectory: true)
        let outputRoot = root.appendingPathComponent("Outputs", isDirectory: true)
        let workspaceRoot = root.appendingPathComponent("workspace", isDirectory: true)
        try FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: workspaceRoot, withIntermediateDirectories: true)

        let recorder = EvalToolRecorder()
        let fixtureTools = testCase.tools.map { name, definition in
            EvalTool(name: name, definition: definition, recorder: recorder, root: root, outputRoot: outputRoot, workspaceRoot: workspaceRoot)
        }
        let tools: [any AUCTool]
        let session: URLSession
        let apiKeyProvider: () -> String?
        switch mode {
        case .fast:
            tools = fixtureTools
            session = MockOpenAISession.make(responses: try testCase.openAIResponses.map(jsonData))
            apiKeyProvider = { "eval-key" }
        case .model:
            tools = fixtureTools
            session = .shared
            apiKeyProvider = evalAPIKey
        case .live:
            tools = AUCToolRegistry.defaultTools().map {
                RecordingAUCTool(wrapped: $0, recorder: recorder)
            }
            session = .shared
            apiKeyProvider = evalAPIKey
        }
        let executor = OpenAIAgentOrchestrator(
            endpoint: mode == .fast
                ? URL(string: "https://auc-evals.local/responses")!
                : URL(string: "https://api.openai.com/v1/responses")!,
            session: session,
            tools: tools,
            apiKeyProvider: apiKeyProvider
        )
        let context = AgentContext.live(stateRoot: root)
        let store = TaskRecordStore.live(context: context)
        var events: [TaskEvent] = []
        let contextItems = (testCase.contextItems ?? []).map {
            $0.makeItem(root: root, outputRoot: outputRoot, workspaceRoot: workspaceRoot)
        }
        let taskID = UUID()
        let request = OpenCodeExecutionRequest(
            taskID: taskID,
            prompt: testCase.prompt,
            workingDirectory: workspaceRoot,
            outputRoot: outputRoot,
            contextItems: contextItems
        )

        var result: RuntimeExecutionResult?
        var thrownError: Error?
        do {
            result = try await executor.execute(request: request, context: context, store: store) { event in
                events.append(event)
            }
        } catch {
            thrownError = error
        }

        var failures: [String] = []
        let calls = recorder.snapshot()
        let expected = testCase.expect

        if let expectedCalls = expected.toolCalls, calls.map(\.name) != expectedCalls {
            failures.append("expected tools \(expectedCalls), got \(calls.map(\.name))")
        }
        if let forbidden = expected.forbiddenToolCalls {
            let actual = Set(calls.map(\.name))
            for name in forbidden where actual.contains(name) {
                failures.append("forbidden tool was called: \(name)")
            }
        }
        if let expectedError = expected.errorContains {
            let actual = thrownError.map { String(describing: $0) } ?? ""
            if !actual.localizedCaseInsensitiveContains(expectedError) {
                failures.append("expected error containing `\(expectedError)`, got `\(actual.isEmpty ? "no error" : actual)`")
            }
        } else if let thrownError {
            failures.append("unexpected error: \(thrownError)")
        }
        if let answerContains = expected.answerContains {
            let answer = result?.answer ?? ""
            if !answer.localizedCaseInsensitiveContains(answerContains) {
                failures.append("expected answer containing `\(answerContains)`, got `\(answer)`")
            }
        }
        if let awaiting = expected.awaitingConfirmation, result?.awaitingConfirmation != awaiting {
            failures.append("expected awaitingConfirmation=\(awaiting), got \(String(describing: result?.awaitingConfirmation))")
        }
        if let finalStatus = expected.finalStatus, result?.finalStatus != finalStatus {
            failures.append("expected finalStatus=\(finalStatus.rawValue), got \(result?.finalStatus.rawValue ?? "nil")")
        }
        if let confirmation = expected.confirmationContains {
            let mergedPayload = events
                .filter { $0.kind == .confirmationRequired }
                .reduce(into: [String: String]()) { partial, event in
                    partial.merge(event.metadata) { _, new in new }
                }
            for (key, value) in confirmation where mergedPayload[key] != value {
                failures.append("expected confirmation \(key)=\(value), got \(mergedPayload[key] ?? "nil")")
            }
        }
        if let suffixes = expected.artifactSuffixes {
            let artifactPaths = result?.artifacts.map(\.path) ?? []
            for suffix in suffixes where !artifactPaths.contains(where: { $0.hasSuffix(suffix) }) {
                failures.append("expected artifact suffix `\(suffix)`, got \(artifactPaths)")
            }
        }
        if let labels = expected.contextLabels {
            let actualLabels = result?.contextItems.map(\.label) ?? []
            for label in labels where !actualLabels.contains(label) {
                failures.append("expected context label `\(label)`, got \(actualLabels)")
            }
        }
        if let stages = expected.eventStages {
            let actualStages = events.compactMap(\.stage)
            for stage in stages where !actualStages.contains(stage) {
                failures.append("expected event stage `\(stage)`, got \(actualStages)")
            }
        }
        if expected.effectKinds != nil || expected.activeArtifactSuffix != nil {
            let stateURL = outputRoot.appendingPathComponent("agent-runs/\(taskID.uuidString).json")
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let state: AgentSessionState?
            if FileManager.default.fileExists(atPath: stateURL.path) {
                state = try? decoder.decode(AgentSessionState.self, from: Data(contentsOf: stateURL))
            } else {
                state = nil
            }
            if let effectKinds = expected.effectKinds {
                let actual = state?.effects.map(\.kind) ?? []
                for kind in effectKinds where !actual.contains(kind) {
                    failures.append("expected effect kind `\(kind)`, got \(actual)")
                }
            }
            if let suffix = expected.activeArtifactSuffix {
                let actual = state?.activeSlots.activeArtifact ?? ""
                if !actual.hasSuffix(suffix) {
                    failures.append("expected activeArtifact suffix `\(suffix)`, got `\(actual)`")
                }
            }
        }

        try? FileManager.default.removeItem(at: root)
        return EvalResult(
            id: testCase.id,
            description: testCase.description,
            passed: failures.isEmpty,
            failures: failures,
            toolCalls: calls.map(\.name)
        )
    }
}

private func evalAPIKey() -> String? {
    let environment = ProcessInfo.processInfo.environment
    return environment["AUC_EVAL_OPENAI_API_KEY"]
        ?? environment["OPENAI_API_KEY"]
        ?? PlannerCredentialStore.configuredOpenAIAPIKey()
}

private struct EvalToolCall {
    let name: String
    let input: [String: JSONValue]
}

private final class EvalToolRecorder {
    private let lock = NSLock()
    private var calls: [EvalToolCall] = []

    func record(name: String, input: [String: JSONValue]) {
        lock.lock()
        calls.append(EvalToolCall(name: name, input: input))
        lock.unlock()
    }

    func snapshot() -> [EvalToolCall] {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }
}

private struct EvalTool: AUCTool {
    let name: String
    let definition: EvalToolDefinition
    let recorder: EvalToolRecorder
    let root: URL
    let outputRoot: URL
    let workspaceRoot: URL

    var description: String { "Eval tool \(name)" }
    var inputSchema: [String: Any] {
        [
            "type": "object",
            "properties": [:],
            "additionalProperties": true
        ]
    }
    var risk: AUCToolRisk {
        definition.requiresConfirmation == true ? .confirmationRequired : .low
    }

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        recorder.record(name: name, input: input)
        let artifacts = try (definition.artifacts ?? []).map { artifact in
            let path = resolvePlaceholders(artifact.path, root: root, outputRoot: outputRoot, workspaceRoot: workspaceRoot)
            let url = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data((artifact.contents ?? "eval artifact").utf8).write(to: url)
            return url
        }
        let contextItems = (definition.contextItems ?? []).map {
            $0.makeItem(root: root, outputRoot: outputRoot, workspaceRoot: workspaceRoot)
        }
        return ToolResult(
            status: definition.status ?? "ok",
            displayMessage: definition.displayMessage,
            structuredData: definition.structuredData ?? [:],
            artifacts: artifacts,
            contextItems: contextItems,
            requiresConfirmation: definition.requiresConfirmation ?? false,
            confirmationPayload: definition.confirmationPayload ?? [:]
        )
    }
}

private struct RecordingAUCTool: AUCTool {
    let wrapped: any AUCTool
    let recorder: EvalToolRecorder

    var name: String { wrapped.name }
    var description: String { wrapped.description }
    var inputSchema: [String: Any] { wrapped.inputSchema }
    var risk: AUCToolRisk { wrapped.risk }

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        recorder.record(name: name, input: input)
        return try await wrapped.execute(input: input, context: context)
    }
}

private enum MockOpenAISession {
    static func make(responses: [Data]) -> URLSession {
        MockOpenAIURLProtocol.responses = responses
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockOpenAIURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private final class MockOpenAIURLProtocol: URLProtocol {
    static var responses: [Data] = []

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let data = Self.responses.isEmpty ? Data(#"{"output":[]}"#.utf8) : Self.responses.removeFirst()
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://auc-evals.local/responses")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func jsonData(_ value: JSONValue) throws -> Data {
    try JSONEncoder().encode(value)
}

private func resolvePlaceholders(_ raw: String, root: URL, outputRoot: URL, workspaceRoot: URL) -> String {
    raw
        .replacingOccurrences(of: "$ROOT", with: root.path)
        .replacingOccurrences(of: "$OUTPUT", with: outputRoot.path)
        .replacingOccurrences(of: "$WORKSPACE", with: workspaceRoot.path)
}

private struct EvalError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? {
        message
    }
}

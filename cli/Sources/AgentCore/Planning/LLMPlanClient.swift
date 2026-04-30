import Foundation

public struct LLMPlanDraft: Codable, Equatable {
    public let intentAnalysis: IntentAnalysis
    public let executionPlan: ExecutionPlan

    public init(intentAnalysis: IntentAnalysis, executionPlan: ExecutionPlan) {
        self.intentAnalysis = intentAnalysis
        self.executionPlan = executionPlan
    }
}

public struct LLMPlanningContext: Equatable {
    public let outputRoot: String
    public let workspaceRoot: String
    public let timestamp: String

    public init(outputRoot: String, workspaceRoot: String, timestamp: String) {
        self.outputRoot = outputRoot
        self.workspaceRoot = workspaceRoot
        self.timestamp = timestamp
    }
}

public protocol LLMPlanClient {
    func draftPlan(
        prompt: String,
        actionRegistry: ActionRegistry,
        planningContext: LLMPlanningContext
    ) async throws -> LLMPlanDraft
}

public final class OpenAIPlanClient: LLMPlanClient {
    private let apiKey: String
    private let model: String
    private let endpoint: URL
    private let session: URLSession

    public init(
        apiKey: String,
        model: String = ProcessInfo.processInfo.environment["OPENAI_MODEL"] ?? "gpt-4o-mini",
        endpoint: URL = URL(string: "https://api.openai.com/v1/responses")!,
        session: URLSession = .shared
    ) {
        self.apiKey = apiKey
        self.model = model
        self.endpoint = endpoint
        self.session = session
    }

    public static func fromEnvironment() -> OpenAIPlanClient? {
        guard let apiKey = ProcessInfo.processInfo.environment["OPENAI_API_KEY"], !apiKey.isEmpty else {
            return nil
        }
        return OpenAIPlanClient(apiKey: apiKey)
    }

    public func draftPlan(
        prompt: String,
        actionRegistry: ActionRegistry,
        planningContext: LLMPlanningContext
    ) async throws -> LLMPlanDraft {
        let systemPrompt = """
        You draft safe macOS file workflow plans. Return JSON only through the provided schema.
        You may only use these action ids: \(actionRegistry.actionIDs.joined(separator: ", ")).
        Never create rename, move, delete, shell, terminal, browser, email, message, or source-folder write steps.
        Writes must be represented as full paths under this managed output root: \(planningContext.outputRoot).
        Workspace scratch paths, if needed, must be under: \(planningContext.workspaceRoot).
        Use this timestamp in generated output filenames when useful: \(planningContext.timestamp).
        If the user intent is missing a folder or a clear action, set recommendedAction to clarify and include missingSlots.
        """

        let body: [String: Any] = [
            "model": model,
            "input": [
                [
                    "role": "system",
                    "content": [
                        ["type": "input_text", "text": systemPrompt]
                    ]
                ],
                [
                    "role": "user",
                    "content": [
                        ["type": "input_text", "text": prompt]
                    ]
                ]
            ],
            "text": [
                "format": [
                    "type": "json_schema",
                    "name": "agent_file_workflow_plan",
                    "strict": true,
                    "schema": Self.responseSchema
                ]
            ]
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200..<300).contains(httpResponse.statusCode) {
            let message = String(data: data, encoding: .utf8) ?? "OpenAI request failed."
            throw AgentError.executionFailed("Planner request failed: \(message)")
        }

        let envelope = try JSONDecoder().decode(ResponsesEnvelope.self, from: data)
        guard let text = envelope.outputText else {
            throw AgentError.executionFailed("Planner response did not include structured output text.")
        }

        let draftData = Data(text.utf8)
        return try JSONDecoder().decode(LLMPlanDraft.self, from: draftData)
    }

    private static let nullableString: [String: Any] = [
        "anyOf": [
            ["type": "string"],
            ["type": "null"]
        ]
    ]

    private static let nullableInteger: [String: Any] = [
        "anyOf": [
            ["type": "integer"],
            ["type": "null"]
        ]
    ]

    private static let nullableNumber: [String: Any] = [
        "anyOf": [
            ["type": "number"],
            ["type": "null"]
        ]
    ]

    private static let nullableBool: [String: Any] = [
        "anyOf": [
            ["type": "boolean"],
            ["type": "null"]
        ]
    ]

    private static let nullableStringArray: [String: Any] = [
        "anyOf": [
            ["type": "array", "items": ["type": "string"]],
            ["type": "null"]
        ]
    ]

    private static let responseSchema: [String: Any] = [
        "type": "object",
        "additionalProperties": false,
        "required": ["intentAnalysis", "executionPlan"],
        "properties": [
            "intentAnalysis": [
                "type": "object",
                "additionalProperties": false,
                "required": [
                    "originalPrompt",
                    "normalizedIntent",
                    "category",
                    "confidence",
                    "confidenceBand",
                    "missingSlots",
                    "riskLevel",
                    "reasons",
                    "recommendedAction"
                ],
                "properties": [
                    "originalPrompt": ["type": "string"],
                    "normalizedIntent": ["type": "string"],
                    "category": ["type": "string", "enum": ["fileWorkflow", "unsupported"]],
                    "confidence": ["type": "number"],
                    "confidenceBand": ["type": "string", "enum": ["high", "medium", "low"]],
                    "missingSlots": ["type": "array", "items": ["type": "string"]],
                    "riskLevel": ["type": "string", "enum": ["low", "medium", "high", "blocked"]],
                    "reasons": ["type": "array", "items": ["type": "string"]],
                    "recommendedAction": ["type": "string", "enum": ["run", "clarify", "unsupported"]]
                ]
            ],
            "executionPlan": [
                "type": "object",
                "additionalProperties": false,
                "required": ["title", "summary", "steps", "expectedOutputs", "verifierExpectations", "riskNotes"],
                "properties": [
                    "title": ["type": "string"],
                    "summary": ["type": "string"],
                    "steps": [
                        "type": "array",
                        "items": [
                            "type": "object",
                            "additionalProperties": false,
                            "required": ["id", "title", "actionID", "arguments", "expectedResult"],
                            "properties": [
                                "id": ["type": "string"],
                                "title": ["type": "string"],
                                "actionID": [
                                    "type": "string",
                                    "enum": [
                                        "listFiles",
                                        "filterFiles",
                                        "sortFiles",
                                        "selectFiles",
                                        "zipFiles",
                                        "convertDocxToPdf",
                                        "writeMarkdownSummary",
                                        "writeJSONSummary",
                                        "revealPath"
                                    ]
                                ],
                                "arguments": [
                                    "type": "object",
                                    "additionalProperties": false,
                                    "required": [
                                        "folderPath",
                                        "outputPath",
                                        "outputDirectory",
                                        "path",
                                        "extension",
                                        "extensions",
                                        "minBytes",
                                        "recursive",
                                        "sortBy",
                                        "descending",
                                        "count",
                                        "filesKey",
                                        "groupBy",
                                        "title",
                                        "format"
                                    ],
                                    "properties": [
                                        "folderPath": nullableString,
                                        "outputPath": nullableString,
                                        "outputDirectory": nullableString,
                                        "path": nullableString,
                                        "extension": nullableString,
                                        "extensions": nullableStringArray,
                                        "minBytes": nullableInteger,
                                        "recursive": nullableBool,
                                        "sortBy": [
                                            "anyOf": [
                                                ["type": "string", "enum": ["size", "name", "extension", "path"]],
                                                ["type": "null"]
                                            ]
                                        ],
                                        "descending": nullableBool,
                                        "count": nullableInteger,
                                        "filesKey": nullableString,
                                        "groupBy": [
                                            "anyOf": [
                                                ["type": "string", "enum": ["extension"]],
                                                ["type": "null"]
                                            ]
                                        ],
                                        "title": nullableString,
                                        "format": [
                                            "anyOf": [
                                                ["type": "string", "enum": ["markdown", "json"]],
                                                ["type": "null"]
                                            ]
                                        ]
                                    ]
                                ],
                                "expectedResult": ["type": "string"]
                            ]
                        ]
                    ],
                    "expectedOutputs": ["type": "array", "items": ["type": "string"]],
                    "verifierExpectations": ["type": "array", "items": ["type": "string"]],
                    "riskNotes": ["type": "array", "items": ["type": "string"]]
                ]
            ]
        ]
    ]
}

private struct ResponsesEnvelope: Decodable {
    let output: [ResponseOutputItem]

    var outputText: String? {
        for item in output {
            for content in item.content ?? [] where content.type == "output_text" {
                if let text = content.text {
                    return text
                }
            }
        }
        return nil
    }
}

private struct ResponseOutputItem: Decodable {
    let content: [ResponseOutputContent]?
}

private struct ResponseOutputContent: Decodable {
    let type: String
    let text: String?
}

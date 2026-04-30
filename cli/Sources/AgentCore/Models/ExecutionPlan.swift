import Foundation

public struct ExecutionPlan: Codable, Equatable {
    public let title: String
    public let summary: String
    public let steps: [PlanStep]
    public let expectedOutputs: [String]
    public let verifierExpectations: [String]
    public let riskNotes: [String]

    public init(
        title: String,
        summary: String,
        steps: [PlanStep],
        expectedOutputs: [String] = [],
        verifierExpectations: [String] = [],
        riskNotes: [String] = []
    ) {
        self.title = title
        self.summary = summary
        self.steps = steps
        self.expectedOutputs = expectedOutputs
        self.verifierExpectations = verifierExpectations
        self.riskNotes = riskNotes
    }
}

public struct PlanStep: Identifiable, Codable, Equatable {
    public let id: String
    public let title: String
    public let actionID: String
    public let arguments: [String: JSONValue]
    public let expectedResult: String

    public init(
        id: String,
        title: String,
        actionID: String,
        arguments: [String: JSONValue] = [:],
        expectedResult: String
    ) {
        self.id = id
        self.title = title
        self.actionID = actionID
        self.arguments = arguments.removingNullValues
        self.expectedResult = expectedResult
    }
}

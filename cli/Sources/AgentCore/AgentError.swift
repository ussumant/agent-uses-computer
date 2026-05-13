import Foundation

public enum AgentError: Error, Equatable {
    case unsupportedPrompt
    case unsupportedPromptWithSuggestion(String)
    case invalidPrompt(String)
    case invalidPath(String)
    case pathNotAllowed(String)
    case missingDependency(String)
    case executionFailed(String)
    case verificationFailed(String)
}

extension AgentError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unsupportedPrompt:
            "No verified planner workflow for that task yet."
        case let .unsupportedPromptWithSuggestion(message):
            message
        case let .invalidPrompt(message),
             let .invalidPath(message),
             let .pathNotAllowed(message),
             let .missingDependency(message),
             let .executionFailed(message),
             let .verificationFailed(message):
            message
        }
    }
}

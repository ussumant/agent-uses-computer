import Foundation

public struct RecipeDescriptor: Equatable {
    public let name: String
    public let displayName: String
    public let summary: String
    public let examples: [String]
    public let intentKeywords: [String]
    public let missingParameterMessage: String

    public init(
        name: String,
        displayName: String,
        summary: String,
        examples: [String],
        intentKeywords: [String],
        missingParameterMessage: String
    ) {
        self.name = name
        self.displayName = displayName
        self.summary = summary
        self.examples = examples
        self.intentKeywords = intentKeywords
        self.missingParameterMessage = missingParameterMessage
    }

    public func guidance(for prompt: String) -> RecipePromptGuidance? {
        let normalizedPrompt = prompt.lowercased()
        let score = intentKeywords.reduce(0) { count, keyword in
            normalizedPrompt.contains(keyword.lowercased()) ? count + 1 : count
        }

        guard score > 0 else {
            return nil
        }

        let example = examples.first ?? ""
        let message = """
        No verified recipe matched that exact prompt. I can \(summary). \(missingParameterMessage) Try: \(example)
        """
        return RecipePromptGuidance(recipeName: name, message: message, score: score)
    }
}

public struct RecipePromptGuidance: Equatable {
    public let recipeName: String
    public let message: String
    public let score: Int
}

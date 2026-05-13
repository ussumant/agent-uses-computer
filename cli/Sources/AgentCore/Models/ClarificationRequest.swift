import Foundation

public enum ClarificationOptionKind: String, Equatable {
    case appendToPrompt
    case replacePrompt
    case chooseFolder
}

public struct ClarificationOption: Identifiable, Equatable {
    public let id: String
    public let label: String
    public let detail: String
    public let appendText: String?
    public let replacementPrompt: String?
    public let isRecommended: Bool
    public let kind: ClarificationOptionKind

    public init(
        id: String,
        label: String,
        detail: String = "",
        appendText: String? = nil,
        replacementPrompt: String? = nil,
        isRecommended: Bool = false,
        kind: ClarificationOptionKind = .appendToPrompt
    ) {
        self.id = id
        self.label = label
        self.detail = detail
        self.appendText = appendText
        self.replacementPrompt = replacementPrompt
        self.isRecommended = isRecommended
        self.kind = kind
    }
}

public struct ClarificationRequest: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let message: String
    public let missingSlots: [String]
    public let options: [ClarificationOption]
    public let recommendedOptionID: String?
    public let freeformAllowed: Bool
    public let reason: String

    public init(
        id: String,
        title: String,
        message: String,
        missingSlots: [String],
        options: [ClarificationOption],
        recommendedOptionID: String? = nil,
        freeformAllowed: Bool = true,
        reason: String = ""
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.missingSlots = missingSlots
        self.options = options
        self.recommendedOptionID = recommendedOptionID
        self.freeformAllowed = freeformAllowed
        self.reason = reason
    }
}

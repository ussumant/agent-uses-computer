import Foundation

public enum ClarificationOptionKind: String, Equatable {
    case appendToPrompt
    case chooseFolder
}

public struct ClarificationOption: Identifiable, Equatable {
    public let id: String
    public let label: String
    public let detail: String
    public let appendText: String?
    public let kind: ClarificationOptionKind

    public init(
        id: String,
        label: String,
        detail: String = "",
        appendText: String? = nil,
        kind: ClarificationOptionKind = .appendToPrompt
    ) {
        self.id = id
        self.label = label
        self.detail = detail
        self.appendText = appendText
        self.kind = kind
    }
}

public struct ClarificationRequest: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let message: String
    public let missingSlots: [String]
    public let options: [ClarificationOption]

    public init(
        id: String,
        title: String,
        message: String,
        missingSlots: [String],
        options: [ClarificationOption]
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.missingSlots = missingSlots
        self.options = options
    }
}

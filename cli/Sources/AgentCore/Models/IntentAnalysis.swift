import Foundation

public enum IntentConfidenceBand: String, Codable, Equatable {
    case high
    case medium
    case low

    public static func band(for confidence: Double) -> IntentConfidenceBand {
        if confidence >= 0.85 {
            return .high
        }
        if confidence >= 0.55 {
            return .medium
        }
        return .low
    }
}

public enum IntentCategory: String, Codable, Equatable {
    case v1Recipe
    case fileWorkflow
    case mediaPlayback
    case visualExtraction
    case genericMacAction
    case toolPlanner
    case unsupported
}

public enum IntentRiskLevel: String, Codable, Equatable {
    case low
    case medium
    case high
    case blocked
}

public enum IntentRecommendedAction: String, Codable, Equatable {
    case run
    case clarify
    case unsupported
}

public struct IntentAnalysis: Codable, Equatable {
    public let originalPrompt: String
    public let normalizedIntent: String
    public let category: IntentCategory
    public let confidence: Double
    public let confidenceBand: IntentConfidenceBand
    public let missingSlots: [String]
    public let riskLevel: IntentRiskLevel
    public let reasons: [String]
    public let recommendedAction: IntentRecommendedAction

    public init(
        originalPrompt: String,
        normalizedIntent: String,
        category: IntentCategory,
        confidence: Double,
        confidenceBand: IntentConfidenceBand? = nil,
        missingSlots: [String] = [],
        riskLevel: IntentRiskLevel,
        reasons: [String],
        recommendedAction: IntentRecommendedAction
    ) {
        let clampedConfidence = min(max(confidence, 0.0), 1.0)
        self.originalPrompt = originalPrompt
        self.normalizedIntent = normalizedIntent
        self.category = category
        self.confidence = clampedConfidence
        self.confidenceBand = confidenceBand ?? IntentConfidenceBand.band(for: clampedConfidence)
        self.missingSlots = missingSlots
        self.riskLevel = riskLevel
        self.reasons = reasons
        self.recommendedAction = recommendedAction
    }

    public var canExecute: Bool {
        if category == .toolPlanner {
            return confidence >= 0.50
                && missingSlots.isEmpty
                && riskLevel != .high
                && riskLevel != .blocked
                && recommendedAction == .run
        }

        return confidenceBand == .high
            && missingSlots.isEmpty
            && riskLevel != .high
            && riskLevel != .blocked
            && recommendedAction == .run
    }

    public static func highConfidence(
        prompt: String,
        normalizedIntent: String,
        category: IntentCategory,
        reasons: [String],
        riskLevel: IntentRiskLevel = .low
    ) -> IntentAnalysis {
        IntentAnalysis(
            originalPrompt: prompt,
            normalizedIntent: normalizedIntent,
            category: category,
            confidence: 0.96,
            riskLevel: riskLevel,
            reasons: reasons,
            recommendedAction: .run
        )
    }
}

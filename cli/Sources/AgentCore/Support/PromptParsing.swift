import Foundation

enum PromptParsing {
    static func containsAny(_ values: [String], in prompt: String) -> Bool {
        let normalized = prompt.lowercased()
        return values.contains { value in
            normalized.range(of: #"\b\#(NSRegularExpression.escapedPattern(for: value.lowercased()))\b"#, options: .regularExpression) != nil
                || normalized.contains(value.lowercased())
        }
    }

    static func matchCount(_ values: [String], in prompt: String) -> Int {
        let normalized = prompt.lowercased()
        return values.reduce(0) { count, value in
            normalized.contains(value.lowercased()) ? count + 1 : count
        }
    }

    static func integer(in prompt: String, default defaultValue: Int) -> Int {
        let pathStrippedPrompt = prompt.replacingOccurrences(
            of: #"("[^"]+"|'[^']+'|[~\/]\S+)"#,
            with: " ",
            options: .regularExpression
        )

        if let match = pathStrippedPrompt.range(of: #"\b\d+\b"#, options: .regularExpression) {
            return Int(pathStrippedPrompt[match]) ?? defaultValue
        }

        let words = [
            "one": 1,
            "two": 2,
            "three": 3,
            "four": 4,
            "five": 5,
            "six": 6,
            "seven": 7,
            "eight": 8,
            "nine": 9,
            "ten": 10
        ]

        let lowercased = pathStrippedPrompt.lowercased()
        for (word, value) in words {
            if lowercased.range(of: #"\b\#(word)\b"#, options: .regularExpression) != nil {
                return value
            }
        }

        return defaultValue
    }

    static func shortID(_ uuid: UUID) -> String {
        String(uuid.uuidString.prefix(8)).lowercased()
    }

    static func fileTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    static func metadataList(_ values: [String]) -> String {
        values.joined(separator: "\n")
    }

    static func listFromMetadata(_ value: String?) -> [String] {
        value?
            .split(separator: "\n")
            .map(String.init) ?? []
    }
}

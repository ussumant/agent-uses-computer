import Foundation

struct DemoReleaseConfig: Decodable, Equatable {
    let profile: String
    let releaseVersion: String?
    let seededOpenAIAPIKey: String?
    let demoBudgetLabel: String?

    var isOpenAIDemo: Bool {
        profile == "openai-demo"
    }

    var effectiveReleaseVersion: String {
        releaseVersion?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? releaseVersion!
            : "openai-demo"
    }

    var effectiveBudgetLabel: String {
        demoBudgetLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? demoBudgetLabel!
            : "$5 budget"
    }

    var trimmedSeededKey: String? {
        let key = seededOpenAIAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return key.isEmpty ? nil : key
    }

    static func load(bundle: Bundle = .main) -> DemoReleaseConfig? {
        guard let url = bundle.url(forResource: "DemoReleaseConfig", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(DemoReleaseConfig.self, from: data)
    }
}

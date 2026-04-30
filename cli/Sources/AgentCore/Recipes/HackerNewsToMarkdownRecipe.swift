import Foundation

public struct HackerNewsToMarkdownRecipe: Recipe {
    public let name = "HackerNewsToMarkdown"
    public let descriptor = RecipeDescriptor(
        name: "HackerNewsToMarkdown",
        displayName: "Hacker News to Markdown",
        summary: "open Hacker News, fetch top headlines, and save Markdown",
        examples: [
            "open Hacker News, grab the top 5 headlines, save to a Markdown file",
            "grab hacker news top stories",
            "make a markdown digest of HN",
            "save the HN front page to markdown",
            "get five hackernews links"
        ],
        intentKeywords: ["hacker news", "hackernews", "hn", "headline", "headlines", "markdown", ".md", "top stories", "digest", "front page"],
        missingParameterMessage: "Mention Hacker News or HN. Markdown output is the default for this recipe."
    )

    public init() {}

    public func prepare(prompt: String, context: AgentContext) throws -> PreparedTask? {
        let lowercased = prompt.lowercased()
        let mentionsHN = lowercased.contains("hacker news") || lowercased.contains("hackernews") || lowercased.contains("hn")
        let outputIntent = PromptParsing.containsAny(["headline", "headlines", "story", "stories", "link", "links", "front page", "top", "markdown", ".md", "digest", "save", "grab", "get", "fetch", "open"], in: prompt)
        guard mentionsHN, outputIntent else {
            return nil
        }

        let count = max(1, PromptParsing.integer(in: prompt, default: 5))
        let id = UUID()
        let stamp = PromptParsing.fileTimestamp(context.dateProvider())
        let output = context.outputRoot
            .appendingPathComponent("hacker-news-top-\(count)-\(stamp)-\(PromptParsing.shortID(id))")
            .appendingPathExtension("md")
        try context.pathPolicy.ensureAllowedOutput(output)

        return PreparedTask(
            id: id,
            recipeName: name,
            prompt: prompt,
            inputSummary: [
                "Source: https://news.ycombinator.com",
                "Headlines: \(count)"
            ],
            outputPaths: [output],
            dryRunSummary: [
                "Open Hacker News for visible demo feedback.",
                "Fetch top story metadata from the Hacker News Firebase API.",
                "Write \(count) Markdown links to \(output.path)."
            ],
            safetyWarnings: [
                "Will write one Markdown file under \(context.outputRoot.path)."
            ],
            stageLabels: ["Open Hacker News", "Fetch headlines", "Write Markdown", "Verify Markdown"],
            metadata: [
                "count": String(count),
                "outputPath": output.path
            ],
            createdAt: context.dateProvider()
        )
    }

    public func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL] {
        guard
            let countValue = task.metadata["count"].flatMap(Int.init),
            let outputPath = task.metadata["outputPath"]
        else {
            throw AgentError.executionFailed("Prepared task metadata is missing.")
        }

        let output = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        emit(TaskEvent(kind: .stageChanged, stage: "Open Hacker News", message: "Opening Hacker News", progress: 0.15))
        do {
            try context.urlPresenter.open(URL(string: "https://news.ycombinator.com")!)
        } catch {
            emit(TaskEvent(kind: .log, stage: "Open Hacker News", message: "Could not open browser, continuing with API fetch", progress: 0.2))
        }

        emit(TaskEvent(kind: .stageChanged, stage: "Fetch headlines", message: "Fetching top \(countValue) stories", progress: 0.35))
        let headlines = try await context.hackerNewsClient.topHeadlines(limit: countValue)

        emit(TaskEvent(kind: .stageChanged, stage: "Write Markdown", message: "Writing \(output.lastPathComponent)", progress: 0.7))
        let markdown = renderMarkdown(headlines: headlines, count: countValue, date: task.createdAt)
        try markdown.write(to: output, atomically: true, encoding: .utf8)

        emit(TaskEvent(kind: .stageChanged, stage: "Verify Markdown", message: "Checking Markdown links", progress: 0.85))
        try verifyMarkdown(output, expectedCount: countValue)

        emit(TaskEvent(
            kind: .verificationPassed,
            stage: "Verify Markdown",
            message: "Verified \(countValue) Markdown links",
            progress: 1.0,
            artifactPaths: [output]
        ))
        return [output]
    }

    private func renderMarkdown(headlines: [HNHeadline], count: Int, date: Date) -> String {
        var lines = [
            "# Hacker News Top \(count)",
            "",
            "Fetched: \(ISO8601DateFormatter().string(from: date))",
            ""
        ]

        for (index, headline) in headlines.enumerated() {
            lines.append("\(index + 1). [\(escapeMarkdown(headline.title))](\(headline.url.absoluteString))")
        }

        lines.append("")
        return lines.joined(separator: "\n")
    }

    private func escapeMarkdown(_ value: String) -> String {
        value
            .replacingOccurrences(of: "[", with: "\\[")
            .replacingOccurrences(of: "]", with: "\\]")
    }

    private func verifyMarkdown(_ file: URL, expectedCount: Int) throws {
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw AgentError.verificationFailed("Markdown file was not created: \(file.path)")
        }

        let contents = try String(contentsOf: file, encoding: .utf8)
        let urls = markdownLinkURLs(in: contents)

        guard urls.count == expectedCount else {
            throw AgentError.verificationFailed("Markdown contains \(urls.count) links, expected \(expectedCount).")
        }

        for url in urls {
            guard URL(string: url) != nil else {
                throw AgentError.verificationFailed("Markdown contains an invalid URL.")
            }
        }
    }

    private func markdownLinkURLs(in contents: String) -> [String] {
        contents
            .split(separator: "\n", omittingEmptySubsequences: false)
            .compactMap { line -> String? in
                let value = String(line)
                guard value.range(of: #"^\d+\. "#, options: .regularExpression) != nil else {
                    return nil
                }
                guard
                    let linkStart = value.firstIndex(of: "["),
                    let separator = value.range(of: "](", options: .backwards),
                    separator.lowerBound > linkStart,
                    let close = value[separator.upperBound...].lastIndex(of: ")")
                else {
                    return nil
                }

                return String(value[separator.upperBound..<close])
            }
    }
}

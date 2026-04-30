import Foundation
import XCTest
@testable import AgentCore

final class AgentCoreTests: XCTestCase {
    func testPathPolicyRejectsSystemFoldersAndAllowsManagedOutputs() throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)

        XCTAssertThrowsError(try context.pathPolicy.requireReadableFolder("/System"))

        let output = context.outputRoot.appendingPathComponent("result.zip")
        XCTAssertNoThrow(try context.pathPolicy.ensureAllowedOutput(output))

        let outside = root.appendingPathComponent("outside.txt")
        XCTAssertThrowsError(try context.pathPolicy.ensureAllowedOutput(outside))
    }

    func testLargestFilesZipCreatesVerifiedArchive() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Input", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try writeBytes(count: 10, to: input.appendingPathComponent("small.txt"))
        try writeBytes(count: 30, to: input.appendingPathComponent("medium.txt"))
        try writeBytes(count: 50, to: input.appendingPathComponent("large.txt"))
        try FileManager.default.createDirectory(at: input.appendingPathComponent("Nested", isDirectory: true), withIntermediateDirectories: true)
        try writeBytes(count: 40, to: input.appendingPathComponent("Nested/also-large.txt"))

        let runner = AgentRunner(context: makeContext(root: root))
        let task = try await runner.prepare(prompt: "find the 3 largest files in \(input.path) and zip them")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, "LargestFilesZip")
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })

        let archive = try XCTUnwrap(task.outputPaths.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.path))

        let result = try Process.runAndCapture("/usr/bin/unzip", arguments: ["-Z1", archive.path])
        XCTAssertEqual(result.terminationStatus, 0)
        let entries = Set(result.standardOutput.split(separator: "\n").map(String.init))
        XCTAssertEqual(entries, ["large.txt", "Nested/also-large.txt", "medium.txt"])
    }

    func testLargestFilesZipInfersZipAndDefaultCount() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try writeBytes(count: 10, to: input.appendingPathComponent("small.txt"))
        try writeBytes(count: 20, to: input.appendingPathComponent("medium.txt"))
        try writeBytes(count: 30, to: input.appendingPathComponent("large.txt"))

        let runner = AgentRunner(context: makeContext(root: root))
        let task = try await runner.prepare(prompt: "find the largest files in \(input.path)")

        XCTAssertEqual(task.recipeName, "LargestFilesZip")
        XCTAssertEqual(task.metadata["count"], "3")
        XCTAssertEqual(task.outputPaths.first?.pathExtension, "zip")
        XCTAssertTrue(task.dryRunSummary.contains { $0.contains("large.txt") })
    }

    func testLargestFilesZipHandlesVagueBiggestPrompt() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try writeBytes(count: 10, to: input.appendingPathComponent("a.txt"))
        try writeBytes(count: 20, to: input.appendingPathComponent("b.txt"))
        try writeBytes(count: 30, to: input.appendingPathComponent("c.txt"))

        let runner = AgentRunner(context: makeContext(root: root))
        let task = try await runner.prepare(prompt: "show me the biggest stuff in \(input.path)")

        XCTAssertEqual(task.recipeName, "LargestFilesZip")
        XCTAssertEqual(task.metadata["count"], "3")
    }

    func testPathPolicyUnderstandsMyDownloadsFolderPhrase() throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)

        XCTAssertEqual(
            context.pathPolicy.folderCandidate(in: "find the largest files in my Downloads folder"),
            "~/Downloads"
        )
    }

    func testDocxToPdfUsesMockConverterAndVerifiesPDFs() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try Data("fake-docx".utf8).write(to: input.appendingPathComponent("one.docx"))
        try Data("fake-docx".utf8).write(to: input.appendingPathComponent("two.docx"))
        try Data("ignore".utf8).write(to: input.appendingPathComponent("notes.txt"))

        let runner = AgentRunner(context: makeContext(root: root))
        let task = try await runner.prepare(prompt: "convert all .docx to .pdf in \(input.path)")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, "DocxToPdf")
        XCTAssertEqual(task.outputPaths.count, 2)
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })

        for pdf in task.outputPaths {
            let header = try Data(contentsOf: pdf).prefix(4)
            XCTAssertEqual(String(data: header, encoding: .utf8), "%PDF")
        }
    }

    func testDocxToPdfHandlesVagueWordDocsPrompt() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try Data("fake-docx".utf8).write(to: input.appendingPathComponent("brief.docx"))

        let runner = AgentRunner(context: makeContext(root: root))
        let task = try await runner.prepare(prompt: "turn my word docs in \(input.path) into PDFs")

        XCTAssertEqual(task.recipeName, "DocxToPdf")
        XCTAssertEqual(task.outputPaths.first?.lastPathComponent, "brief.pdf")
    }

    func testHackerNewsWritesVerifiedMarkdownFromFixtureClient() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root))

        let task = try await runner.prepare(prompt: "Open Hacker News, grab the top 5 headlines, save to a Markdown file")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, "HackerNewsToMarkdown")
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })

        let markdown = try String(contentsOf: XCTUnwrap(task.outputPaths.first), encoding: .utf8)
        XCTAssertTrue(markdown.contains("# Hacker News Top 5"))
        XCTAssertEqual(markdown.components(separatedBy: "](").count - 1, 5)
    }

    func testHackerNewsDefaultsToMarkdownForVagueDigestPrompt() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root))

        let task = try await runner.prepare(prompt: "grab hacker news top stories")

        XCTAssertEqual(task.recipeName, "HackerNewsToMarkdown")
        XCTAssertEqual(task.outputPaths.first?.pathExtension, "md")
    }

    func testUnsupportedPromptFailsBeforeExecution() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root))

        do {
            _ = try await runner.prepare(prompt: "reply to my latest email")
            XCTFail("Expected unsupported prompt")
        } catch AgentError.unsupportedPrompt {
            // Expected.
        } catch AgentError.unsupportedPromptWithSuggestion {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testGenericMacActionOpensExplicitURL() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root))

        let task = try await runner.prepare(prompt: "open https://example.com")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, "GenericMacAction")
        XCTAssertEqual(task.metadata["actionKind"], "openURL")
        XCTAssertEqual(task.metadata["targetURL"], "https://example.com")
        XCTAssertTrue(task.outputPaths.isEmpty)
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })
    }

    func testGenericMacActionSearchesWeb() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root))

        let task = try await runner.prepare(prompt: "search the web for Swift menu bar app")

        XCTAssertEqual(task.recipeName, "GenericMacAction")
        XCTAssertEqual(task.metadata["actionKind"], "webSearch")
        XCTAssertTrue(task.metadata["targetURL"]?.contains("google.com/search") == true)
        XCTAssertTrue(task.metadata["targetURL"]?.contains("Swift") == true)
    }

    func testGenericMacActionOpensManagedOutputsFolder() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let runner = AgentRunner(context: context)

        let task = try await runner.prepare(prompt: "open outputs folder")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, "GenericMacAction")
        XCTAssertEqual(task.metadata["actionKind"], "openFolder")
        XCTAssertEqual(task.metadata["displayTarget"], context.outputRoot.path)
        XCTAssertTrue(events.contains { $0.message.contains("No files were written") })
    }

    func testGenericMacActionOpensKnownAppDryRun() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root))

        let task = try await runner.prepare(prompt: "open Notes")

        XCTAssertEqual(task.recipeName, "GenericMacAction")
        XCTAssertEqual(task.metadata["actionKind"], "openApp")
        XCTAssertEqual(task.metadata["appName"], "Notes")
        XCTAssertTrue(task.dryRunSummary.contains { $0.contains("Notes") })
    }

    func testGenericMacActionDoesNotAllowShellLikePrompt() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root))

        do {
            _ = try await runner.prepare(prompt: "run rm -rf ~/Downloads")
            XCTFail("Expected unsupported prompt")
        } catch AgentError.unsupportedPrompt {
            // Expected.
        } catch AgentError.unsupportedPromptWithSuggestion {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSubmissionPromptVariantsRouteToExpectedRecipes() async throws {
        let root = try makeTempRoot()
        let files = root.appendingPathComponent("Files", isDirectory: true)
        let docs = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        try writeBytes(count: 10, to: files.appendingPathComponent("tiny.txt"))
        try writeBytes(count: 20, to: files.appendingPathComponent("small.txt"))
        try writeBytes(count: 30, to: files.appendingPathComponent("medium.txt"))
        try writeBytes(count: 40, to: files.appendingPathComponent("large.txt"))
        try Data("fake-docx".utf8).write(to: docs.appendingPathComponent("one.docx"))

        let runner = AgentRunner(context: makeContext(root: root))
        let variants: [(String, String)] = [
            ("zip the biggest files from \(files.path)", "LargestFilesZip"),
            ("compress huge stuff in \(files.path)", "LargestFilesZip"),
            ("archive the top three space hogs from \(files.path)", "LargestFilesZip"),
            ("find heavy items in \(files.path)", "LargestFilesZip"),
            ("show me the fattest files in \(files.path)", "LargestFilesZip"),
            ("turn the docs in \(docs.path) into PDFs", "DocxToPdf"),
            ("pdf the word files in \(docs.path)", "DocxToPdf"),
            ("export the docs in \(docs.path) as PDFs", "DocxToPdf"),
            ("make pdfs from docx files in \(docs.path)", "DocxToPdf"),
            ("convert word documents from \(docs.path) to pdf", "DocxToPdf"),
            ("make a markdown digest of HN", "HackerNewsToMarkdown"),
            ("save the HN front page to markdown", "HackerNewsToMarkdown"),
            ("get five hackernews links", "HackerNewsToMarkdown"),
            ("hn top stories", "HackerNewsToMarkdown"),
            ("open hacker news", "HackerNewsToMarkdown"),
            ("open outputs folder", "GenericMacAction"),
            ("open https://example.com", "GenericMacAction"),
            ("search the web for swift menu bar app", "GenericMacAction"),
            ("open Notes", "GenericMacAction")
        ]

        for (prompt, expectedRecipe) in variants {
            let task = try await runner.prepare(prompt: prompt)
            XCTAssertEqual(task.recipeName, expectedRecipe, "Prompt failed: \(prompt)")
        }
    }

    func testNearMissPromptReturnsHelpfulGuidance() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root))

        do {
            _ = try await runner.prepare(prompt: "convert documents to pdf")
            XCTFail("Expected missing-folder guidance")
        } catch AgentError.invalidPrompt(let message) {
            XCTAssertTrue(message.contains("need a folder"))
            XCTAssertTrue(message.contains("Word/DOCX"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testTaskRunSummaryCapturesVerifierProof() async throws {
        let task = PreparedTask(
            id: UUID(),
            recipeName: "DemoRecipe",
            prompt: "do the thing",
            inputSummary: ["Input: demo"],
            outputPaths: [URL(fileURLWithPath: "/tmp/demo.txt")],
            dryRunSummary: ["Write file"],
            stageLabels: ["Write", "Verify"],
            metadata: [:],
            createdAt: Date(timeIntervalSince1970: 10)
        )
        let artifact = URL(fileURLWithPath: "/tmp/demo.txt")
        let events = [
            TaskEvent(kind: .started, stage: "start", message: "Starting", progress: 0, date: Date(timeIntervalSince1970: 11)),
            TaskEvent(kind: .verificationPassed, stage: "Verify", message: "Verified file", progress: 1, artifactPaths: [artifact], date: Date(timeIntervalSince1970: 12)),
            TaskEvent(kind: .completed, stage: "complete", message: "Done", progress: 1, artifactPaths: [artifact], date: Date(timeIntervalSince1970: 13))
        ]

        let summary = TaskRunSummary.make(task: task, events: events, finishedAt: Date(timeIntervalSince1970: 14))

        XCTAssertTrue(summary.succeeded)
        XCTAssertEqual(summary.verificationStatus, .passed)
        XCTAssertEqual(summary.verifierMessage, "Verified file")
        XCTAssertEqual(summary.artifactPaths, [artifact])
        XCTAssertEqual(summary.elapsedSeconds, 3)
    }

    func testTaskStageStatesAdvanceFromEvents() {
        let labels = ["Scan files", "Create zip", "Verify archive"]
        let events = [
            TaskEvent(kind: .stageChanged, stage: "Scan files", message: "Scanning", progress: 0.2),
            TaskEvent(kind: .stageChanged, stage: "Create zip", message: "Zipping", progress: 0.5),
            TaskEvent(kind: .verificationPassed, stage: "Verify archive", message: "Verified", progress: 1)
        ]

        let states = TaskStageState.states(labels: labels, events: events)

        XCTAssertEqual(states.map(\.status), [.passed, .passed, .passed])
    }

    func testDoctorReportsMissingLibreOfficeAsWarning() async throws {
        let root = try makeTempRoot()
        let context = AgentContext(
            workspaceRoot: root.appendingPathComponent("workspace", isDirectory: true),
            outputRoot: root.appendingPathComponent("Outputs", isDirectory: true),
            docConverter: UnavailableDocConverter(),
            hackerNewsClient: FixtureHackerNewsClient(),
            urlPresenter: NoopURLPresenter(),
            dateProvider: { Date(timeIntervalSince1970: 1_775_000_000) }
        )

        let report = await Doctor(context: context, networkCheck: { true }).run()
        let docCheck = try XCTUnwrap(report.checks.first { $0.id == "doc-converter" })

        XCTAssertEqual(docCheck.status, .warning)
        XCTAssertTrue(docCheck.message.contains("LibreOffice is missing"))
    }

    func testDemoDataBuilderWritesOnlyUnderManagedOutputs() throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)

        let dataSet = try DemoDataBuilder(context: context).create()

        XCTAssertTrue(dataSet.root.path.hasPrefix(context.outputRoot.path))
        XCTAssertTrue(dataSet.largestFilesFolder.path.hasPrefix(context.outputRoot.path))
        XCTAssertTrue(dataSet.docxFolder.path.hasPrefix(context.outputRoot.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dataSet.largestFilesFolder.appendingPathComponent("huge-recording.mov").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dataSet.docxFolder.appendingPathComponent("proposal.docx").path))
        XCTAssertTrue(dataSet.largestFilesPrompt.contains(dataSet.largestFilesFolder.path))
    }

    private func makeContext(root: URL) -> AgentContext {
        AgentContext(
            workspaceRoot: root.appendingPathComponent("workspace", isDirectory: true),
            outputRoot: root.appendingPathComponent("Outputs", isDirectory: true),
            docConverter: MockDocConverter(),
            hackerNewsClient: FixtureHackerNewsClient(),
            urlPresenter: NoopURLPresenter(),
            dateProvider: { Date(timeIntervalSince1970: 1_775_000_000) }
        )
    }

    private func makeTempRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func writeBytes(count: Int, to url: URL) throws {
        try Data(repeating: UInt8(count), count: count).write(to: url)
    }

    private func collect(_ stream: AsyncStream<TaskEvent>) async -> [TaskEvent] {
        var events: [TaskEvent] = []
        for await event in stream {
            events.append(event)
        }
        return events
    }
}

private struct FixtureHackerNewsClient: HackerNewsClient {
    func topHeadlines(limit: Int) async throws -> [HNHeadline] {
        (1...limit).map {
            HNHeadline(
                id: $0,
                title: "Fixture headline \($0)",
                url: URL(string: "https://example.com/story-\($0)")!
            )
        }
    }
}

private struct UnavailableDocConverter: DocConverter {
    let modeDescription = "missing LibreOffice"
    let isAvailable = false

    func convertDocxToPdf(input: URL, outputDirectory: URL) throws -> URL {
        throw AgentError.missingDependency("missing")
    }
}

private extension Process {
    static func runAndCapture(_ executable: String, arguments: [String]) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        try process.run()
        process.waitUntilExit()

        return ProcessResult(
            terminationStatus: process.terminationStatus,
            standardOutput: String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "",
            standardError: String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        )
    }
}

private struct ProcessResult {
    let terminationStatus: Int32
    let standardOutput: String
    let standardError: String
}

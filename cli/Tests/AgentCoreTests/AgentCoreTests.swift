import Foundation
import CoreGraphics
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

    func testPathPolicyReadableRootsActAsInputWhitelist() throws {
        let root = try makeTempRoot()
        let allowed = root.appendingPathComponent("Allowed", isDirectory: true)
        let blocked = root.appendingPathComponent("Blocked", isDirectory: true)
        try FileManager.default.createDirectory(at: allowed, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)

        let policy = PathPolicy(
            workspaceRoot: root.appendingPathComponent("workspace", isDirectory: true),
            outputRoot: root.appendingPathComponent("Outputs", isDirectory: true),
            readableRoots: [allowed]
        )

        XCTAssertNoThrow(try policy.requireReadableFolder(allowed.path))
        XCTAssertThrowsError(try policy.requireReadableFolder(blocked.path)) { error in
            XCTAssertTrue(String(describing: error).contains("allowed input folders"))
        }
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

        let compression = try Process.runAndCapture("/usr/bin/unzip", arguments: ["-lv", archive.path])
        XCTAssertEqual(compression.terminationStatus, 0)
        XCTAssertTrue(compression.standardOutput.contains("Defl"))
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed && $0.message.contains("entries deflated") })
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

    func testPathPolicyKeepsCommonFolderSubpaths() throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)

        XCTAssertEqual(
            context.pathPolicy.folderCandidate(in: "can you zip the largest 2 files in cua-test folder in desktop?"),
            "~/Desktop/cua-test"
        )
        XCTAssertEqual(
            context.pathPolicy.folderCandidate(in: "can you find the largest 2 files in desktop/cua-test and zip them"),
            "~/Desktop/cua-test"
        )
        XCTAssertEqual(
            context.pathPolicy.folderCandidate(in: "find PDFs over 10MB from my Downloads/videos and zip them"),
            "~/Downloads/videos"
        )
        XCTAssertEqual(
            context.pathPolicy.folderCandidate(in: "zip files in folder called client reports on my documents"),
            "~/Documents/client reports"
        )
    }

    func testFolderSlotResolverPrefersSpecificDesktopSubfolder() throws {
        let root = try makeTempRoot()
        let desktop = root.appendingPathComponent("Desktop", isDirectory: true)
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        let cuaTest = desktop.appendingPathComponent("cua-test", isDirectory: true)
        try [desktop, documents, downloads, cuaTest].forEach {
            try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true)
        }
        let context = makeContext(root: root, allowedReadRoots: [desktop, documents, downloads])
        let resolver = FolderSlotResolver(
            pathPolicy: context.pathPolicy,
            readableRoots: context.allowedReadRoots
        )

        let resolution = resolver.resolve(in: "can you zip the largest 2 files in cua-test folder in desktop?")

        XCTAssertFalse(resolution.isAmbiguous)
        XCTAssertEqual(resolution.selected?.url.path, cuaTest.path)
        XCTAssertEqual(resolution.selected?.label, "Desktop/cua-test")
    }

    func testPromptUnderstandingClarifiesBroadVersusSpecificFolder() throws {
        let root = try makeTempRoot()
        let desktop = root.appendingPathComponent("Desktop", isDirectory: true)
        let documents = root.appendingPathComponent("Documents", isDirectory: true)
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        let cuaTest = desktop.appendingPathComponent("cua-test", isDirectory: true)
        try [desktop, documents, downloads, cuaTest].forEach {
            try FileManager.default.createDirectory(at: $0, withIntermediateDirectories: true)
        }
        let context = makeContext(root: root, allowedReadRoots: [desktop, documents, downloads])

        let result = PromptUnderstanding(context: context)
            .analyze(prompt: "can you zip the largest 2 files in desktop and cua-test folder?")

        XCTAssertEqual(result.clarificationRequest?.title, "Which folder should I use?")
        XCTAssertEqual(result.clarificationRequest?.missingSlots, ["folderPath"])
        XCTAssertTrue(result.clarificationRequest?.options.contains { $0.label == "Desktop/cua-test" } == true)
        XCTAssertTrue(result.clarificationRequest?.options.contains { $0.label == "Desktop" } == true)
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
            let data = try Data(contentsOf: pdf)
            XCTAssertEqual(String(data: data.prefix(4), encoding: .utf8), "%PDF")
            XCTAssertTrue(data.count > 500)
            let text = String(data: data, encoding: .isoLatin1)
            XCTAssertTrue(text?.contains("startxref") == true)
            XCTAssertTrue(text?.contains("%%EOF") == true)
        }
    }

    func testDocxToPdfMockConverterIsLabeledAsAssignmentFallback() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try Data("fake-docx".utf8).write(to: input.appendingPathComponent("one.docx"))

        let runner = AgentRunner(context: makeContext(root: root, docConverter: MockDocConverter()))
        let task = try await runner.prepare(prompt: "convert all .docx to .pdf in \(input.path)")

        XCTAssertEqual(task.recipeName, "DocxToPdf")
        XCTAssertTrue(task.inputSummary.contains("Converter: mock PDF converter"))
        XCTAssertTrue(task.safetyWarnings.contains { $0.contains("documented mock PDF converter") })
    }

    func testDocxToPdfAcceptsExactDocxFilePath() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        let docx = input.appendingPathComponent("notes.docx")
        try Data("fake-docx".utf8).write(to: docx)

        let runner = AgentRunner(context: makeContext(root: root))
        let task = try await runner.prepare(prompt: "convert all .docx to .pdf in \(docx.path)")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, "DocxToPdf")
        XCTAssertTrue(task.inputSummary.contains("File: \(docx.path)"))
        XCTAssertEqual(task.outputPaths.map(\.lastPathComponent), ["notes.pdf"])
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })
    }

    func testDocxToPdfFailsClearlyWhenLibreOfficeIsMissingAndMockIsOff() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try Data("fake-docx".utf8).write(to: input.appendingPathComponent("one.docx"))

        let runner = AgentRunner(context: makeContext(root: root, docConverter: UnavailableDocConverter()))
        let task = try await runner.prepare(prompt: "convert all .docx to .pdf in \(input.path)")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, "DocxToPdf")
        XCTAssertTrue(task.safetyWarnings.contains { $0.contains("LibreOffice is not installed") })
        XCTAssertTrue(events.contains { event in
            event.kind == .verificationFailed
                && event.message.contains("LibreOffice is required")
                && event.message.contains("AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION=1")
        })
    }

    func testDocxToPdfUsesLibreOfficeWhenAvailable() async throws {
        guard Self.libreOfficeSofficePath() != nil else {
            throw XCTSkip("LibreOffice soffice is not installed on this machine.")
        }

        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Docs", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try createMinimalDocxFixture(at: input.appendingPathComponent("brief.docx"))

        let runner = AgentRunner(context: makeContext(root: root, docConverter: LibreOfficeDocConverter()))
        let task = try await runner.prepare(prompt: "convert all .docx to .pdf in \(input.path)")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, "DocxToPdf")
        XCTAssertEqual(task.outputPaths.count, 1)
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })

        let header = try Data(contentsOf: XCTUnwrap(task.outputPaths.first)).prefix(4)
        XCTAssertEqual(String(data: header, encoding: .utf8), "%PDF")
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

    func testHackerNewsVerifierCountsLinksWithEscapedBracketsInTitle() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(
            root: root,
            hackerNewsClient: FixtureHackerNewsClient(titles: [
                "How Mark Klein told the EFF about Room 641A [book excerpt]",
                "Shai-Hulud Themed Malware Found in PyTorch Lightning",
                "Belgium stops decommissioning nuclear power plants",
                "I built a Game Boy emulator in F#",
                "CopyFail Was Not Disclosed to Distros"
            ])
        ))

        let task = try await runner.prepare(prompt: "Open Hacker News, grab the top 5 headlines, save to a Markdown file")
        let events = await collect(runner.run(task: task))

        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })
        let markdown = try String(contentsOf: XCTUnwrap(task.outputPaths.first), encoding: .utf8)
        XCTAssertTrue(markdown.contains(#"\[book excerpt\]"#))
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

    func testTaskRunSummaryMarksCancelled() {
        let task = PreparedTask(
            id: UUID(),
            recipeName: "DemoRecipe",
            prompt: "do the thing",
            inputSummary: ["Input: demo"],
            outputPaths: [],
            dryRunSummary: ["Work"],
            stageLabels: ["Work", "Verify"],
            metadata: [:],
            createdAt: Date(timeIntervalSince1970: 10)
        )
        let events = [
            TaskEvent(kind: .started, stage: "start", message: "Starting", progress: 0, date: Date(timeIntervalSince1970: 11)),
            TaskEvent(kind: .stageChanged, stage: "Work", message: "Working", progress: 0.4, date: Date(timeIntervalSince1970: 12)),
            TaskEvent(kind: .cancelled, stage: "cancelled", message: "Cancelled by user.", progress: 0.4, date: Date(timeIntervalSince1970: 13))
        ]

        let summary = TaskRunSummary.make(task: task, events: events, finishedAt: Date(timeIntervalSince1970: 14))

        XCTAssertFalse(summary.succeeded)
        XCTAssertEqual(summary.verificationStatus, .cancelled)
        XCTAssertEqual(summary.verifierMessage, "Cancelled by user.")
        XCTAssertNil(summary.errorMessage)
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

    func testTaskStageStatesMarkRunningStageFailedWhenCancelled() {
        let labels = ["Scan files", "Create zip", "Verify archive"]
        let events = [
            TaskEvent(kind: .stageChanged, stage: "Scan files", message: "Scanning", progress: 0.2),
            TaskEvent(kind: .stageChanged, stage: "Create zip", message: "Zipping", progress: 0.5),
            TaskEvent(kind: .cancelled, stage: "cancelled", message: "Cancelled by user.", progress: 0.5)
        ]

        let states = TaskStageState.states(labels: labels, events: events)

        XCTAssertEqual(states.map(\.status), [.passed, .failed, .pending])
    }

    func testAgentRunnerCancelsProducerWhenStreamConsumerCancels() async throws {
        let root = try makeTempRoot()
        let probe = CancellationProbe()
        let runner = AgentRunner(
            recipes: [SlowCancellableRecipe(probe: probe)],
            context: makeContext(root: root),
            llmPlanClient: nil
        )
        let task = try await runner.prepare(prompt: "run slowly")

        let collector = Task { () -> [TaskEvent] in
            var events: [TaskEvent] = []
            for await event in runner.run(task: task) {
                events.append(event)
                if event.kind == .stageChanged {
                    break
                }
            }
            return events
        }

        let events = await collector.value
        try await Task.sleep(nanoseconds: 100_000_000)

        let didCancel = await probe.wasCancelled()
        XCTAssertTrue(events.contains { $0.kind == .stageChanged })
        XCTAssertTrue(didCancel)
    }

    func testDoctorReportsMissingLibreOfficeAsWarning() async throws {
        let root = try makeTempRoot()
        let context = AgentContext(
            workspaceRoot: root.appendingPathComponent("workspace", isDirectory: true),
            outputRoot: root.appendingPathComponent("Outputs", isDirectory: true),
            docConverter: UnavailableDocConverter(),
            hackerNewsClient: FixtureHackerNewsClient(),
            urlPresenter: NoopURLPresenter(),
            spotifyCatalogResolver: FakeSpotifyCatalogResolver(),
            spotifyAppClient: RecordingSpotifyAppClient(),
            permissionChecker: FakeMacPermissionChecker(),
            dateProvider: { Date(timeIntervalSince1970: 1_775_000_000) }
        )

        let report = await Doctor(context: context, networkCheck: { true }).run()
        let docCheck = try XCTUnwrap(report.checks.first { $0.id == "doc-converter" })

        XCTAssertEqual(docCheck.status, .warning)
        XCTAssertTrue(docCheck.message.contains("LibreOffice is missing"))
    }

    func testDoctorReportsMockDocConverterAsAssignmentReady() async throws {
        let root = try makeTempRoot()
        let report = await Doctor(context: makeContext(root: root, docConverter: MockDocConverter()), networkCheck: { true }).run()
        let docCheck = try XCTUnwrap(report.checks.first { $0.id == "doc-converter" })

        XCTAssertEqual(docCheck.status, .passed)
        XCTAssertTrue(docCheck.message.contains("Documented mock PDF converter"))
        XCTAssertTrue(docCheck.message.contains("assignment demo"))
    }

    func testDoctorDefaultsToCoreAssignmentChecks() async throws {
        let root = try makeTempRoot()
        let report = await Doctor(context: makeContext(root: root), networkCheck: { true }).run()
        let ids = Set(report.checks.map(\.id))

        XCTAssertTrue(ids.contains("output-folder"))
        XCTAssertTrue(ids.contains("readable-whitelist"))
        XCTAssertTrue(ids.contains("zip"))
        XCTAssertTrue(ids.contains("unzip"))
        XCTAssertTrue(ids.contains("network"))
        XCTAssertTrue(ids.contains("doc-converter"))

        XCTAssertFalse(ids.contains("apple-events"))
        XCTAssertFalse(ids.contains("spotify-ui-automation"))
        XCTAssertFalse(ids.contains("screen-recording"))
        XCTAssertFalse(ids.contains("vision-ocr"))
        XCTAssertFalse(ids.contains("understanding-codex"))
        XCTAssertFalse(ids.contains("understanding-claude"))
        XCTAssertFalse(ids.contains("understanding-mode"))
    }

    func testAdvancedDoctorIncludesOptionalCapabilityChecks() async throws {
        let root = try makeTempRoot()
        let report = await Doctor(context: makeContext(root: root), networkCheck: { true }).run(includeAdvanced: true)
        let ids = Set(report.checks.map(\.id))

        XCTAssertTrue(ids.contains("apple-events"))
        XCTAssertTrue(ids.contains("spotify-ui-automation"))
        XCTAssertTrue(ids.contains("screen-recording"))
        XCTAssertTrue(ids.contains("vision-ocr"))
        XCTAssertTrue(ids.contains("understanding-codex"))
        XCTAssertTrue(ids.contains("understanding-claude"))
        XCTAssertTrue(ids.contains("understanding-mode"))
    }

    func testPermissionFlowStateTransitionsThroughWaitingNudgeAndGranted() {
        let now = Date(timeIntervalSince1970: 10)
        var item = PermissionFlowItem(
            kind: .screenRecording,
            isOptional: true,
            state: .ready,
            detail: "Ready to request."
        )

        item = item.applying(.requestStarted(message: "Requesting access."), now: now)
        XCTAssertEqual(item.state, .requesting)
        XCTAssertEqual(item.detail, "Requesting access.")

        item = item.applying(.waiting(message: "Waiting for macOS."), now: now.addingTimeInterval(1))
        XCTAssertEqual(item.state, .waiting)

        item = item.applying(
            .pollFinished(
                granted: false,
                attempt: 14,
                maxAttempts: 15,
                waitingMessage: "Still waiting; toggle the app and relaunch."
            ),
            now: now.addingTimeInterval(30)
        )
        XCTAssertEqual(item.state, .nudging)
        XCTAssertTrue(item.detail.contains("Still waiting"))

        item = item.applying(
            .pollFinished(
                granted: true,
                attempt: 2,
                maxAttempts: 15,
                waitingMessage: "ignored"
            ),
            now: now.addingTimeInterval(32)
        )
        XCTAssertEqual(item.state, .granted)
    }

    func testScreenRecordingDoctorRequiresActualProbeBeforePassing() async throws {
        let root = try makeTempRoot()
        let context = makeContext(
            root: root,
            permissionChecker: FakeMacPermissionChecker(screenCaptureTrusted: true),
            screenCapturePermissionProbe: FakeScreenCapturePermissionProbe(
                result: ScreenCaptureProbeResult(
                    status: .failed,
                    message: "Probe could not capture."
                )
            )
        )

        let report = await Doctor(context: context, networkCheck: { true }).run(includeAdvanced: true)
        let check = try XCTUnwrap(report.checks.first { $0.id == "screen-recording" })

        XCTAssertNotEqual(check.status, .passed)
        XCTAssertTrue(check.message.contains("Probe could not capture"))
    }

    func testScreenRecordingDoctorReportsProbeEvidenceWhenItPasses() async throws {
        let root = try makeTempRoot()
        let evidence = root.appendingPathComponent("workspace/probe.png")
        let context = makeContext(
            root: root,
            permissionChecker: FakeMacPermissionChecker(screenCaptureTrusted: true),
            screenCapturePermissionProbe: FakeScreenCapturePermissionProbe(
                result: ScreenCaptureProbeResult(
                    status: .passed,
                    message: "Probe worked.",
                    evidencePath: evidence
                )
            )
        )

        let report = await Doctor(context: context, networkCheck: { true }).run(includeAdvanced: true)
        let check = try XCTUnwrap(report.checks.first { $0.id == "screen-recording" })

        XCTAssertEqual(check.status, .passed)
        XCTAssertTrue(check.message.contains("Probe worked"))
        XCTAssertTrue(check.message.contains(evidence.path))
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

    func testKnownV1PromptProducesHighConfidenceIntentAndPlan() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Files", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try writeBytes(count: 10, to: input.appendingPathComponent("a.txt"))
        try writeBytes(count: 20, to: input.appendingPathComponent("b.txt"))
        try writeBytes(count: 30, to: input.appendingPathComponent("c.txt"))

        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil)
        let task = try await runner.prepare(prompt: "find the 3 largest files in \(input.path) and zip them")

        XCTAssertEqual(task.intentAnalysis?.confidenceBand, .high)
        XCTAssertEqual(task.intentAnalysis?.recommendedAction, .run)
        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.executionPlan?.title, "LargestFilesZip")
    }

    func testVagueFilePromptProducesMediumConfidenceClarificationAndDisablesRun() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil)

        let task = try await runner.prepare(prompt: "zip my PDFs")

        XCTAssertEqual(task.recipeName, PlanningPipeline.clarificationRecipeName)
        XCTAssertEqual(task.intentAnalysis?.confidenceBand, .medium)
        XCTAssertEqual(task.intentAnalysis?.recommendedAction, .clarify)
        XCTAssertTrue(task.intentAnalysis?.missingSlots.contains("folderPath") == true)
        XCTAssertEqual(task.clarificationRequest?.title, "Which folder should I use?")
        XCTAssertTrue(task.clarificationRequest?.options.contains { $0.label == "Choose folder..." } == true)
        XCTAssertFalse(task.isExecutable)
    }

    func testClarifiedFilePromptReplansAsHighConfidenceDynamicWorkflow() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try writeBytes(count: 12 * 1_024 * 1_024, to: input.appendingPathComponent("large.pdf"))

        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil)
        _ = try await runner.prepare(prompt: "zip my PDFs")
        let task = try await runner.prepare(prompt: "zip my PDFs over 10MB in \(input.path)")

        XCTAssertEqual(task.recipeName, PlanningPipeline.dynamicRecipeName)
        XCTAssertEqual(task.intentAnalysis?.confidenceBand, .high)
        XCTAssertTrue(task.isExecutable)
    }

    func testDynamicFileWorkflowZipsPDFsOverSizeThreshold() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try writeBytes(count: 12 * 1_024 * 1_024, to: input.appendingPathComponent("large-a.pdf"))
        try writeBytes(count: 11 * 1_024 * 1_024, to: input.appendingPathComponent("large-b.pdf"))
        try writeBytes(count: 2 * 1_024, to: input.appendingPathComponent("small.pdf"))
        try writeBytes(count: 20 * 1_024 * 1_024, to: input.appendingPathComponent("large.txt"))

        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil)
        let task = try await runner.prepare(prompt: "find PDFs over 10MB in \(input.path) and zip them")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, PlanningPipeline.dynamicRecipeName)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), ["listFiles", "filterFiles", "sortFiles", "selectFiles", "zipFiles"])
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })

        let archive = try XCTUnwrap(events.last(where: { $0.kind == .verificationPassed })?.artifactPaths.first)
        let result = try Process.runAndCapture("/usr/bin/unzip", arguments: ["-Z1", archive.path])
        let entries = Set(result.standardOutput.split(separator: "\n").map(String.init))
        XCTAssertEqual(entries, ["large-a.pdf", "large-b.pdf"])

        let compression = try Process.runAndCapture("/usr/bin/unzip", arguments: ["-lv", archive.path])
        XCTAssertEqual(compression.terminationStatus, 0)
        XCTAssertTrue(compression.standardOutput.contains("Defl"))
    }

    func testDynamicFileWorkflowWritesMarkdownSummaryByExtension() async throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Desktop", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try writeBytes(count: 10, to: input.appendingPathComponent("a.txt"))
        try writeBytes(count: 20, to: input.appendingPathComponent("b.pdf"))
        try writeBytes(count: 30, to: input.appendingPathComponent("c.pdf"))

        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil)
        let task = try await runner.prepare(prompt: "summarize files in \(input.path) by extension")
        let events = await collect(runner.run(task: task))

        XCTAssertEqual(task.recipeName, PlanningPipeline.dynamicRecipeName)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), ["listFiles", "writeMarkdownSummary"])
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed })

        let markdown = try String(contentsOf: XCTUnwrap(task.outputPaths.first), encoding: .utf8)
        XCTAssertTrue(markdown.contains("# File summary by extension"))
        XCTAssertTrue(markdown.contains("## .pdf (2)"))
        XCTAssertTrue(markdown.contains("## .txt (1)"))
    }

    func testPlannerRejectsUnknownActionID() throws {
        let root = try makeTempRoot()
        let pipeline = PlanningPipeline(context: makeContext(root: root), llmClient: nil)
        let draft = LLMPlanDraft(
            intentAnalysis: IntentAnalysis.highConfidence(
                prompt: "organize my files",
                normalizedIntent: "Organize files",
                category: .fileWorkflow,
                reasons: ["Fake planner draft for validation test."],
                riskLevel: .medium
            ),
            executionPlan: ExecutionPlan(
                title: "Bad plan",
                summary: "Uses an unknown action.",
                steps: [
                    PlanStep(
                        id: "bad",
                        title: "Rename files",
                        actionID: "renameFiles",
                        expectedResult: "Files are renamed."
                    )
                ]
            )
        )

        XCTAssertThrowsError(try pipeline.task(from: draft, prompt: "organize my files")) { error in
            XCTAssertTrue(String(describing: error).contains("renameFiles"))
        }
    }

    func testPlannerRejectsSourceFolderWrite() throws {
        let root = try makeTempRoot()
        let input = root.appendingPathComponent("Input", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        let pipeline = PlanningPipeline(context: makeContext(root: root), llmClient: nil)
        let draft = LLMPlanDraft(
            intentAnalysis: IntentAnalysis.highConfidence(
                prompt: "summarize files",
                normalizedIntent: "Summarize files",
                category: .fileWorkflow,
                reasons: ["Fake planner draft for validation test."],
                riskLevel: .medium
            ),
            executionPlan: ExecutionPlan(
                title: "Unsafe write",
                summary: "Attempts to write into the source folder.",
                steps: [
                    PlanStep(
                        id: "write",
                        title: "Write Markdown summary",
                        actionID: "writeMarkdownSummary",
                        arguments: ["outputPath": .string(input.appendingPathComponent("summary.md").path)],
                        expectedResult: "A summary is written."
                    )
                ]
            )
        )

        XCTAssertThrowsError(try pipeline.task(from: draft, prompt: "summarize files")) { error in
            XCTAssertTrue(String(describing: error).contains("pathNotAllowed"))
        }
    }

    func testAgentRunnerUsesFakeLLMPlannerWhenNoDeterministicPlanMatches() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let input = root.appendingPathComponent("Input", isDirectory: true)
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        try writeBytes(count: 10, to: input.appendingPathComponent("notes.txt"))
        let output = context.outputRoot.appendingPathComponent("fake-llm-summary.md")

        let draft = LLMPlanDraft(
            intentAnalysis: IntentAnalysis.highConfidence(
                prompt: "inventory this workspace safely",
                normalizedIntent: "Write a file inventory",
                category: .fileWorkflow,
                reasons: ["Fake planner resolved a safe file workflow."],
                riskLevel: .medium
            ),
            executionPlan: ExecutionPlan(
                title: "Inventory files",
                summary: "List files and write a Markdown summary.",
                steps: [
                    PlanStep(
                        id: "list",
                        title: "List files",
                        actionID: "listFiles",
                        arguments: ["folderPath": .string(input.path)],
                        expectedResult: "Files are listed."
                    ),
                    PlanStep(
                        id: "write",
                        title: "Write Markdown summary",
                        actionID: "writeMarkdownSummary",
                        arguments: ["outputPath": .string(output.path)],
                        expectedResult: "Summary is written."
                    )
                ],
                expectedOutputs: [output.path],
                verifierExpectations: ["Markdown exists."],
                riskNotes: ["Writes only to managed outputs."]
            )
        )

        let runner = AgentRunner(
            context: context,
            llmPlanClient: FakeLLMPlanClient(draft: draft)
        )
        let task = try await runner.prepare(prompt: "inventory this workspace safely")

        XCTAssertEqual(task.recipeName, PlanningPipeline.dynamicRecipeName)
        XCTAssertEqual(task.executionPlan?.title, "Inventory files")
        XCTAssertEqual(task.outputPaths, [output])
    }

    func testSpotifyPromptRoutesToHighConfidenceMediaPlayback() async throws {
        let root = try makeTempRoot()
        let spotifyApp = RecordingSpotifyAppClient()
        let runner = AgentRunner(
            context: makeContext(root: root, spotifyAppClient: spotifyApp),
            llmPlanClient: nil
        )

        let task = try await runner.prepare(prompt: "play shoot to thrill on spotify")

        XCTAssertEqual(task.recipeName, PlanningPipeline.mediaRecipeName)
        XCTAssertEqual(task.intentAnalysis?.category, .mediaPlayback)
        XCTAssertEqual(task.intentAnalysis?.confidenceBand, .high)
        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.metadata["trackURI"], "spotify:track:shoot2thrill")
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), [
            "media.spotify.resolveTrack",
            "media.spotify.openApp",
            "media.spotify.playTrackURI",
            "media.spotify.verifyPlayback"
        ])
    }

    func testSpotifyMissingTrackQueryDisablesRun() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(
            context: makeContext(root: root, spotifyAppClient: RecordingSpotifyAppClient()),
            llmPlanClient: nil
        )

        let task = try await runner.prepare(prompt: "play on spotify")

        XCTAssertEqual(task.recipeName, PlanningPipeline.clarificationRecipeName)
        XCTAssertEqual(task.intentAnalysis?.category, .mediaPlayback)
        XCTAssertEqual(task.intentAnalysis?.confidenceBand, .medium)
        XCTAssertTrue(task.intentAnalysis?.missingSlots.contains("trackQuery") == true)
        XCTAssertFalse(task.isExecutable)
    }

    func testSpotifyMissingCredentialsUsesLocalSearchFallback() async throws {
        let root = try makeTempRoot()
        let resolver = FakeSpotifyCatalogResolver(isConfigured: false)
        let runner = AgentRunner(
            context: makeContext(
                root: root,
                spotifyCatalogResolver: resolver,
                spotifyAppClient: RecordingSpotifyAppClient()
            ),
            llmPlanClient: nil
        )

        let task = try await runner.prepare(prompt: "play shoot to thrill on spotify")

        XCTAssertEqual(task.recipeName, PlanningPipeline.mediaRecipeName)
        XCTAssertEqual(task.intentAnalysis?.category, .mediaPlayback)
        XCTAssertEqual(task.intentAnalysis?.confidenceBand, .high)
        XCTAssertTrue(task.isExecutable)
        XCTAssertNil(task.metadata["trackURI"])
        XCTAssertEqual(task.metadata["resolutionMode"], "localSearch")
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), [
            "media.spotify.openApp",
            "media.spotify.searchAndPlayTopResult",
            "media.spotify.verifyPlayback"
        ])
    }

    func testSpotifyLocalSearchScriptMovesIntoFirstResultBeforePlaying() throws {
        let script = LiveSpotifyAppClient.localSearchAppleScript(query: "shoot to thrill")

        XCTAssertTrue(script.contains("keystroke \"l\" using command down"))
        XCTAssertTrue(script.contains("keystroke \"shoot to thrill\""))
        XCTAssertTrue(script.contains("key code 125"))
        XCTAssertTrue(script.contains("key code 36"))
        XCTAssertLessThan(
            try XCTUnwrap(script.range(of: "key code 125")?.lowerBound),
            try XCTUnwrap(script.range(of: "key code 36")?.lowerBound)
        )
    }

    func testSpotifyLocalSearchRequiresAccessibilityPermission() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(
            context: makeContext(
                root: root,
                spotifyCatalogResolver: FakeSpotifyCatalogResolver(isConfigured: false),
                spotifyAppClient: RecordingSpotifyAppClient(),
                permissionChecker: FakeMacPermissionChecker(accessibilityTrusted: false)
            ),
            llmPlanClient: nil
        )

        let task = try await runner.prepare(prompt: "play what is love on spotify")

        XCTAssertEqual(task.recipeName, PlanningPipeline.clarificationRecipeName)
        XCTAssertEqual(task.intentAnalysis?.category, .mediaPlayback)
        XCTAssertTrue(task.intentAnalysis?.missingSlots.contains("Computer Use permission") == true)
        XCTAssertFalse(task.isExecutable)
    }

    func testDoctorReportsMissingAccessibilityPermissionCleanly() async throws {
        let root = try makeTempRoot()
        let report = await AgentRunner(
            context: makeContext(
                root: root,
                permissionChecker: FakeMacPermissionChecker(accessibilityTrusted: false)
            )
        ).runDoctor(includeAdvanced: true)

        let check = try XCTUnwrap(report.checks.first { $0.id == "spotify-ui-automation" })
        XCTAssertEqual(check.status, .warning)
        XCTAssertTrue(check.message.contains("Computer Use permission"))
    }

    func testSpotifyDirectTrackURIDoesNotNeedCatalogCredentials() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(
            context: makeContext(
                root: root,
                spotifyCatalogResolver: FakeSpotifyCatalogResolver(isConfigured: false),
                spotifyAppClient: RecordingSpotifyAppClient()
            ),
            llmPlanClient: nil
        )

        let task = try await runner.prepare(prompt: "play spotify:track:abc123 on Spotify")

        XCTAssertEqual(task.recipeName, PlanningPipeline.mediaRecipeName)
        XCTAssertEqual(task.metadata["trackURI"], "spotify:track:abc123")
        XCTAssertTrue(task.isExecutable)
    }

    func testUnknownMediaAppIsUnsupported() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil)

        do {
            _ = try await runner.prepare(prompt: "play shoot to thrill on Apple Music")
            XCTFail("Expected unsupported media app")
        } catch AgentError.unsupportedPromptWithSuggestion(let message) {
            XCTAssertTrue(message.contains("Spotify only"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testSpotifyPlaybackExecutorOpensPlaysAndVerifies() async throws {
        let root = try makeTempRoot()
        let spotifyApp = RecordingSpotifyAppClient()
        let runner = AgentRunner(
            context: makeContext(root: root, spotifyAppClient: spotifyApp),
            llmPlanClient: nil
        )
        let task = try await runner.prepare(prompt: "play shoot to thrill on spotify")
        let events = await collect(runner.run(task: task))

        XCTAssertTrue(spotifyApp.didOpen)
        XCTAssertEqual(spotifyApp.playedURI, "spotify:track:shoot2thrill")
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed && $0.message.contains("Spotify is playing Shoot to Thrill") })
        XCTAssertTrue(events.last(where: { $0.kind == .completed })?.artifactPaths.isEmpty == true)
    }

    func testSpotifyLocalSearchExecutorSearchesPlaysAndVerifies() async throws {
        let root = try makeTempRoot()
        let spotifyApp = RecordingSpotifyAppClient()
        let runner = AgentRunner(
            context: makeContext(
                root: root,
                spotifyCatalogResolver: FakeSpotifyCatalogResolver(isConfigured: false),
                spotifyAppClient: spotifyApp
            ),
            llmPlanClient: nil
        )
        let task = try await runner.prepare(prompt: "play shoot to thrill on spotify")
        let events = await collect(runner.run(task: task))

        XCTAssertTrue(spotifyApp.didOpen)
        XCTAssertEqual(spotifyApp.searchedQuery, "shoot to thrill")
        XCTAssertNil(spotifyApp.playedURI)
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed && $0.message.contains("Spotify is playing Shoot to Thrill") })
    }

    func testSpotifyPlaybackVerifierWaitsForSpotifyToStartPlaying() async throws {
        let root = try makeTempRoot()
        let spotifyApp = RecordingSpotifyAppClient(playbackSequence: [
            SpotifyPlaybackState(
                playerState: "stopped",
                trackName: "",
                artist: "",
                album: "",
                uri: ""
            ),
            SpotifyPlaybackState(
                playerState: "playing",
                trackName: "Shoot to Thrill",
                artist: "AC/DC",
                album: "Back in Black",
                uri: "spotify:track:shoot2thrill"
            )
        ])
        let runner = AgentRunner(
            context: makeContext(root: root, spotifyAppClient: spotifyApp),
            llmPlanClient: nil
        )
        let task = try await runner.prepare(prompt: "play shoot to thrill on spotify")
        let events = await collect(runner.run(task: task))

        XCTAssertTrue(events.contains { $0.kind == .log && $0.message.contains("retrying verification") })
        XCTAssertTrue(events.contains { $0.kind == .verificationPassed && $0.message.contains("Spotify is playing Shoot to Thrill") })
    }

    func testSpotifyPlaybackVerificationFailsWhenPaused() async throws {
        let root = try makeTempRoot()
        let spotifyApp = RecordingSpotifyAppClient(playback: SpotifyPlaybackState(
            playerState: "paused",
            trackName: "Shoot to Thrill",
            artist: "AC/DC",
            album: "Back in Black",
            uri: "spotify:track:shoot2thrill"
        ))
        let runner = AgentRunner(
            context: makeContext(root: root, spotifyAppClient: spotifyApp),
            llmPlanClient: nil
        )
        let task = try await runner.prepare(prompt: "play shoot to thrill on spotify")
        let events = await collect(runner.run(task: task))

        XCTAssertTrue(events.contains { $0.kind == .verificationFailed && $0.message.contains("not playing") })
    }

    func testSpotifyPlaybackVerificationFailsWhenTrackDoesNotMatch() async throws {
        let root = try makeTempRoot()
        let spotifyApp = RecordingSpotifyAppClient(playback: SpotifyPlaybackState(
            playerState: "playing",
            trackName: "Thunderstruck",
            artist: "AC/DC",
            album: "The Razors Edge",
            uri: "spotify:track:other"
        ))
        let runner = AgentRunner(
            context: makeContext(root: root, spotifyAppClient: spotifyApp),
            llmPlanClient: nil
        )
        let task = try await runner.prepare(prompt: "play shoot to thrill on spotify")
        let events = await collect(runner.run(task: task))

        XCTAssertTrue(events.contains { $0.kind == .verificationFailed && $0.message.contains("expected Shoot to Thrill") })
    }

    func testSpotifyLikedSongsPromptRoutesToVisualExtractionPlan() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(
            context: makeContext(root: root, spotifyLibraryClient: RecordingSpotifyLibraryClient()),
            llmPlanClient: nil
        )

        let task = try await runner.prepare(prompt: "go to my liked songs and create a csv of my first 10 liked songs on Spotify")

        XCTAssertEqual(task.recipeName, PlanningPipeline.visualExtractionRecipeName)
        XCTAssertEqual(task.intentAnalysis?.category, .visualExtraction)
        XCTAssertEqual(task.intentAnalysis?.confidenceBand, .high)
        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.metadata["requestedCount"], "10")
        XCTAssertEqual(task.outputPaths.first?.pathExtension, "csv")
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), [
            "spotify.library.openLikedSongs",
            "mac.window.capture",
            "mac.vision.ocrText",
            "spotify.library.extractVisibleTracks",
            "file.prepareCSVPreview"
        ])
    }

    func testSpotifyLikedSongsMissingSpotifyAppDisablesRun() async throws {
        let root = try makeTempRoot()
        let runner = AgentRunner(
            context: makeContext(root: root, spotifyLibraryClient: RecordingSpotifyLibraryClient(isInstalled: false)),
            llmPlanClient: nil
        )

        let task = try await runner.prepare(prompt: "export first 10 Spotify liked songs to csv")

        XCTAssertEqual(task.recipeName, PlanningPipeline.clarificationRecipeName)
        XCTAssertEqual(task.intentAnalysis?.category, .visualExtraction)
        XCTAssertEqual(task.intentAnalysis?.confidenceBand, .medium)
        XCTAssertTrue(task.intentAnalysis?.missingSlots.contains("Spotify app") == true)
        XCTAssertFalse(task.isExecutable)
    }

    func testUnderstandingEngineSelectionDefaultsToCodexThenClaudeFallback() {
        let suiteName = "UnderstandingEngineKindTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(
            UnderstandingEngineKind.resolvedSelection(in: defaults) { $0 == .codex },
            .codex
        )
        XCTAssertEqual(
            UnderstandingEngineKind.resolvedSelection(in: defaults) { $0 == .claude },
            .claude
        )

        UnderstandingEngineKind.storeSelection(.claude, in: defaults)
        XCTAssertEqual(
            UnderstandingEngineKind.resolvedSelection(in: defaults) { $0 == .codex },
            .claude
        )
    }

    func testCodexUnderstandingArgsIncludeImageSchemaSandboxAndDisables() {
        let args = CodexUnderstandingArgumentBuilder.build(
            request: CodexUnderstandingArgumentsRequest(
                workingDirectory: URL(fileURLWithPath: "/tmp/agent-understanding"),
                screenshotPath: URL(fileURLWithPath: "/tmp/spotify.png"),
                outputURL: URL(fileURLWithPath: "/tmp/result.json"),
                schemaURL: URL(fileURLWithPath: "/tmp/schema.json"),
                modelOverride: "gpt-5.4-mini",
                reasoningEffort: "low"
            )
        )

        XCTAssertEqual(Array(args.prefix(2)), ["exec", "--json"])
        XCTAssertTrue(args.contains("--image"))
        XCTAssertTrue(args.contains("/tmp/spotify.png"))
        XCTAssertTrue(args.contains("--output-schema"))
        XCTAssertTrue(args.contains("/tmp/schema.json"))
        XCTAssertTrue(args.contains("--ephemeral"))
        XCTAssertTrue(args.contains("read-only"))
        XCTAssertTrue(args.contains("--disable"))
        XCTAssertTrue(args.contains("plugins"))
        XCTAssertTrue(args.contains("mcp_servers={}"))
        XCTAssertTrue(args.contains("plugins.\"computer-use@openai-bundled\".enabled=false"))
        XCTAssertTrue(args.contains("model_reasoning_effort=\"low\""))
        XCTAssertTrue(args.contains("gpt-5.4-mini"))
        XCTAssertEqual(args.last, "-")
    }

    func testClaudeUnderstandingArgsDisableToolsAndRequireSchema() {
        let args = ClaudeUnderstandingArgumentBuilder.build(schema: #"{"type":"object"}"#, modelOverride: "sonnet")

        XCTAssertTrue(args.contains("-p"))
        XCTAssertTrue(args.contains("--output-format"))
        XCTAssertTrue(args.contains("json"))
        XCTAssertTrue(args.contains("--json-schema"))
        XCTAssertTrue(args.contains(#"{"type":"object"}"#))
        XCTAssertTrue(args.contains("--tools"))
        XCTAssertTrue(args.contains(""))
        XCTAssertTrue(args.contains("--disable-slash-commands"))
        XCTAssertTrue(args.contains("--permission-mode"))
        XCTAssertTrue(args.contains("dontAsk"))
        XCTAssertTrue(args.contains("--no-session-persistence"))
        XCTAssertTrue(args.contains("sonnet"))
    }

    func testVisionOnlyUnderstandingBlocksSidebarRowsEvenWithHighOCRConfidence() async throws {
        let request = VisualUnderstandingRequest(
            prompt: "export first 10 Spotify liked songs to csv",
            targetTask: "Export visible Spotify Liked Songs rows to CSV.",
            requestedCount: 10,
            screenshotPath: URL(fileURLWithPath: "/tmp/spotify.png"),
            observations: [
                ocr("What do you want to play?", x: 0.10, y: 0.90, confidence: 1.0),
                ocr("Create", x: 0.12, y: 0.82, confidence: 1.0),
                ocr("Playlists", x: 0.12, y: 0.76, confidence: 1.0),
                ocr("Recents", x: 0.12, y: 0.70, confidence: 1.0)
            ],
            parserResult: VisualRowParser().parseSpotifyLikedSongs(
                observations: [
                    ocr("What do you want to play?", x: 0.10, y: 0.90, confidence: 1.0),
                    ocr("Create", x: 0.12, y: 0.82, confidence: 1.0),
                    ocr("Playlists", x: 0.12, y: 0.76, confidence: 1.0),
                    ocr("Recents", x: 0.12, y: 0.70, confidence: 1.0)
                ],
                requestedCount: 10
            )
        )

        let result = try await VisionOnlyUnderstandingConnector().analyzeVisualExtraction(request)

        XCTAssertEqual(result.saveRecommendation, .blocked)
        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertFalse(result.isTargetScreen)
        XCTAssertTrue(result.recommendedRetryAction?.contains("navigation or search UI") == true)
    }

    func testVisionOnlyUnderstandingAllowsValidLikedSongsRows() async throws {
        let observations = [
            ocr("Liked Songs", x: 0.10, y: 0.92),
            ocr("Song A", x: 0.12, y: 0.78),
            ocr("Artist A", x: 0.36, y: 0.78),
            ocr("Album A", x: 0.58, y: 0.78)
        ]
        let request = VisualUnderstandingRequest(
            prompt: "export first 1 Spotify liked songs to csv",
            targetTask: "Export visible Spotify Liked Songs rows to CSV.",
            requestedCount: 1,
            screenshotPath: URL(fileURLWithPath: "/tmp/spotify.png"),
            observations: observations,
            parserResult: VisualRowParser().parseSpotifyLikedSongs(
                observations: observations,
                requestedCount: 1
            )
        )

        let result = try await VisionOnlyUnderstandingConnector().analyzeVisualExtraction(request)

        XCTAssertEqual(result.saveRecommendation, .safeToSave)
        XCTAssertEqual(result.rows.map(\.title), ["Song A"])
        XCTAssertTrue(result.semanticConfidence >= 0.80)
    }

    func testVisualRowParserBuildsOrderedTrackRowsFromFakeOCR() {
        let observations = [
            ocr("Liked Songs", x: 0.10, y: 0.90),
            ocr("Title", x: 0.10, y: 0.84),
            ocr("Back In Black", x: 0.12, y: 0.78),
            ocr("AC/DC", x: 0.36, y: 0.78),
            ocr("Back In Black", x: 0.58, y: 0.78),
            ocr("The Chain", x: 0.12, y: 0.70),
            ocr("Fleetwood Mac", x: 0.36, y: 0.70),
            ocr("Rumours", x: 0.58, y: 0.70)
        ]

        let result = VisualRowParser().parseSpotifyLikedSongs(observations: observations, requestedCount: 2)

        XCTAssertEqual(result.rows.map(\.title), ["Back In Black", "The Chain"])
        XCTAssertEqual(result.rows.map(\.artists), ["AC/DC", "Fleetwood Mac"])
        XCTAssertEqual(result.rows.map(\.albumOrSource), ["Back In Black", "Rumours"])
        XCTAssertTrue(result.warnings.isEmpty)
    }

    func testVisualRowParserWarnsForLowConfidenceOCR() {
        let observations = [
            ocr("One More Time", x: 0.12, y: 0.78, confidence: 0.40),
            ocr("Daft Punk", x: 0.36, y: 0.78, confidence: 0.42),
            ocr("Discovery", x: 0.58, y: 0.78, confidence: 0.44)
        ]

        let result = VisualRowParser().parseSpotifyLikedSongs(observations: observations, requestedCount: 1)

        XCTAssertEqual(result.rows.count, 1)
        XCTAssertTrue(result.warnings.contains { $0.contains("low OCR confidence") })
    }

    func testVisualRowParserWarnsWhenFewerThanRequestedRowsAreVisible() {
        let observations = [
            ocr("One More Time", x: 0.12, y: 0.78),
            ocr("Daft Punk", x: 0.36, y: 0.78),
            ocr("Discovery", x: 0.58, y: 0.78)
        ]

        let result = VisualRowParser().parseSpotifyLikedSongs(observations: observations, requestedCount: 10)

        XCTAssertEqual(result.rows.count, 1)
        XCTAssertTrue(result.warnings.contains { $0.contains("Only 1 visible row") })
    }

    func testCSVWriterEscapesFieldsAndVerifierChecksSchema() throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let output = context.outputRoot.appendingPathComponent("liked.csv")
        let preview = ExtractionPreview(
            taskID: UUID(),
            requestedCount: 1,
            rows: [
                ExtractedTrackRow(
                    index: 1,
                    title: "Hello, \"World\"",
                    artists: "Artist\nName",
                    albumOrSource: "Album, Deluxe",
                    confidence: 0.91,
                    rawOCR: "Hello, \"World\"\nArtist"
                )
            ],
            warnings: [],
            sourceScreenshotPath: context.workspaceRoot.appendingPathComponent("proof.png"),
            proposedOutputPath: output,
            createdAt: Date(timeIntervalSince1970: 1)
        )

        let written = try context.csvWriter.write(preview: preview, context: context)
        let csv = try String(contentsOf: written, encoding: .utf8)

        XCTAssertTrue(csv.contains("\"Hello, \"\"World\"\"\""))
        XCTAssertTrue(csv.contains("\"Artist\nName\""))
        XCTAssertNoThrow(try context.csvWriter.verifyCSV(at: written, expectedRowCount: 1))

        let bad = context.outputRoot.appendingPathComponent("bad.csv")
        try "index,title\n1,\n".write(to: bad, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try context.csvWriter.verifyCSV(at: bad, expectedRowCount: 1))
    }

    func testSaveExtractionPreviewRejectsWritesOutsideManagedOutputs() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let runner = AgentRunner(context: context, llmPlanClient: nil)
        let task = try await runner.prepare(prompt: "export first 10 Spotify liked songs to csv")
        let preview = ExtractionPreview(
            taskID: task.id,
            requestedCount: 1,
            rows: [ExtractedTrackRow(index: 1, title: "Song", artists: "Artist", albumOrSource: "Album", confidence: 0.9, rawOCR: "Song | Artist | Album")],
            warnings: [],
            sourceScreenshotPath: context.workspaceRoot.appendingPathComponent("proof.png"),
            proposedOutputPath: root.appendingPathComponent("outside.csv"),
            createdAt: Date(timeIntervalSince1970: 1)
        )

        XCTAssertThrowsError(try runner.saveExtractionPreview(preview, for: task))
    }

    func testSaveExtractionPreviewRejectsBlockedUnderstandingResult() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let runner = AgentRunner(context: context, llmPlanClient: nil)
        let task = try await runner.prepare(prompt: "export first 10 Spotify liked songs to csv")
        let preview = ExtractionPreview(
            taskID: task.id,
            requestedCount: 10,
            rows: [],
            warnings: ["Wrong region"],
            sourceScreenshotPath: context.workspaceRoot.appendingPathComponent("proof.png"),
            proposedOutputPath: context.outputRoot.appendingPathComponent("blocked.csv"),
            understandingResult: VisualUnderstandingResult(
                isTargetScreen: false,
                targetRegion: nil,
                semanticConfidence: 0.2,
                ocrConfidence: 1.0,
                rows: [],
                rejectedOCR: ["Playlists"],
                warnings: ["Wrong region"],
                recommendedRetryAction: "Retry capture after focusing the song list.",
                saveRecommendation: .blocked
            ),
            createdAt: Date(timeIntervalSince1970: 1)
        )

        XCTAssertThrowsError(try runner.saveExtractionPreview(preview, for: task)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Retry capture"))
        }
    }

    func testVisualExtractionRunProducesPreviewAndSaveCreatesCSVSummary() async throws {
        let root = try makeTempRoot()
        let libraryClient = RecordingSpotifyLibraryClient()
        let screenCapture = RecordingScreenCaptureClient()
        let context = makeContext(
            root: root,
            spotifyLibraryClient: libraryClient,
            windowLocator: RecordingWindowLocator(),
            screenCaptureClient: screenCapture,
            ocrClient: FakeOCRClient(observations: [
                ocr("Song A", x: 0.12, y: 0.78),
                ocr("Artist A", x: 0.36, y: 0.78),
                ocr("Album A", x: 0.58, y: 0.78),
                ocr("Song B", x: 0.12, y: 0.70),
                ocr("Artist B", x: 0.36, y: 0.70),
                ocr("Album B", x: 0.58, y: 0.70)
            ])
        )
        let runner = AgentRunner(context: context, llmPlanClient: nil)
        let task = try await runner.prepare(prompt: "export first 2 Spotify liked songs to csv")

        let events = await collect(runner.run(task: task))
        let preview = try XCTUnwrap(events.compactMap(\.extractionPreview).last)

        XCTAssertTrue(libraryClient.didOpenLikedSongs)
        XCTAssertNotNil(screenCapture.capturedOutput)
        XCTAssertEqual(preview.rows.map(\.title), ["Song A", "Song B"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: preview.proposedOutputPath.path))
        XCTAssertTrue(events.last(where: { $0.kind == .completed })?.artifactPaths.isEmpty == true)

        let summary = try runner.saveExtractionPreview(preview, for: task)

        XCTAssertTrue(FileManager.default.fileExists(atPath: preview.proposedOutputPath.path))
        XCTAssertEqual(summary.verificationStatus, .passed)
        XCTAssertTrue(summary.artifactPaths.contains(preview.proposedOutputPath))
        XCTAssertTrue(summary.verifierMessage.contains("Verified 2 Spotify liked song rows"))
    }

    private func makeContext(
        root: URL,
        docConverter: any DocConverter = MockDocConverter(),
        spotifyCatalogResolver: any SpotifyCatalogResolver = FakeSpotifyCatalogResolver(),
        spotifyAppClient: any SpotifyAppClient = RecordingSpotifyAppClient(),
        spotifyLibraryClient: any SpotifyLibraryClient = RecordingSpotifyLibraryClient(),
        windowLocator: any WindowLocator = RecordingWindowLocator(),
        screenCaptureClient: any ScreenCaptureClient = RecordingScreenCaptureClient(),
        ocrClient: any OCRClient = FakeOCRClient(),
        understandingConnector: any UnderstandingConnector = VisionOnlyUnderstandingConnector(),
        permissionChecker: any MacPermissionChecker = FakeMacPermissionChecker(),
        screenCapturePermissionProbe: any ScreenCapturePermissionProbe = FakeScreenCapturePermissionProbe(),
        hackerNewsClient: any HackerNewsClient = FixtureHackerNewsClient(),
        allowedReadRoots: [URL] = []
    ) -> AgentContext {
        AgentContext(
            workspaceRoot: root.appendingPathComponent("workspace", isDirectory: true),
            outputRoot: root.appendingPathComponent("Outputs", isDirectory: true),
            docConverter: docConverter,
            hackerNewsClient: hackerNewsClient,
            urlPresenter: NoopURLPresenter(),
            spotifyCatalogResolver: spotifyCatalogResolver,
            spotifyAppClient: spotifyAppClient,
            spotifyLibraryClient: spotifyLibraryClient,
            windowLocator: windowLocator,
            screenCaptureClient: screenCaptureClient,
            ocrClient: ocrClient,
            understandingConnector: understandingConnector,
            permissionChecker: permissionChecker,
            screenCapturePermissionProbe: screenCapturePermissionProbe,
            allowedReadRoots: allowedReadRoots,
            dateProvider: { Date(timeIntervalSince1970: 1_775_000_000) }
        )
    }

    private func makeTempRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgentCoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func createMinimalDocxFixture(at url: URL) throws {
        let packageRoot = url
            .deletingLastPathComponent()
            .appendingPathComponent("docx-fixture-\(UUID().uuidString)", isDirectory: true)
        let relsDirectory = packageRoot.appendingPathComponent("_rels", isDirectory: true)
        let wordDirectory = packageRoot.appendingPathComponent("word", isDirectory: true)
        try FileManager.default.createDirectory(at: relsDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: wordDirectory, withIntermediateDirectories: true)

        try """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
        </Types>
        """.write(
            to: packageRoot.appendingPathComponent("[Content_Types].xml"),
            atomically: true,
            encoding: .utf8
        )

        try """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """.write(
            to: relsDirectory.appendingPathComponent(".rels"),
            atomically: true,
            encoding: .utf8
        )

        try """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:body>
            <w:p><w:r><w:t>Agent Uses Computer DOCX fixture</w:t></w:r></w:p>
            <w:sectPr><w:pgSz w:w="12240" w:h="15840"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/></w:sectPr>
          </w:body>
        </w:document>
        """.write(
            to: wordDirectory.appendingPathComponent("document.xml"),
            atomically: true,
            encoding: .utf8
        )

        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let result = try Process.runAndCapture(
            "/usr/bin/zip",
            arguments: ["-q", "-r", url.path, "."],
            currentDirectory: packageRoot
        )
        guard result.terminationStatus == 0 else {
            throw NSError(
                domain: "AgentCoreTests",
                code: Int(result.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: "Could not create DOCX fixture: \(result.standardError)"]
            )
        }
        try? FileManager.default.removeItem(at: packageRoot)
    }

    private static func libreOfficeSofficePath() -> String? {
        [
            "/opt/homebrew/bin/soffice",
            "/usr/local/bin/soffice",
            "/Applications/LibreOffice.app/Contents/MacOS/soffice"
        ].first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    private func writeBytes(count: Int, to url: URL) throws {
        try Data(repeating: UInt8(count % 256), count: count).write(to: url)
    }

    private func collect(_ stream: AsyncStream<TaskEvent>) async -> [TaskEvent] {
        var events: [TaskEvent] = []
        for await event in stream {
            events.append(event)
        }
        return events
    }

    private func ocr(
        _ text: String,
        x: CGFloat,
        y: CGFloat,
        confidence: Double = 0.92
    ) -> OCRObservation {
        OCRObservation(
            text: text,
            confidence: confidence,
            boundingBox: CGRect(x: x, y: y, width: 0.18, height: 0.02)
        )
    }
}

private struct FakeMacPermissionChecker: MacPermissionChecker {
    var accessibilityTrusted = true
    var screenCaptureTrusted = true
}

private actor CancellationProbe {
    private var cancelled = false

    func markCancelled() {
        cancelled = true
    }

    func wasCancelled() -> Bool {
        cancelled
    }
}

private struct SlowCancellableRecipe: Recipe {
    let name = "SlowCancellable"
    let descriptor = RecipeDescriptor(
        name: "SlowCancellable",
        displayName: "Slow Cancellable",
        summary: "waits until cancelled",
        examples: ["run slowly"],
        intentKeywords: ["slowly"],
        missingParameterMessage: "No missing parameters."
    )
    let probe: CancellationProbe

    func prepare(prompt: String, context: AgentContext) throws -> PreparedTask? {
        PreparedTask(
            id: UUID(),
            recipeName: name,
            prompt: prompt,
            inputSummary: ["Prompt: \(prompt)"],
            outputPaths: [],
            dryRunSummary: ["Wait for cancellation"],
            safetyWarnings: [],
            stageLabels: ["Wait"],
            metadata: [:],
            createdAt: Date()
        )
    }

    func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL] {
        emit(TaskEvent(kind: .stageChanged, stage: "Wait", message: "Waiting", progress: 0.4))
        do {
            try await Task.sleep(nanoseconds: 5_000_000_000)
        } catch is CancellationError {
            await probe.markCancelled()
            throw CancellationError()
        }
        return []
    }
}

private struct FakeScreenCapturePermissionProbe: ScreenCapturePermissionProbe {
    var result = ScreenCaptureProbeResult(
        status: .passed,
        message: "Fake screen capture probe passed.",
        evidencePath: URL(fileURLWithPath: "/tmp/fake-screen-capture-probe.png")
    )

    func probe(workspaceRoot: URL) -> ScreenCaptureProbeResult {
        result
    }
}

private struct FixtureHackerNewsClient: HackerNewsClient {
    var titles: [String] = []

    func topHeadlines(limit: Int) async throws -> [HNHeadline] {
        (1...limit).map {
            HNHeadline(
                id: $0,
                title: titles.indices.contains($0 - 1) ? titles[$0 - 1] : "Fixture headline \($0)",
                url: URL(string: "https://example.com/story-\($0)")!
            )
        }
    }
}

private struct FakeLLMPlanClient: LLMPlanClient {
    let draft: LLMPlanDraft

    func draftPlan(
        prompt: String,
        actionRegistry: ActionRegistry,
        planningContext: LLMPlanningContext
    ) async throws -> LLMPlanDraft {
        draft
    }
}

private struct FakeSpotifyCatalogResolver: SpotifyCatalogResolver {
    let isConfigured: Bool
    let candidate: SpotifyTrackCandidate

    init(
        isConfigured: Bool = true,
        candidate: SpotifyTrackCandidate = SpotifyTrackCandidate(
            query: "shoot to thrill",
            name: "Shoot to Thrill",
            artist: "AC/DC",
            album: "Back in Black",
            uri: "spotify:track:shoot2thrill",
            externalURL: URL(string: "https://open.spotify.com/track/shoot2thrill")
        )
    ) {
        self.isConfigured = isConfigured
        self.candidate = candidate
    }

    func resolveTrack(query: String) async throws -> SpotifyTrackCandidate {
        guard isConfigured else {
            throw AgentError.missingDependency("missing spotify credentials")
        }
        return SpotifyTrackCandidate(
            query: query,
            name: candidate.name,
            artist: candidate.artist,
            album: candidate.album,
            uri: candidate.uri,
            externalURL: candidate.externalURL
        )
    }
}

private final class RecordingSpotifyAppClient: SpotifyAppClient {
    var isInstalled: Bool
    var scriptingSupported: Bool
    private(set) var didOpen = false
    private(set) var playedURI: String?
    private(set) var searchedQuery: String?
    private var playback: SpotifyPlaybackState?
    private var playbackSequence: [SpotifyPlaybackState]

    init(
        isInstalled: Bool = true,
        scriptingSupported: Bool = true,
        playback: SpotifyPlaybackState? = nil,
        playbackSequence: [SpotifyPlaybackState] = []
    ) {
        self.isInstalled = isInstalled
        self.scriptingSupported = scriptingSupported
        self.playback = playback
        self.playbackSequence = playbackSequence
    }

    func open() throws {
        didOpen = true
    }

    func playTrack(uri: String) throws {
        playedURI = uri
        if playback == nil {
            playback = SpotifyPlaybackState(
                playerState: "playing",
                trackName: "Shoot to Thrill",
                artist: "AC/DC",
                album: "Back in Black",
                uri: uri
            )
        }
    }

    func searchAndPlayTopResult(query: String) throws {
        searchedQuery = query
        if playback == nil {
            playback = SpotifyPlaybackState(
                playerState: "playing",
                trackName: "Shoot to Thrill",
                artist: "AC/DC",
                album: "Back in Black",
                uri: "spotify:track:shoot2thrill"
            )
        }
    }

    func currentPlayback() throws -> SpotifyPlaybackState {
        if !playbackSequence.isEmpty {
            let next = playbackSequence.removeFirst()
            playback = next
            return next
        }

        return playback ?? SpotifyPlaybackState(
            playerState: "stopped",
            trackName: "",
            artist: "",
            album: "",
            uri: ""
        )
    }
}

private final class RecordingSpotifyLibraryClient: SpotifyLibraryClient {
    var isInstalled: Bool
    private(set) var didOpenLikedSongs = false

    init(isInstalled: Bool = true) {
        self.isInstalled = isInstalled
    }

    func openLikedSongs() throws {
        guard isInstalled else {
            throw AgentError.missingDependency("Spotify is missing")
        }
        didOpenLikedSongs = true
    }
}

private struct RecordingWindowLocator: WindowLocator {
    let window: MacWindowInfo

    init(window: MacWindowInfo = MacWindowInfo(
        windowID: 42,
        ownerName: "Spotify",
        title: "Spotify",
        bounds: CGRect(x: 0, y: 0, width: 900, height: 700)
    )) {
        self.window = window
    }

    func locateWindow(ownerName: String) throws -> MacWindowInfo {
        guard ownerName == window.ownerName else {
            throw AgentError.executionFailed("missing window")
        }
        return window
    }
}

private final class RecordingScreenCaptureClient: ScreenCaptureClient {
    private(set) var capturedOutput: URL?

    func capture(window: MacWindowInfo, to outputURL: URL) throws -> URL {
        capturedOutput = outputURL
        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("fake-screenshot".utf8).write(to: outputURL)
        return outputURL
    }
}

private struct FakeOCRClient: OCRClient {
    var isAvailable: Bool
    var observations: [OCRObservation]

    init(isAvailable: Bool = true, observations: [OCRObservation] = []) {
        self.isAvailable = isAvailable
        self.observations = observations
    }

    func recognizeText(in imageURL: URL) throws -> [OCRObservation] {
        observations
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
    static func runAndCapture(
        _ executable: String,
        arguments: [String],
        currentDirectory: URL? = nil
    ) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectory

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

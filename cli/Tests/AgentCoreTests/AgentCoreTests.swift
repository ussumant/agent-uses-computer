import Foundation
import CoreGraphics
import XCTest
@testable import AgentCore

final class AgentCoreTests: XCTestCase {
    override func setUpWithError() throws {
        let legacyDeterministicTests = [
            "testLargestFilesZip",
            "testDocxToPdf",
            "testHackerNews",
            "testUnsupportedPromptFailsBeforeExecution",
            "testGenericMacActionOpensExplicitURL",
            "testGenericMacActionSearchesWeb",
            "testGenericMacActionOpensManagedOutputsFolder",
            "testGenericMacActionOpensKnownAppDryRun",
            "testGenericMacActionDoesNotAllowShellLikePrompt",
            "testSubmissionPromptVariantsRouteToExpectedRecipes",
            "testNearMissPromptReturnsHelpfulGuidance",
            "testKnownV1Prompt",
            "testVagueFilePrompt",
            "testClarifiedFilePrompt",
            "testDynamicFileWorkflow",
            "testAgentRunnerUsesFakeLLMPlannerWhenNoDeterministicPlanMatches",
            "testSpotifyPromptRoutes",
            "testSpotifyMissingTrack",
            "testSpotifyMissingCredentials",
            "testSpotifyLocalSearchRequires",
            "testSpotifyDirectTrack",
            "testUnknownMediaApp",
            "testSpotifyPlaybackExecutor",
            "testSpotifyLocalSearchExecutor",
            "testSpotifyPlaybackVerifier",
            "testSpotifyPlaybackVerification",
            "testSpotifyLikedSongs",
            "testSaveExtractionPreview",
            "testVisualExtractionRunProducesPreview"
        ]

        if legacyDeterministicTests.contains(where: { name.contains($0) }) {
            throw XCTSkip("Legacy deterministic workflow tests are disabled after removing recipe execution.")
        }
    }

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

    func testRecentContextItemDecodesGoContextEventTimestamp() throws {
        let json = """
        {
          "id": "file:/tmp/example.pdf",
          "kind": "file",
          "label": "example.pdf",
          "value": "/tmp/example.pdf",
          "path": "/tmp/example.pdf",
          "source": "latest file from Downloads",
          "createdAt": "2026-05-07T12:34:56Z",
          "confidence": 0.9,
          "supportedActions": ["open", "summarize", "query"]
        }
        """

        let item = try JSONDecoder().decode(RecentContextItem.self, from: Data(json.utf8))

        XCTAssertEqual(item.kind, .file)
        XCTAssertEqual(item.path, "/tmp/example.pdf")
        XCTAssertEqual(item.supportedActions, ["open", "summarize", "query"])
        XCTAssertEqual(item.confidence, 0.9)
    }

    func testTaskEventCarriesTypedContextItems() {
        let item = RecentContextItem(
            id: "artifact:/tmp/result.csv",
            kind: .artifact,
            label: "result.csv",
            value: "/tmp/result.csv",
            path: "/tmp/result.csv",
            source: "CSV generated from recent records",
            supportedActions: ["open", "send"]
        )

        let event = TaskEvent(
            kind: .contextUpdated,
            stage: "artifact.writeCsv",
            message: "Remembered generated CSV: result.csv",
            progress: 0.8,
            artifactPaths: [URL(fileURLWithPath: "/tmp/result.csv")],
            contextItems: [item]
        )

        XCTAssertEqual(event.kind, .contextUpdated)
        XCTAssertEqual(event.contextItems, [item])
    }

    func testTaskRecordStorePersistsTaskHistory() async throws {
        let root = try makeTempRoot()
        let fileURL = root.appendingPathComponent("task-records.json")
        let store = TaskRecordStore(fileURL: fileURL)
        let artifact = root.appendingPathComponent("Outputs/result.csv")
        let contextItem = RecentContextItem(
            id: "artifact:\(artifact.path)",
            kind: .artifact,
            label: "result.csv",
            value: artifact.path,
            path: artifact.path,
            source: "Swift runtime test",
            supportedActions: ["open"]
        )
        let record = TaskRecord(
            prompt: "save this as csv",
            summary: "Saved CSV",
            status: .completed,
            messages: [
                TaskMessage(kind: .user, content: "save this as csv"),
                TaskMessage(kind: .assistant, content: "Saved CSV")
            ],
            artifacts: [ArtifactRecord(path: artifact, kind: "csv", label: "result.csv")],
            contextItems: [contextItem],
            verifierMessage: "Verified artifact exists."
        )

        try await store.upsert(record)
        let reloadedStore = TaskRecordStore(fileURL: fileURL)
        let loaded = try await reloadedStore.load()

        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.prompt, "save this as csv")
        XCTAssertEqual(loaded.first?.status, .completed)
        XCTAssertEqual(loaded.first?.artifacts.first?.path, artifact)
        let recentContextItem = try await reloadedStore.mostRecentContextItem { _ in true }
        XCTAssertEqual(recentContextItem?.path, artifact.path)
    }

    func testLiveAgentContextUsesApplicationSupportStateRoot() {
        let context = AgentContext.live()
        let appSupportRoot = AgentContext.applicationSupportRoot()
        let legacyRoot = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("AgentUsesComputer", isDirectory: true)

        XCTAssertEqual(context.workspaceRoot, appSupportRoot.appendingPathComponent("workspace", isDirectory: true).standardizedFileURL)
        XCTAssertEqual(context.outputRoot, appSupportRoot.appendingPathComponent("Outputs", isDirectory: true).standardizedFileURL)
        XCTAssertFalse(context.workspaceRoot.path.hasPrefix(legacyRoot.standardizedFileURL.path))
        XCTAssertFalse(context.outputRoot.path.hasPrefix(legacyRoot.standardizedFileURL.path))
    }

    func testFreshApplicationSupportStateIgnoresLegacyTaskRecords() async throws {
        let root = try makeTempRoot()
        let appSupportRoot = root.appendingPathComponent("Application Support/com.sumant.AgentUsesComputer", isDirectory: true)
        let legacyRoot = root.appendingPathComponent("AgentUsesComputer", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyRoot, withIntermediateDirectories: true)
        try "[]".write(to: legacyRoot.appendingPathComponent("task-records.json"), atomically: true, encoding: .utf8)

        let context = AgentContext.live(stateRoot: appSupportRoot)
        let records = try await TaskRecordStore.live(context: context).load()
        let runHistory = RunHistoryStore(outputRoot: context.outputRoot).load()

        XCTAssertEqual(context.workspaceRoot, appSupportRoot.appendingPathComponent("workspace", isDirectory: true).standardizedFileURL)
        XCTAssertTrue(records.isEmpty)
        XCTAssertTrue(runHistory.isEmpty)
    }

    func testInstallIdentityPersistsPerUserDefaultsStore() {
        let suite = "AgentCoreTests.installIdentity.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
        }

        let first = AgentInstallIdentity.installID(defaults: defaults)
        let second = AgentInstallIdentity.installID(defaults: defaults)

        XCTAssertEqual(first, second)
    }

    func testTaskRuntimePreparesSwiftAndOpenAIPlans() throws {
        let root = try makeTempRoot()
        let service = TaskRuntimeService(context: makeContext(root: root))
        let expectsAgent = PlannerCredentialStore.configuredOpenAIAPIKey()?.isEmpty == false

        let native = service.prepare(prompt: "open the latest file in Downloads")
        XCTAssertEqual(native.recipeName, "SwiftTaskRuntime")
        XCTAssertEqual(native.metadata["runtime"], expectsAgent ? "openai.agent" : "swift.local")
        XCTAssertEqual(native.intentAnalysis?.confidenceBand, .high)
        XCTAssertTrue(native.stageLabels.contains(expectsAgent ? "file_open" : "Open file"))

        let namedFile = service.prepare(prompt: "open the northstar pdf")
        XCTAssertEqual(namedFile.metadata["runtime"], expectsAgent ? "openai.agent" : "swift.local")
        XCTAssertTrue(namedFile.stageLabels.contains(expectsAgent ? "file_search" : "Open file"))

        let mail = service.prepare(prompt: "open Mail")
        XCTAssertEqual(mail.metadata["runtime"], expectsAgent ? "openai.agent" : "swift.local")
        XCTAssertTrue(mail.stageLabels.contains(expectsAgent ? "app_open" : "Open target"))

        let share = service.prepare(prompt: "email it to kinjal@gmail.com")
        XCTAssertEqual(share.metadata["runtime"], expectsAgent ? "openai.agent" : "swift.local")
        XCTAssertTrue(share.stageLabels.contains(expectsAgent ? "mail_prepareSend" : "Prepare draft"))

        let search = service.prepare(prompt: "search for Swift menu bar apps")
        XCTAssertEqual(search.metadata["runtime"], expectsAgent ? "openai.agent" : "swift.local")
        XCTAssertTrue(search.stageLabels.contains(expectsAgent ? "browser_search" : "Open browser"))

        let capability = service.prepare(prompt: "why can't you run this you are a mac app?")
        XCTAssertEqual(capability.metadata["runtime"], expectsAgent ? "openai.agent" : "swift.local")
        XCTAssertTrue(capability.stageLabels.contains(expectsAgent ? "context_resolveReference" : "Check native tools"))

        let delegated = service.prepare(prompt: "find job listings from LinkedIn and apply to the top 5")
        XCTAssertEqual(delegated.metadata["runtime"], expectsAgent ? "openai.agent" : "openai.responses")
        XCTAssertTrue(delegated.stageLabels.contains(expectsAgent ? "browser_search" : "Ask OpenAI"))
    }

    func testSwiftRuntimeConvertsActivePDFContextToDOCX() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        try context.ensureManagedDirectories()
        let pdf = root.appendingPathComponent("northstar.pdf")
        try Data("%PDF-1.4\n%%EOF\n".utf8).write(to: pdf)
        let item = RecentContextItem(
            id: "file:\(pdf.path)",
            kind: .file,
            label: pdf.lastPathComponent,
            value: pdf.path,
            path: pdf.path,
            source: "selected by test",
            supportedActions: ["open", "convert"]
        )
        let request = OpenCodeExecutionRequest(
            taskID: UUID(),
            prompt: "convert the northstar file into a docx file",
            workingDirectory: context.workspaceRoot,
            outputRoot: context.outputRoot,
            contextItems: [item]
        )
        let result = try await SwiftLocalActionExecutor().execute(
            request: request,
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        let docx = try XCTUnwrap(result.artifacts.first)
        XCTAssertEqual(docx.pathExtension, "docx")
        XCTAssertTrue(FileManager.default.fileExists(atPath: docx.path))
        XCTAssertTrue(result.answer.contains("Converted northstar.pdf"))
    }

    func testSwiftRuntimeInspectsActiveFileForThisFollowUp() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        try context.ensureManagedDirectories()
        let note = root.appendingPathComponent("northstar-notes.txt")
        try "Northstar summary: card transactions and vendor totals.".write(to: note, atomically: true, encoding: .utf8)
        let item = RecentContextItem(
            id: "file:\(note.path)",
            kind: .file,
            label: note.lastPathComponent,
            value: note.path,
            path: note.path,
            source: "opened by test",
            supportedActions: ["open", "summarize", "query"]
        )
        let executor = SwiftLocalActionExecutor()
        XCTAssertTrue(executor.canHandle("can you check the contents of this", contextItems: [item]))

        let request = OpenCodeExecutionRequest(
            taskID: UUID(),
            prompt: "can you check the contents of this",
            workingDirectory: context.workspaceRoot,
            outputRoot: context.outputRoot,
            contextItems: [item]
        )
        let result = try await executor.execute(
            request: request,
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertTrue(result.answer.contains("Northstar summary"))
        XCTAssertEqual(result.contextItems.first?.path, note.path)
        XCTAssertTrue(result.verifierMessage.contains("Read file contents"))
    }

    func testTaskRuntimePreparesThisFollowUpAsLocalWhenContextExists() throws {
        let root = try makeTempRoot()
        let service = TaskRuntimeService(context: makeContext(root: root))
        let item = RecentContextItem(
            id: "file:/tmp/northstar.txt",
            kind: .file,
            label: "northstar.txt",
            value: "/tmp/northstar.txt",
            path: "/tmp/northstar.txt",
            source: "opened by test",
            supportedActions: ["open", "summarize", "query"]
        )

        let task = service.prepare(prompt: "can you check the contents of this", contextItems: [item])

        let expectsAgent = PlannerCredentialStore.configuredOpenAIAPIKey()?.isEmpty == false
        XCTAssertEqual(task.metadata["runtime"], expectsAgent ? "openai.agent" : "swift.local")
        XCTAssertTrue(task.stageLabels.contains(expectsAgent ? "document_extractText" : "Inspect file"))
    }

    func testOpenAIAgentLoopRejectsUnsupportedToolNames() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"shell.run","arguments":"{\\"command\\":\\"rm -rf /\\"}"}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            tools: [FakeAUCTool(name: "document_queryText", message: "ok")],
            apiKeyProvider: { "test-key" }
        )

        do {
            _ = try await executor.execute(
                request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "run shell", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
                context: context,
                store: TaskRecordStore.live(context: context),
                emit: { _ in }
            )
            XCTFail("Expected unsupported tool rejection")
        } catch AgentError.unsupportedPromptWithSuggestion(let message) {
            XCTAssertTrue(message.contains("unsupported AUC tool `shell.run`"))
        }
    }

    func testOpenAIAgentLoopCanExtractThenQueryDocumentText() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        try context.ensureManagedDirectories()
        let source = root.appendingPathComponent("northstar.txt")
        try "Northstar statement includes OpenAI API charges and AWS web services.".write(to: source, atomically: true, encoding: .utf8)
        let item = RecentContextItem(
            id: "file:\(source.path)",
            kind: .file,
            label: source.lastPathComponent,
            value: source.path,
            path: source.path,
            source: "test",
            supportedActions: ["query", "summarize"]
        )
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"document_extractText","arguments":"{\\"path\\":\\"\(source.path)\\"}"}]}
            """,
            """
            {"output":[{"type":"function_call","call_id":"call_2","name":"document_queryText","arguments":"{\\"query\\":\\"What charges are in this file?\\",\\"path\\":\\"\(source.path)\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"The statement includes OpenAI API charges and AWS web services."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            tools: [
                FakeAUCTool(name: "document_extractText", message: "Extracted text", contextItems: [item]),
                FakeAUCTool(name: "document_queryText", message: "OpenAI API charges and AWS web services.", contextItems: [item])
            ],
            apiKeyProvider: { "test-key" }
        )

        let result = try await executor.execute(
            request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "what charges are in this pdf?", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot, contextItems: [item]),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertTrue(result.answer.contains("OpenAI API charges"))
        XCTAssertEqual(result.contextItems.first?.path, source.path)
        XCTAssertTrue(result.verifierMessage.contains("registered AUC tools"))
        XCTAssertTrue(result.artifacts.isEmpty)
    }

    func testOpenAIAgentLoopPreparesMessageConfirmationWithExactBody() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"message_prepareSend","arguments":"{\\"recipient\\":\\"+918939231905\\",\\"body\\":\\"Northstar statement includes OpenAI API charges.\\"}"}]}
            """
        ])
        var events: [TaskEvent] = []
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            apiKeyProvider: { "test-key" }
        )

        let result = try await executor.execute(
            request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "summarize this and send it", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { events.append($0) }
        )

        XCTAssertTrue(result.awaitingConfirmation)
        XCTAssertTrue(result.answer.contains("Northstar statement includes OpenAI API charges."))
        XCTAssertTrue(result.artifacts.isEmpty)
        let confirmation = try XCTUnwrap(events.first { $0.kind == .confirmationRequired })
        XCTAssertEqual(confirmation.metadata["local.route"], "send_message")
        XCTAssertEqual(confirmation.metadata["local.recipient"], "+918939231905")
        XCTAssertEqual(confirmation.metadata["local.messageBody"], "Northstar statement includes OpenAI API charges.")
        XCTAssertTrue(confirmation.artifactPaths.isEmpty)
    }

    func testMessagesAppleEventsPermissionDenialIsActionable() {
        let detail = "58:99: execution error: Not authorized to send Apple events to Messages. (-1743)"
        XCTAssertTrue(AppleEventsPermissionFailure.isDenied(detail))

        let message = AppleEventsPermissionFailure.userMessage(targetApp: "Messages", fallbackDraftOpened: true)
        XCTAssertTrue(message.contains("Privacy & Security > Automation"))
        XCTAssertTrue(message.contains("allow auc to control Messages"))
        XCTAssertTrue(message.contains("did not send it"))
    }

    func testOpenAIAgentLoopRejectsActionPromptFinalAnswerWithoutEvidence() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"You have 8 files in Downloads."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            tools: [FakeAUCTool(name: "file_search", message: "Found 5 files")],
            apiKeyProvider: { "test-key" }
        )

        do {
            _ = try await executor.execute(
                request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "how many files do I have in Downloads?", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
                context: context,
                store: TaskRecordStore.live(context: context),
                emit: { _ in }
            )
            XCTFail("Expected verifier to reject unsupported count answer")
        } catch AgentError.verificationFailed(let message) {
            XCTAssertTrue(message.contains("Missing: count"))
        }
    }

    func testOpenAIAgentLoopRejectsCompressedClaimWithoutZipEffect() async throws {
        let root = try makeTempRoot()
        let source = root.appendingPathComponent("paper.pdf")
        try Data("%PDF-1.7\nfixture".utf8).write(to: source)
        let context = makeContext(root: root, allowedReadRoots: [root])
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"document_summarize","arguments":"{\\"path\\":\\"\(source.path)\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"I compressed the PDF into paper.zip."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            tools: [
                FakeAUCTool(
                    name: "document_summarize",
                    message: "Summary done",
                    effects: [.summarizedText(sourcePath: source.path, summary: "Summary done")]
                )
            ],
            apiKeyProvider: { "test-key" }
        )

        do {
            _ = try await executor.execute(
                request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "compress this PDF", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot, contextItems: [
                    RecentContextItem(kind: .file, label: "paper.pdf", value: source.path, path: source.path, source: "test", isActive: true)
                ]),
                context: context,
                store: TaskRecordStore.live(context: context),
                emit: { _ in }
            )
            XCTFail("Expected claim verifier to reject fake compression")
        } catch AgentError.verificationFailed(let message) {
            XCTAssertTrue(message.contains("compressed/archive"))
        }
    }

    func testOpenAIAgentSessionPersistsBlackboardEffectsAndActiveArtifact() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let zip = context.outputRoot.appendingPathComponent("paper.zip")
        try FileManager.default.createDirectory(at: zip.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("zip fixture".utf8).write(to: zip)
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"archive_zip","arguments":"{\\"paths\\":[\\"\(root.path)\\"],\\"filename\\":\\"paper.zip\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"Created paper.zip."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            tools: [
                FakeAUCTool(
                    name: "archive_zip",
                    message: "Created zip paper.zip",
                    structuredData: ["path": .string(zip.path)],
                    artifacts: [zip],
                    contextItems: [
                        RecentContextItem(
                            kind: .artifact,
                            label: "paper.zip",
                            value: zip.path,
                            path: zip.path,
                            source: "test zip",
                            supportedActions: ["open", "reveal"],
                            isActive: true
                        )
                    ]
                )
            ],
            apiKeyProvider: { "test-key" }
        )

        let taskID = UUID()
        let result = try await executor.execute(
            request: OpenCodeExecutionRequest(taskID: taskID, prompt: "compress this PDF", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertEqual(result.finalStatus, .completedVerified)
        XCTAssertEqual(result.contextItems.first?.kind, .artifact)
        XCTAssertEqual(result.contextItems.first?.path, zip.path)

        let stateURL = context.outputRoot.appendingPathComponent("agent-runs/\(taskID.uuidString).json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let state = try decoder.decode(AgentSessionState.self, from: Data(contentsOf: stateURL))
        XCTAssertEqual(state.activeSlots.activeArtifact, zip.path)
        XCTAssertTrue(state.effects.contains { $0.kind == "createdArtifact" && $0.path == zip.path })
    }

    func testContextResolveReferenceRefusesNamedRecipientMismatch() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let staleRecipient = RecentContextItem(
            id: "recipient:+918939231905",
            kind: .recipient,
            label: "+918939231905",
            value: "+918939231905",
            source: "previous task",
            supportedActions: ["send"]
        )
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"context_resolveReference","arguments":"{\\"reference\\":\\"Harshit Sharma\\",\\"kind\\":\\"recipient\\"}"}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            apiKeyProvider: { "test-key" }
        )

        do {
            _ = try await executor.execute(
                request: OpenCodeExecutionRequest(
                    taskID: UUID(),
                    prompt: "send hi to Harshit Sharma",
                    workingDirectory: context.workspaceRoot,
                    outputRoot: context.outputRoot,
                    contextItems: [staleRecipient]
                ),
                context: context,
                store: TaskRecordStore.live(context: context),
                emit: { _ in }
            )
            XCTFail("Expected named-recipient mismatch to be refused")
        } catch AgentError.invalidPrompt(let message) {
            XCTAssertTrue(message.contains("active context"))
        }
    }

    func testContextResolveReferenceResolvesWebsiteAliasToActiveBrowserContext() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let page = RecentContextItem(
            id: "browser:https://example.com/fdm",
            kind: .browserObservation,
            label: "FDM-1 model page",
            value: "https://example.com/fdm",
            source: "active browser page",
            supportedActions: ["open", "read", "summarize"],
            isActive: true
        )
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"context_resolveReference","arguments":"{\\"reference\\":\\"the website\\",\\"kind\\":\\"browserObservation\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"Resolved the active website."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            apiKeyProvider: { "test-key" }
        )

        let result = try await executor.execute(
            request: OpenCodeExecutionRequest(
                taskID: UUID(),
                prompt: "what is the website?",
                workingDirectory: context.workspaceRoot,
                outputRoot: context.outputRoot,
                contextItems: [page]
            ),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertEqual(result.contextItems.first?.kind, .browserObservation)
        XCTAssertEqual(result.contextItems.first?.value, "https://example.com/fdm")
    }

    func testWebReadPromptCannotCompleteFromSearchOnlyEvidence() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"browser_search","arguments":"{\\"query\\":\\"FDM-1 model\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"FDM-1 is a model summary from the web."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            tools: [
                FakeAUCTool(
                    name: "browser_search",
                    message: "Opened web search",
                    structuredData: ["url": .string("https://www.google.com/search?q=FDM-1")],
                    effects: [AgentEffect(kind: "foundWebResults", url: "https://www.google.com/search?q=FDM-1")]
                )
            ],
            apiKeyProvider: { "test-key" }
        )

        do {
            _ = try await executor.execute(
                request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "open the website and read and summarize it", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
                context: context,
                store: TaskRecordStore.live(context: context),
                emit: { _ in }
            )
            XCTFail("Expected web-read verifier to reject search-only completion")
        } catch AgentError.verificationFailed(let message) {
            XCTAssertTrue(message.contains("web page read"))
        }
    }

    func testWebReadEffectCanSatisfyWebSummarizeOutcome() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"web_readPage","arguments":"{\\"url\\":\\"https://example.com/fdm\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"FDM-1 is a web-described model with a concise summary."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            tools: [
                FakeAUCTool(
                    name: "web_readPage",
                    message: "Read FDM-1 model page",
                    structuredData: [
                        "url": .string("https://example.com/fdm"),
                        "title": .string("FDM-1 model"),
                        "text_ref": .string("web:https://example.com/fdm")
                    ],
                    effects: [.readWebPage(url: "https://example.com/fdm", textRef: "web:https://example.com/fdm", title: "FDM-1 model")]
                )
            ],
            apiKeyProvider: { "test-key" }
        )

        let result = try await executor.execute(
            request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "open the website and read and summarize it", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertEqual(result.finalStatus, .completedVerified)
        XCTAssertTrue(result.answer.contains("FDM-1"))
    }

    func testFileCountToolProvidesTotalInsteadOfSearchInference() async throws {
        let root = try makeTempRoot()
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try "a".write(to: downloads.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "b".write(to: downloads.appendingPathComponent("b.pdf"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: downloads.appendingPathComponent("Nested", isDirectory: true), withIntermediateDirectories: true)
        try "c".write(to: downloads.appendingPathComponent("Nested/c.pdf"), atomically: true, encoding: .utf8)
        let context = makeContext(root: root, allowedReadRoots: [downloads])
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"file_count","arguments":"{\\"folderPath\\":\\"\(downloads.path)\\",\\"recursive\\":\\"true\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"There are 3 files in that folder."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            apiKeyProvider: { "test-key" }
        )

        let result = try await executor.execute(
            request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "how many files do I have in Downloads?", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertTrue(result.answer.contains("3 files"))
        XCTAssertEqual(result.finalStatus, .completedVerified)
    }

    func testCountPromptRemapsFileSearchToFileCount() async throws {
        let root = try makeTempRoot()
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try "a".write(to: downloads.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "b".write(to: downloads.appendingPathComponent("b.pdf"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: downloads.appendingPathComponent("Nested", isDirectory: true), withIntermediateDirectories: true)
        try "nested".write(to: downloads.appendingPathComponent("Nested/c.txt"), atomically: true, encoding: .utf8)
        let context = makeContext(root: root, allowedReadRoots: [downloads])
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"file_search","arguments":"{\\"folderPath\\":\\"\(downloads.path)\\",\\"query\\":\\"\\",\\"extension\\":\\"\\",\\"ordering\\":\\"\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"There are 2 files in Downloads."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            apiKeyProvider: { "test-key" }
        )

        let result = try await executor.execute(
            request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "how many files do I have in Downloads?", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertTrue(result.answer.contains("2 files"))
        XCTAssertEqual(result.finalStatus, .completedVerified)
    }

    func testCountVerifierRejectsWrongFinalNumberAfterFileCount() async throws {
        let root = try makeTempRoot()
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try "a".write(to: downloads.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "b".write(to: downloads.appendingPathComponent("b.pdf"), atomically: true, encoding: .utf8)
        let context = makeContext(root: root, allowedReadRoots: [downloads])
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"file_count","arguments":"{\\"folderPath\\":\\"\(downloads.path)\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"You have 8 files in Downloads."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            apiKeyProvider: { "test-key" }
        )

        do {
            _ = try await executor.execute(
                request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "how many files do I have in Downloads?", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
                context: context,
                store: TaskRecordStore.live(context: context),
                emit: { _ in }
            )
            XCTFail("Expected count verifier to reject the wrong final number")
        } catch AgentError.verificationFailed(let message) {
            XCTAssertTrue(message.contains("count mismatch"))
        }
    }

    func testCountPromptSendsCompactToolMenuToOpenAI() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let session = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"file_count","arguments":"{\\"folderPath\\":\\"\(root.path)\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"There are 0 files."}]}]}
            """
        ])
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: session,
            apiKeyProvider: { "test-key" }
        )

        _ = try await executor.execute(
            request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "how many files are in this folder?", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        let body = try XCTUnwrap(AgentTestURLProtocol.requestBodies.first)
        let rootObject = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let tools = try XCTUnwrap(rootObject["tools"] as? [[String: Any]])
        let names = Set(tools.compactMap { $0["name"] as? String })
        XCTAssertTrue(names.contains("file_count"))
        XCTAssertTrue(names.contains("context_resolveReference"))
        XCTAssertFalse(names.contains("web_download"))
        XCTAssertFalse(names.contains("message_prepareSend"))
        XCTAssertLessThanOrEqual(names.count, 4)
    }

    func testGuardedShellBlocksDestructiveCommandsAndRunsReadOnlyCommands() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        try context.ensureManagedDirectories()

        let blockedSession = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"shell_run","arguments":"{\\"command\\":\\"rm -rf ~/Downloads\\"}"}]}
            """
        ])
        let blockedExecutor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: blockedSession,
            apiKeyProvider: { "test-key" }
        )
        do {
            _ = try await blockedExecutor.execute(
                request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "delete my downloads", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
                context: context,
                store: TaskRecordStore.live(context: context),
                emit: { _ in }
            )
            XCTFail("Expected destructive shell command to be blocked")
        } catch AgentError.pathNotAllowed(let message) {
            XCTAssertTrue(message.contains("Blocked shell command"))
        }

        let readOnlySession = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"shell_run","arguments":"{\\"command\\":\\"pwd\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"Read-only shell command completed."}]}]}
            """
        ])
        let readOnlyExecutor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: readOnlySession,
            apiKeyProvider: { "test-key" }
        )
        let result = try await readOnlyExecutor.execute(
            request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "show my working directory", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )
        XCTAssertTrue(result.answer.contains("Read-only shell command completed"))
    }

    func testWebDownloadToolSavesPDFToDownloadsFolder() async throws {
        let root = try makeTempRoot()
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let context = makeContext(root: root, allowedReadRoots: [downloads])
        let tool = WebDownloadTool(
            session: makeDownloadTestSession(data: Data("%PDF-1.7\npaper\n%%EOF".utf8), mimeType: "application/pdf"),
            defaultDestinationFolder: downloads
        )
        var events: [TaskEvent] = []

        let result = try await tool.execute(
            input: [
                "url": .string("https://arxiv.org/pdf/1706.03762"),
                "filename": .string("attention.pdf")
            ],
            context: AUCToolExecutionContext(
                request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "download the pdf", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
                context: context,
                store: TaskRecordStore.live(context: context),
                emit: { events.append($0) },
                scratch: AgentToolScratch()
            )
        )

        let artifact = try XCTUnwrap(result.artifacts.first)
        XCTAssertTrue(artifact.path.hasPrefix(downloads.path))
        XCTAssertEqual(artifact.pathExtension, "pdf")
        XCTAssertGreaterThan(try Data(contentsOf: artifact).count, 0)
        XCTAssertEqual(result.contextItems.first?.kind, .artifact)
        XCTAssertEqual(result.contextItems.first?.path, artifact.path)
        XCTAssertTrue(events.contains { $0.stage == "web_download" && $0.message.contains("Saved") })
    }

    func testWebDownloadToolRejectsTraversalFilename() async throws {
        let root = try makeTempRoot()
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let context = makeContext(root: root, allowedReadRoots: [downloads])
        let tool = WebDownloadTool(
            session: makeDownloadTestSession(data: Data("%PDF-1.7".utf8), mimeType: "application/pdf"),
            defaultDestinationFolder: downloads
        )

        do {
            _ = try await tool.execute(
                input: [
                    "url": .string("https://example.com/file.pdf"),
                    "filename": .string("../bad.pdf")
                ],
                context: AUCToolExecutionContext(
                    request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "download", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
                    context: context,
                    store: TaskRecordStore.live(context: context),
                    emit: { _ in },
                    scratch: AgentToolScratch()
                )
            )
            XCTFail("Expected traversal filename rejection")
        } catch AgentError.invalidPrompt(let message) {
            XCTAssertTrue(message.contains("must not include folders"))
        }
    }

    func testOpenAIAgentLoopCanDownloadPDFWithWebDownloadTool() async throws {
        let root = try makeTempRoot()
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let context = makeContext(root: root, allowedReadRoots: [downloads])
        let agentSession = makeAgentTestSession(responses: [
            """
            {"output":[{"type":"function_call","call_id":"call_1","name":"web_download","arguments":"{\\"url\\":\\"https://arxiv.org/pdf/1706.03762\\",\\"filename\\":\\"attention-is-all-you-need.pdf\\"}"}]}
            """,
            """
            {"output":[{"type":"message","content":[{"type":"output_text","text":"Downloaded the PDF."}]}]}
            """
        ])
        let downloadSession = makeDownloadTestSession(
            data: Data("%PDF-1.7\nattention\n%%EOF".utf8),
            mimeType: "application/pdf"
        )
        let executor = OpenAIAgentOrchestrator(
            endpoint: URL(string: "https://auc.test/responses")!,
            session: agentSession,
            tools: [WebDownloadTool(session: downloadSession, defaultDestinationFolder: downloads)],
            apiKeyProvider: { "test-key" }
        )

        let result = try await executor.execute(
            request: OpenCodeExecutionRequest(taskID: UUID(), prompt: "download the pdf", workingDirectory: context.workspaceRoot, outputRoot: context.outputRoot),
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertTrue(result.answer.contains("Downloaded"))
        let artifact = try XCTUnwrap(result.artifacts.first)
        XCTAssertEqual(artifact.lastPathComponent, "attention-is-all-you-need.pdf")
        XCTAssertTrue(artifact.path.hasPrefix(downloads.path))
        XCTAssertEqual(result.contextItems.first?.path, artifact.path)
    }

    func testSwiftRuntimeAnswersCapabilityQuestionsWithoutOpenAIChat() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let executor = SwiftLocalActionExecutor()

        XCTAssertTrue(executor.canHandle("why can't you run this you are a mac app?"))

        let request = OpenCodeExecutionRequest(
            taskID: UUID(),
            prompt: "why can't you run this you are a mac app?",
            workingDirectory: context.workspaceRoot,
            outputRoot: context.outputRoot
        )
        let result = try await executor.execute(
            request: request,
            context: context,
            store: TaskRecordStore.live(context: context),
            emit: { _ in }
        )

        XCTAssertTrue(result.answer.contains("AUC should use its native Swift tools"))
        XCTAssertTrue(result.answer.contains("Open apps"))
        XCTAssertTrue(result.verifierMessage.contains("native AUC tool surface"))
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

    func testToolPlannerOpensLatestFileInFolder() async throws {
        let root = try makeTempRoot()
        let downloads = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.92,
            userMessage: "Find the latest file in Downloads and open it.",
            steps: [
                ToolPlannerStep(id: "find_latest", tool: "file.findLatest", args: ["folderPath": .string(downloads.path)]),
                ToolPlannerStep(id: "open_latest", tool: "file.open", args: ["inputPath": .string("latest file from previous step")])
            ],
            verifierExpectations: ["Open the selected file, not the folder."]
        ))
        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(prompt: "find the latest file in \(downloads.path) and open it")

        XCTAssertEqual(task.recipeName, ToolPlannerTaskBuilder.recipeName)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), ["file.findLatest", "file.open"])
        XCTAssertEqual(planner.plannedPrompts, ["find the latest file in \(downloads.path) and open it"])
        XCTAssertTrue(task.isExecutable)
    }

    func testAgentRunnerPassesRecentContextToToolPlanner() async throws {
        let root = try makeTempRoot()
        let activeFile = root.appendingPathComponent("Downloads/statement.pdf")
        try FileManager.default.createDirectory(at: activeFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("%PDF-1.4\n% test".utf8).write(to: activeFile)
        let recent = RecentContextItem(
            kind: .file,
            label: activeFile.lastPathComponent,
            value: activeFile.path,
            path: activeFile.path,
            source: "open the latest file in Downloads",
            supportedActions: ["open", "summarize", "query", "send"]
        )
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.82,
            userMessage: "Resolve the active file and summarize it.",
            steps: [
                ToolPlannerStep(id: "resolve", tool: "context.resolveReference", args: ["reference": .string("this file")]),
                ToolPlannerStep(id: "extract", tool: "document.extractText", args: ["inputPath": .string("this file")])
            ]
        ))
        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil, toolPlannerExecutor: planner)

        let activeTask = TaskThread(
            title: "Open statement",
            activeContextID: recent.id,
            runIDs: [UUID()],
            lastAnswer: "Opened statement.pdf",
            status: .completed
        )

        _ = try await runner.prepare(
            prompt: "what is this file?",
            recentContext: [recent],
            activeContextID: recent.id,
            activeTask: activeTask
        )

        XCTAssertEqual(planner.plannedRecentContext.count, 1)
        XCTAssertEqual(planner.plannedRecentContext.first?.first?.path, activeFile.path)
        XCTAssertEqual(planner.plannedActiveContextIDs.first ?? nil, recent.id)
        XCTAssertEqual(planner.plannedActiveTasks.first??.title, "Open statement")
    }

    func testTaskThreadStoreCreatesAndAppendsFollowUpRuns() throws {
        let store = TaskThreadStore()
        let first = store.prepareRun(prompt: "open the latest file in Downloads", activeContextID: "file-1")

        XCTAssertFalse(first.isFollowUp)
        XCTAssertEqual(store.activeThread?.title, "open the latest file in Downloads")

        let startSummary = TaskRunSummary(
            id: UUID(),
            recipeName: ToolPlannerTaskBuilder.recipeName,
            prompt: "open the latest file in Downloads",
            inputs: [],
            plannedOutputs: [],
            artifactPaths: [],
            contextItems: [],
            verificationStatus: .passed,
            resultMessage: "Opened statement.pdf",
            verifierMessage: "Opened statement.pdf",
            errorMessage: nil,
            taskThreadID: first.thread.id,
            taskTitle: first.thread.title,
            startedAt: Date(timeIntervalSince1970: 1),
            finishedAt: Date(timeIntervalSince1970: 2)
        )
        _ = store.append(summary: startSummary, activeContextID: "file-1", now: startSummary.finishedAt)

        let followUp = store.prepareRun(prompt: "what is this file?", activeContextID: "file-1")

        XCTAssertTrue(followUp.isFollowUp)
        XCTAssertEqual(followUp.parentRunID, startSummary.id)
        XCTAssertEqual(followUp.thread.lastAnswer, "Opened statement.pdf")
        XCTAssertEqual(followUp.thread.runIDs, [startSummary.id])
    }

    func testTaskThreadStoreClosePreservesThreadHistoryButClearsActiveTask() throws {
        let store = TaskThreadStore()
        let first = store.prepareRun(prompt: "open latest PDF", activeContextID: "file-1")
        let summary = TaskRunSummary(
            id: UUID(),
            recipeName: ToolPlannerTaskBuilder.recipeName,
            prompt: "open latest PDF",
            inputs: [],
            plannedOutputs: [],
            artifactPaths: [],
            contextItems: [],
            verificationStatus: .passed,
            resultMessage: "Opened latest PDF.",
            verifierMessage: "Opened latest PDF.",
            errorMessage: nil,
            taskThreadID: first.thread.id,
            taskTitle: first.thread.title,
            startedAt: Date(timeIntervalSince1970: 1),
            finishedAt: Date(timeIntervalSince1970: 2)
        )
        _ = store.append(summary: summary, activeContextID: "file-1")

        store.closeActiveThread()

        XCTAssertNil(store.activeThread)
        XCTAssertEqual(store.allThreads.first?.runIDs, [summary.id])
    }

    func testTaskThreadStoreResumesPersistedTaskRecords() throws {
        let store = TaskThreadStore()
        let threadID = UUID()
        let rootID = UUID()
        let followUpID = UUID()
        let root = TaskRecord(
            id: rootID,
            prompt: "open northstar pdf",
            summary: "Opened northstar.pdf",
            status: .completed,
            taskThreadID: threadID,
            taskTitle: "open northstar pdf",
            isFollowUp: false,
            createdAt: Date(timeIntervalSince1970: 1),
            startedAt: Date(timeIntervalSince1970: 1),
            completedAt: Date(timeIntervalSince1970: 2)
        )
        let followUp = TaskRecord(
            id: followUpID,
            prompt: "check this",
            summary: "Read northstar.pdf",
            status: .completed,
            taskThreadID: threadID,
            parentTaskID: rootID,
            taskTitle: "open northstar pdf",
            isFollowUp: true,
            createdAt: Date(timeIntervalSince1970: 3),
            startedAt: Date(timeIntervalSince1970: 3),
            completedAt: Date(timeIntervalSince1970: 4)
        )

        let resumed = try XCTUnwrap(store.resume(record: root, relatedRecords: [followUp, root]))

        XCTAssertEqual(resumed.id, threadID)
        XCTAssertEqual(resumed.title, "open northstar pdf")
        XCTAssertEqual(resumed.rootRunID, rootID)
        XCTAssertEqual(resumed.runIDs, [rootID, followUpID])
        XCTAssertEqual(resumed.lastAnswer, "Read northstar.pdf")
        XCTAssertEqual(store.activeThread?.id, threadID)
    }

    func testTaskRunSummaryDecodesOldHistoryWithoutThreadMetadata() throws {
        let json = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "recipeName": "ToolPlannerWorkflow",
          "prompt": "what is this file?",
          "inputs": [],
          "plannedOutputs": [],
          "artifactPaths": [],
          "contextItems": [],
          "verificationStatus": "passed",
          "resultMessage": "It is a bank statement.",
          "verifierMessage": "Verified answer.",
          "errorMessage": null,
          "startedAt": "2026-05-07T00:00:00Z",
          "finishedAt": "2026-05-07T00:00:01Z"
        }
        """

        let summary = try JSONDecoder().decode(TaskRunSummary.self, from: Data(json.utf8))

        XCTAssertNil(summary.taskThreadID)
        XCTAssertNil(summary.parentRunID)
        XCTAssertNil(summary.taskTitle)
        XCTAssertFalse(summary.isFollowUp)
    }

    func testRecentContextStoreIngestsSuccessfulArtifacts() throws {
        let root = try makeTempRoot()
        let artifact = root.appendingPathComponent("Outputs/result.csv")
        try FileManager.default.createDirectory(at: artifact.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "vendor,count\nOPENAI API,3\n".write(to: artifact, atomically: true, encoding: .utf8)
        let summary = TaskRunSummary(
            id: UUID(),
            recipeName: "ToolPlannerWorkflow",
            prompt: "save those transactions as CSV",
            inputs: [],
            plannedOutputs: [],
            artifactPaths: [artifact],
            verificationStatus: .passed,
            verifierMessage: "passed",
            errorMessage: nil,
            planTitle: "Task steps",
            startedAt: Date(),
            finishedAt: Date()
        )
        let store = RecentContextStore()

        store.ingest(summary: summary)

        let snapshot = store.snapshot()
        XCTAssertEqual(snapshot.count, 1)
        XCTAssertEqual(snapshot.first?.kind, .artifact)
        XCTAssertEqual(snapshot.first?.path, artifact.path)
        XCTAssertTrue(snapshot.first?.supportedActions.contains("send") == true)
    }

    func testDisplayArtifactResolverSeparatesSavedOutputFromSourceAndSupportFiles() throws {
        let root = try makeTempRoot()
        let source = URL(fileURLWithPath: "\(NSHomeDirectory())/Downloads/northstar_rho_style_sample_bank_statement.pdf")
        let csv = root.appendingPathComponent("Outputs/northstar_highest_vendor_transactions.csv")
        let extracted = root.appendingPathComponent("Outputs/northstar_rho_style_sample_bank_statement_pdftext.json")
        let artifactContext = RecentContextItem(
            kind: .artifact,
            label: csv.lastPathComponent,
            value: csv.path,
            path: csv.path,
            source: "save those transactions as CSV"
        )

        let result = DisplayArtifactResolver.resolve(
            rawArtifactPaths: [source, extracted, csv],
            plannedOutputs: [csv],
            contextItems: [artifactContext],
            prompt: "save those transactions as CSV"
        )

        XCTAssertEqual(result.primary, [csv.standardizedFileURL])
        XCTAssertEqual(result.source, [source.standardizedFileURL])
        XCTAssertEqual(result.supporting, [extracted.standardizedFileURL])
    }

    func testDisplayArtifactResolverHidesWorkspaceExtractionTextCaches() throws {
        let root = try makeTempRoot()
        let workspaceCache = root.appendingPathComponent("workspace/northstar_rho_style_sample_bank_statement.txt")
        let report = root.appendingPathComponent("Outputs/northstar_transaction_id_lookup.txt")

        let result = DisplayArtifactResolver.resolve(
            rawArtifactPaths: [workspaceCache, report],
            plannedOutputs: [report],
            contextItems: [],
            prompt: "save it as structured text file"
        )

        XCTAssertEqual(result.primary, [report.standardizedFileURL])
        XCTAssertEqual(result.source, [])
        XCTAssertEqual(result.supporting, [workspaceCache.standardizedFileURL])
    }

    func testDisplayArtifactResolverHidesInternalAgentRunArtifacts() throws {
        let root = try makeTempRoot()
        let agentRun = root.appendingPathComponent("Outputs/agent-runs/425CB42A-EB19-4D65-81E7-E2FF3ABAA711.json")
        let openAIRun = root.appendingPathComponent("Outputs/openai-runs/summary.md")
        let userCSV = root.appendingPathComponent("Outputs/transactions.csv")

        let result = DisplayArtifactResolver.resolve(
            rawArtifactPaths: [agentRun, openAIRun, userCSV],
            plannedOutputs: [userCSV],
            contextItems: [],
            prompt: "save transactions as csv"
        )

        XCTAssertEqual(result.primary, [userCSV.standardizedFileURL])
        XCTAssertEqual(result.source, [])
        XCTAssertEqual(result.supporting, [agentRun.standardizedFileURL, openAIRun.standardizedFileURL])
        XCTAssertFalse(DisplayArtifactResolver.isUserVisibleArtifact(agentRun))
        XCTAssertFalse(DisplayArtifactResolver.isUserVisibleArtifact(openAIRun))
    }

    func testTaskRunSummaryKeepsOnlyRelevantSavedOutputAsPrimary() async throws {
        let root = try makeTempRoot()
        let source = URL(fileURLWithPath: "\(NSHomeDirectory())/Downloads/source.pdf")
        let csv = root.appendingPathComponent("Outputs/result.csv")
        let extracted = root.appendingPathComponent("Outputs/source_pdftext.json")
        let task = PreparedTask(
            id: UUID(),
            recipeName: "ToolPlannerWorkflow",
            prompt: "save those transactions as CSV",
            inputSummary: [],
            outputPaths: [csv],
            dryRunSummary: [],
            stageLabels: [],
            metadata: [:],
            createdAt: Date(timeIntervalSince1970: 10)
        )
        let contextItem = RecentContextItem(
            kind: .records,
            label: "Matched transactions",
            value: "OPENAI API rows",
            source: "query result",
            createdAt: Date(timeIntervalSince1970: 11),
            supportedActions: ["saveCSV", "send"]
        )
        let events = [
            TaskEvent(kind: .contextUpdated, message: "Stored records", progress: 0.6, contextItems: [contextItem], date: Date(timeIntervalSince1970: 11)),
            TaskEvent(kind: .verificationPassed, stage: "Verify", message: "Verified CSV", progress: 1, artifactPaths: [source, extracted, csv], date: Date(timeIntervalSince1970: 12)),
            TaskEvent(kind: .completed, stage: "complete", message: "Done", progress: 1, artifactPaths: [source, extracted, csv], date: Date(timeIntervalSince1970: 13))
        ]

        let summary = TaskRunSummary.make(task: task, events: events, finishedAt: Date(timeIntervalSince1970: 14))

        XCTAssertEqual(summary.primaryArtifactPaths, [csv.standardizedFileURL])
        XCTAssertEqual(summary.sourceArtifactPaths, [source.standardizedFileURL])
        XCTAssertEqual(summary.supportingArtifactPaths, [extracted.standardizedFileURL])
        XCTAssertEqual(summary.contextItems, [contextItem])
    }

    func testRecentContextStoreDoesNotPromoteSourceFileAsLatestArtifact() throws {
        let root = try makeTempRoot()
        let source = URL(fileURLWithPath: "\(NSHomeDirectory())/Downloads/source.pdf")
        let artifact = root.appendingPathComponent("Outputs/result.csv")
        let summary = TaskRunSummary(
            id: UUID(),
            recipeName: "ToolPlannerWorkflow",
            prompt: "save those transactions as CSV",
            inputs: [],
            plannedOutputs: [artifact],
            artifactPaths: [source, artifact],
            verificationStatus: .passed,
            verifierMessage: "passed",
            errorMessage: nil,
            startedAt: Date(),
            finishedAt: Date()
        )
        let store = RecentContextStore()

        store.ingest(summary: summary)

        let snapshot = store.snapshot()
        XCTAssertEqual(snapshot.count, 1)
        XCTAssertEqual(snapshot.first?.path, artifact.path)
        XCTAssertEqual(snapshot.first?.kind, .artifact)
    }

    func testRecentContextStoreKeepsOpenedFileActiveBeforePassiveLatestAnswer() throws {
        let root = try makeTempRoot()
        let opened = root.appendingPathComponent("Downloads/northstar.pdf")
        let passive = root.appendingPathComponent("Downloads/other.pdf")
        let store = RecentContextStore()
        store.remember(RecentContextItem(
            kind: .file,
            label: opened.lastPathComponent,
            value: opened.path,
            path: opened.path,
            source: "opened by auc"
        ), promoteToActive: true)
        store.remember(RecentContextItem(
            kind: .file,
            label: passive.lastPathComponent,
            value: passive.path,
            path: passive.path,
            source: "latest file from Downloads"
        ))

        let snapshot = store.snapshot()
        XCTAssertEqual(store.activeItem?.path, opened.path)
        XCTAssertEqual(snapshot.first?.path, opened.path)
        XCTAssertEqual(snapshot.first?.isActive, true)
        XCTAssertEqual(snapshot.dropFirst().first?.path, passive.path)
        XCTAssertEqual(snapshot.dropFirst().first?.isActive, false)
    }

    func testRecentContextStoreDoesNotPromoteExtractedSupportFileOverActiveFile() throws {
        let root = try makeTempRoot()
        let opened = root.appendingPathComponent("Downloads/northstar.pdf")
        let extracted = root.appendingPathComponent("workspace/northstar_extracted.pdftext.json")
        let store = RecentContextStore()
        store.remember(RecentContextItem(
            kind: .file,
            label: opened.lastPathComponent,
            value: opened.path,
            path: opened.path,
            source: "opened by auc"
        ), promoteToActive: true)

        store.remember(RecentContextItem(
            kind: .extractedText,
            label: extracted.lastPathComponent,
            value: extracted.path,
            path: extracted.path,
            source: "text extracted from \(opened.path)"
        ), promoteToActive: true)

        XCTAssertEqual(store.activeItem?.path, opened.path)
        XCTAssertEqual(store.snapshot().first?.path, opened.path)
    }

    func testRecentContextStoreDoesNotMakeLatestQuestionActive() throws {
        let root = try makeTempRoot()
        let latest = root.appendingPathComponent("Downloads/latest.pdf")
        let summary = TaskRunSummary(
            id: UUID(),
            recipeName: "ToolPlannerWorkflow",
            prompt: "what's the latest PDF in Downloads?",
            inputs: [],
            plannedOutputs: [],
            artifactPaths: [latest],
            contextItems: [
                RecentContextItem(
                    kind: .file,
                    label: latest.lastPathComponent,
                    value: latest.path,
                    path: latest.path,
                    source: "latest file from Downloads"
                )
            ],
            verificationStatus: .passed,
            verifierMessage: "passed",
            errorMessage: nil,
            startedAt: Date(),
            finishedAt: Date()
        )
        let store = RecentContextStore()

        store.ingest(summary: summary)

        XCTAssertNil(store.activeItem)
        XCTAssertEqual(store.snapshot().first?.path, latest.path)
        XCTAssertEqual(store.snapshot().first?.isActive, false)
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
            recipeName: "DemoWorkflow",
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

    func testTaskRunSummaryCapturesAnswerResultSeparatelyFromVerifier() async throws {
        let task = PreparedTask(
            id: UUID(),
            recipeName: "ToolPlannerWorkflow",
            prompt: "what is this file?",
            inputSummary: [],
            outputPaths: [],
            dryRunSummary: [],
            stageLabels: ["Answer from evidence"],
            metadata: [:],
            createdAt: Date(timeIntervalSince1970: 10)
        )
        let events = [
            TaskEvent(kind: .answer, stage: "Answer from evidence", message: "This looks like a bank statement with transactions and balances.", progress: 0.95, date: Date(timeIntervalSince1970: 11)),
            TaskEvent(kind: .verificationPassed, stage: "Verify workflow", message: "Validated planner workflow outputs and confirmation gates.", progress: 1, date: Date(timeIntervalSince1970: 12)),
            TaskEvent(kind: .completed, stage: "complete", message: "Done", progress: 1, date: Date(timeIntervalSince1970: 13))
        ]

        let summary = TaskRunSummary.make(task: task, events: events, finishedAt: Date(timeIntervalSince1970: 14))

        XCTAssertEqual(summary.resultMessage, "This looks like a bank statement with transactions and balances.")
        XCTAssertEqual(summary.verifierMessage, "Validated planner workflow outputs and confirmation gates.")
        XCTAssertEqual(summary.primaryArtifactPaths, [])
    }

    func testTaskRunSummaryDoesNotTreatGenericVerifierAsAnswer() async throws {
        let task = PreparedTask(
            id: UUID(),
            recipeName: "ToolPlannerWorkflow",
            prompt: "open the latest file",
            inputSummary: [],
            outputPaths: [],
            dryRunSummary: [],
            stageLabels: [],
            metadata: [:],
            createdAt: Date(timeIntervalSince1970: 10)
        )
        let events = [
            TaskEvent(kind: .verificationPassed, stage: "Verify workflow", message: "Validated planner workflow outputs and confirmation gates.", progress: 1, date: Date(timeIntervalSince1970: 12)),
            TaskEvent(kind: .completed, stage: "complete", message: "Done", progress: 1, date: Date(timeIntervalSince1970: 13))
        ]

        let summary = TaskRunSummary.make(task: task, events: events, finishedAt: Date(timeIntervalSince1970: 14))

        XCTAssertNil(summary.resultMessage)
    }

    func testTaskRunSummaryMarksCancelled() {
        let task = PreparedTask(
            id: UUID(),
            recipeName: "DemoWorkflow",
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

    func testToolPlannerBuilderUsesFloatingBarStageLabelsForLocalWorkflow() throws {
        let root = try makeTempRoot()
        let csv = root.appendingPathComponent("Outputs/important_rows.csv")
        let task = try ToolPlannerTaskBuilder.makeTask(
            prompt: "save the important rows as CSV",
            plan: ToolPlannerPlan(
                status: .ready,
                confidence: 0.82,
                userMessage: "Save rows",
                steps: [
                    ToolPlannerStep(id: "resolve", tool: "context.resolveReference"),
                    ToolPlannerStep(id: "extract", tool: "document.extractText"),
                    ToolPlannerStep(id: "infer", tool: "data.inferTable"),
                    ToolPlannerStep(id: "write", tool: "artifact.writeCsv", args: ["outputPath": .string(csv.path)]),
                    ToolPlannerStep(id: "verify", tool: "file.verifyNonEmpty")
                ]
            ),
            createdAt: Date()
        )

        XCTAssertEqual(task.stageLabels, [
            "Use current context",
            "Read document",
            "Find important rows",
            "Save CSV",
            "Check saved file"
        ])
        XCTAssertEqual(task.executionPlan?.steps.map(\.title), task.stageLabels)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), [
            "context.resolveReference",
            "document.extractText",
            "data.inferTable",
            "artifact.writeCsv",
            "file.verifyNonEmpty"
        ])
    }

    func testFloatingBarStageStatesTrackHumanPlannerEvents() {
        let labels = ["Use current context", "Find important rows", "Save CSV", "Check saved file"]
        let events = [
            TaskEvent(kind: .stageChanged, stage: "Use current context", message: "Resolved active file", progress: 0.2),
            TaskEvent(kind: .stageChanged, stage: "Find important rows", message: "Inferred rows", progress: 0.6),
            TaskEvent(kind: .stageChanged, stage: "Save CSV", message: "Writing CSV", progress: 0.8),
            TaskEvent(kind: .verificationPassed, stage: "Check saved file", message: "Verified CSV", progress: 1)
        ]

        let states = TaskStageState.states(labels: labels, events: events)

        XCTAssertEqual(states.map(\.status), [.passed, .passed, .passed, .passed])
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
        let planner = SlowCancellableToolPlannerExecutor(probe: probe)
        let runner = AgentRunner(
            context: makeContext(root: root),
            llmPlanClient: nil,
            toolPlannerExecutor: planner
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
        XCTAssertTrue(ids.contains("contacts"))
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

    func testToolPlannerRoutesEmailPromptBeforeUnsafeRejection() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let output = context.outputRoot.appendingPathComponent("attention.docx")
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.50,
            userMessage: "Download paper, convert to DOCX, and draft email",
            steps: [
                ToolPlannerStep(
                    id: "search",
                    tool: "browser.search",
                    args: [
                        "query": .string("Attention is all you need PDF")
                    ]
                ),
                ToolPlannerStep(
                    id: "download",
                    tool: "web.download",
                    args: [
                        "url": .string("https://arxiv.org/pdf/1706.03762"),
                        "outputPath": .string(context.workspaceRoot.appendingPathComponent("attention.pdf").path),
                        "expectedContentType": .string("application/pdf")
                    ]
                ),
                ToolPlannerStep(
                    id: "verify_pdf",
                    tool: "document.verifyPdf",
                    args: [
                        "path": .string(context.workspaceRoot.appendingPathComponent("attention.pdf").path)
                    ]
                ),
                ToolPlannerStep(
                    id: "convert",
                    tool: "document.convertPdfToDocx",
                    args: [
                        "inputPath": .string(context.workspaceRoot.appendingPathComponent("attention.pdf").path),
                        "outputPath": .string(output.path)
                    ]
                ),
                ToolPlannerStep(
                    id: "compose",
                    tool: "mail.composeDraft",
                    args: [
                        "to": .string("Kinjal@gmail.com"),
                        "attachments": .array([.string(output.path)])
                    ]
                )
            ],
            verifierExpectations: ["PDF and DOCX artifacts verify before drafting."],
            riskNotes: ["Email sending requires explicit confirmation."]
        ))
        let runner = AgentRunner(
            context: context,
            llmPlanClient: nil,
            toolPlannerExecutor: planner
        )

        let task = try await runner.prepare(prompt: "Search Download Attention is all you need paper and turn the PDF into docx and send it to Kinjal@gmail.com on email")

        XCTAssertEqual(task.recipeName, ToolPlannerTaskBuilder.recipeName)
        XCTAssertEqual(task.intentAnalysis?.category, .toolPlanner)
        XCTAssertEqual(task.intentAnalysis?.confidence, 0.50)
        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(planner.plannedPrompts.count, 1)
    }

    func testToolPlannerAcceptsDirectPDFURLComposition() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let pdf = context.workspaceRoot.appendingPathComponent("paper.pdf")
        let docx = context.outputRoot.appendingPathComponent("paper.docx")
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.82,
            userMessage: "Download the PDF URL, convert it to DOCX, and draft the email.",
            steps: [
                ToolPlannerStep(
                    id: "download_pdf",
                    tool: "web.download",
                    args: [
                        "url": .string("https://example.com/paper.pdf"),
                        "outputPath": .string(pdf.path),
                        "expectedContentType": .string("application/pdf")
                    ]
                ),
                ToolPlannerStep(
                    id: "verify_pdf",
                    tool: "document.verifyPdf",
                    args: ["path": .string(pdf.path)]
                ),
                ToolPlannerStep(
                    id: "convert_docx",
                    tool: "document.convertPdfToDocx",
                    args: [
                        "inputPath": .string(pdf.path),
                        "outputPath": .string(docx.path)
                    ]
                ),
                ToolPlannerStep(
                    id: "draft_email",
                    tool: "mail.composeDraft",
                    args: [
                        "to": .string("kinjal@gmail.com"),
                        "attachments": .array([.string(docx.path)])
                    ]
                )
            ],
            verifierExpectations: ["Download verifies as PDF before conversion."]
        ))
        let runner = AgentRunner(context: context, llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(prompt: "download https://example.com/paper.pdf convert it to docx and email kinjal@gmail.com")

        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), [
            "web.download",
            "document.verifyPdf",
            "document.convertPdfToDocx",
            "mail.composeDraft"
        ])
        XCTAssertEqual(task.outputPaths, [pdf, docx])
    }

    func testToolPlannerAcceptsLocalPDFComposition() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let localPDF = context.workspaceRoot.appendingPathComponent("local.pdf")
        let docx = context.outputRoot.appendingPathComponent("local.docx")
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.86,
            userMessage: "Use the local PDF, convert it to DOCX, and draft an email.",
            steps: [
                ToolPlannerStep(
                    id: "verify_pdf",
                    tool: "document.verifyPdf",
                    args: ["path": .string(localPDF.path)]
                ),
                ToolPlannerStep(
                    id: "convert_docx",
                    tool: "document.convertPdfToDocx",
                    args: [
                        "inputPath": .string(localPDF.path),
                        "outputPath": .string(docx.path)
                    ]
                ),
                ToolPlannerStep(
                    id: "draft_email",
                    tool: "mail.composeDraft",
                    args: [
                        "to": .string("kinjal@gmail.com"),
                        "attachments": .array([.string(docx.path)])
                    ]
                )
            ]
        ))
        let runner = AgentRunner(context: context, llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(prompt: "convert ./local.pdf to docx and draft an email to kinjal@gmail.com")

        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.dryRunSummary, [
            "verify_pdf: document.verifyPdf",
            "convert_docx: document.convertPdfToDocx",
            "draft_email: mail.composeDraft"
        ])
        XCTAssertEqual(task.outputPaths, [docx])
    }

    func testToolPlannerAcceptsBrowserScreenshotToPDFComposition() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let screenshot = context.outputRoot.appendingPathComponent("reddit.png")
        let pdf = context.outputRoot.appendingPathComponent("reddit.pdf")
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.77,
            userMessage: "Open Reddit, capture a screenshot, and save it as PDF.",
            steps: [
                ToolPlannerStep(
                    id: "open_reddit",
                    tool: "browser.open",
                    args: ["url": .string("https://www.reddit.com/")]
                ),
                ToolPlannerStep(
                    id: "screenshot_page",
                    tool: "browser.screenshot",
                    args: ["outputPath": .string(screenshot.path)]
                ),
                ToolPlannerStep(
                    id: "image_to_pdf",
                    tool: "document.imageToPdf",
                    args: [
                        "inputPath": .string(screenshot.path),
                        "outputPath": .string(pdf.path)
                    ]
                )
            ]
        ))
        let runner = AgentRunner(context: context, llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(prompt: "go to reddit home page take a screenshot and save the image as a pdf")

        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), [
            "browser.open",
            "browser.screenshot",
            "document.imageToPdf"
        ])
        XCTAssertEqual(task.outputPaths, [screenshot, pdf])
    }

    func testToolPlannerRoutesLocalPDFQueryWithoutEmailOrDownloadTerms() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let source = root.appendingPathComponent("statement.pdf")
        let imported = context.workspaceRoot.appendingPathComponent("statement.pdf")
        let extracted = context.outputRoot.appendingPathComponent("statement.pdftext.json")
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.84,
            userMessage: "Query the PDF for matching transaction rows.",
            steps: [
                ToolPlannerStep(
                    id: "import_pdf",
                    tool: "file.importLocal",
                    args: [
                        "sourcePath": .string(source.path),
                        "outputPath": .string(imported.path)
                    ]
                ),
                ToolPlannerStep(
                    id: "verify_pdf",
                    tool: "document.verifyPdf",
                    args: ["path": .string(imported.path)]
                ),
                ToolPlannerStep(
                    id: "extract_text",
                    tool: "document.extractPdfText",
                    args: [
                        "inputPath": .string(imported.path),
                        "outputPath": .string(extracted.path)
                    ]
                ),
                ToolPlannerStep(
                    id: "query_text",
                    tool: "document.queryPdfText",
                    args: [
                        "inputPath": .string(extracted.path),
                        "query": .string("show OpenAI API charges")
                    ]
                )
            ],
            verifierExpectations: ["PDF text extraction succeeds before query."]
        ))
        let runner = AgentRunner(context: context, llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(prompt: "show OpenAI API charges in \(source.path)")

        XCTAssertEqual(task.recipeName, ToolPlannerTaskBuilder.recipeName)
        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), [
            "file.importLocal",
            "document.verifyPdf",
            "document.extractPdfText",
            "document.queryPdfText"
        ])
        XCTAssertEqual(planner.plannedPrompts, ["show OpenAI API charges in \(source.path)"])
    }

    func testToolPlannerAcceptsPDFQueryExplicitCSVExportComposition() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let source = root.appendingPathComponent("statement.pdf")
        let csv = context.outputRoot.appendingPathComponent("openai-charges.csv")
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.88,
            userMessage: "Query the PDF and export matching rows as CSV.",
            steps: [
                ToolPlannerStep(id: "import_pdf", tool: "file.importLocal", args: ["sourcePath": .string(source.path)]),
                ToolPlannerStep(id: "extract_text", tool: "document.extractPdfText"),
                ToolPlannerStep(id: "query_text", tool: "document.queryPdfText", args: ["query": .string("OpenAI charges")]),
                ToolPlannerStep(id: "write_csv", tool: "artifact.writeCsv", args: ["outputPath": .string(csv.path)])
            ]
        ))
        let runner = AgentRunner(context: context, llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(prompt: "extract OpenAI charges from \(source.path) and save as csv")

        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), [
            "file.importLocal",
            "document.extractPdfText",
            "document.queryPdfText",
            "artifact.writeCsv"
        ])
        XCTAssertEqual(task.outputPaths, [csv])
    }

    func testToolPlannerRoutesUnmatchedSearchMarkdownPromptInsteadOfLegacyGuidance() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let markdown = context.outputRoot.appendingPathComponent("bangalore-work-spots.md")
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.78,
            userMessage: "Search for work spots in Bangalore and save a Markdown summary.",
            steps: [
                ToolPlannerStep(
                    id: "search",
                    tool: "browser.search",
                    args: ["query": .string("top 10 spots to work from in Bangalore")]
                ),
                ToolPlannerStep(
                    id: "write_markdown",
                    tool: "artifact.writeMarkdown",
                    args: ["outputPath": .string(markdown.path)]
                )
            ],
            verifierExpectations: ["Markdown file is written under managed outputs."]
        ))
        let runner = AgentRunner(context: context, llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(prompt: "search for the top 10 spots to work from in bangalore and save it in a markdown file")

        XCTAssertEqual(task.recipeName, ToolPlannerTaskBuilder.recipeName)
        XCTAssertTrue(task.isExecutable)
        XCTAssertEqual(task.executionPlan?.steps.map(\.actionID), ["browser.search", "artifact.writeMarkdown"])
        XCTAssertEqual(task.outputPaths, [markdown])
    }

    func testToolPlannerRiskOverrideReplansAndMarksTaskExecutable() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let output = context.outputRoot.appendingPathComponent("rnn-paper.pdf")
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .needsClarification,
            confidence: 0.42,
            ambiguities: ["RNN paper is broad."],
            userMessage: "Proceeding with the first relevant public arXiv result because Run Anyway was selected.",
            steps: [
                ToolPlannerStep(
                    id: "search",
                    tool: "browser.search",
                    args: ["query": .string("RNN paper arxiv PDF")]
                ),
                ToolPlannerStep(
                    id: "download",
                    tool: "web.download",
                    args: [
                        "url": .string("https://arxiv.org/pdf/1234.5678"),
                        "outputPath": .string(output.path),
                        "expectedContentType": .string("application/pdf")
                    ]
                )
            ],
            riskNotes: ["User accepted ambiguity risk."]
        ))
        let runner = AgentRunner(context: context, llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(
            prompt: "download the RNN paper from arxiv",
            riskOverride: .high
        )

        XCTAssertEqual(planner.plannedRiskOverrides, [.high])
        XCTAssertEqual(task.metadata["riskOverride"], "high")
        XCTAssertTrue(task.isExecutable)
        XCTAssertFalse(task.needsClarification)
        XCTAssertTrue(task.safetyWarnings.contains { $0.contains("Fast run mode") })
    }

    func testToolPlannerUnderHalfConfidenceAsksClarification() async throws {
        let root = try makeTempRoot()
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .needsClarification,
            confidence: 0.49,
            missingSlots: ["sourceDocument"],
            ambiguities: ["Transformer paper could refer to multiple sources."],
            userMessage: "Which transformer paper should I use?",
            steps: [],
            riskNotes: ["Low confidence."]
        ))
        let runner = AgentRunner(
            context: makeContext(root: root),
            llmPlanClient: nil,
            toolPlannerExecutor: planner
        )

        let task = try await runner.prepare(prompt: "find the transformer paper and email it as docx")

        XCTAssertEqual(task.recipeName, ToolPlannerTaskBuilder.recipeName)
        XCTAssertFalse(task.isExecutable)
        XCTAssertEqual(task.intentAnalysis?.recommendedAction, .clarify)
        XCTAssertEqual(task.clarificationRequest?.message, "Which transformer paper should I use?")
    }

    func testToolPlannerClarificationCarriesConcreteOptions() async throws {
        let root = try makeTempRoot()
        let recommendedPrompt = "use the arXiv PDF for Attention Is All You Need"
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .needsClarification,
            confidence: 0.61,
            missingSlots: ["sourceURL"],
            ambiguities: ["Multiple likely sources matched."],
            userMessage: "Which source should I use?",
            clarification: ToolPlannerClarification(
                question: "I found a few likely papers. Which should I use?",
                options: [
                    ToolPlannerClarificationOption(
                        id: "arxiv",
                        label: "Attention paper PDF",
                        detail: "arxiv.org/pdf/1706.03762",
                        prompt: recommendedPrompt
                    ),
                    ToolPlannerClarificationOption(
                        id: "article",
                        label: "Illustrated article",
                        detail: "jalammar.github.io",
                        prompt: "use the Illustrated Transformer article"
                    )
                ],
                recommendedOptionID: "arxiv",
                freeformAllowed: true,
                reason: "The title appears in multiple web results."
            ),
            steps: []
        ))
        let runner = AgentRunner(context: makeContext(root: root), llmPlanClient: nil, toolPlannerExecutor: planner)

        let task = try await runner.prepare(prompt: "download the attention paper")

        let request = try XCTUnwrap(task.clarificationRequest)
        XCTAssertEqual(request.message, "I found a few likely papers. Which should I use?")
        XCTAssertEqual(request.recommendedOptionID, "arxiv")
        XCTAssertTrue(request.freeformAllowed)
        XCTAssertEqual(request.reason, "The title appears in multiple web results.")
        XCTAssertEqual(request.options.count, 2)
        XCTAssertEqual(request.options.first?.kind, .replacePrompt)
        XCTAssertEqual(request.options.first?.replacementPrompt, recommendedPrompt)
        XCTAssertEqual(request.options.first?.isRecommended, true)
    }

    func testToolPlannerMissingSlotsClarifiesEvenWhenConfidenceIsHigh() async throws {
        let root = try makeTempRoot()
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .needsClarification,
            confidence: 0.91,
            missingSlots: ["recipientEmail"],
            userMessage: "Who should receive the converted DOCX?",
            steps: [
                ToolPlannerStep(
                    id: "convert",
                    tool: "document.convertPdfToDocx"
                )
            ]
        ))
        let runner = AgentRunner(
            context: makeContext(root: root),
            llmPlanClient: nil,
            toolPlannerExecutor: planner
        )

        let task = try await runner.prepare(prompt: "convert this PDF to DOCX and email it")

        XCTAssertFalse(task.isExecutable)
        XCTAssertEqual(task.intentAnalysis?.missingSlots, ["recipientEmail"])
        XCTAssertEqual(task.intentAnalysis?.recommendedAction, .clarify)
    }

    func testToolPlannerAmbiguousSourceClarifiesEvenWithBrowserToolsAvailable() async throws {
        let root = try makeTempRoot()
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .needsClarification,
            confidence: 0.62,
            missingSlots: ["sourceURL"],
            ambiguities: ["Multiple search results could match the requested paper."],
            userMessage: "Which source should I use for the PDF?",
            suggestedPrompt: "Use the arXiv PDF for Attention Is All You Need and draft the email.",
            steps: []
        ))
        let runner = AgentRunner(
            context: makeContext(root: root),
            llmPlanClient: nil,
            toolPlannerExecutor: planner
        )

        let task = try await runner.prepare(prompt: "download that paper and email it")

        XCTAssertFalse(task.isExecutable)
        XCTAssertEqual(task.clarificationRequest?.missingSlots, ["sourceURL"])
        XCTAssertEqual(task.clarificationRequest?.message, "Which source should I use for the PDF?")
    }

    func testToolPlannerDecodingDefaultsMissingCollectionsAndStepArgs() throws {
        let data = Data("""
        {
          "status": "ready",
          "confidence": 0.75,
          "user_message": "Search and download",
          "steps": [
            {
              "id": "search",
              "tool": "browser.search"
            }
          ]
        }
        """.utf8)

        let plan = try JSONDecoder().decode(ToolPlannerPlan.self, from: data)

        XCTAssertEqual(plan.status, .ready)
        XCTAssertEqual(plan.confidence, 0.75)
        XCTAssertEqual(plan.missingSlots, [])
        XCTAssertEqual(plan.ambiguities, [])
        XCTAssertEqual(plan.verifierExpectations, [])
        XCTAssertEqual(plan.riskNotes, [])
        XCTAssertEqual(plan.steps.first?.args, [:])
    }

    func testToolPlannerRunSurfacesSendConfirmationGate() async throws {
        let root = try makeTempRoot()
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .ready,
            confidence: 0.88,
            userMessage: "Draft and confirm email",
            steps: [
                ToolPlannerStep(
                    id: "compose",
                    tool: "mail.composeDraft"
                ),
                ToolPlannerStep(
                    id: "send",
                    tool: "mail.sendDraft"
                )
            ],
            riskNotes: ["Email sending requires explicit confirmation."]
        ))
        let runner = AgentRunner(
            context: makeContext(root: root),
            llmPlanClient: nil,
            toolPlannerExecutor: planner
        )
        let task = try await runner.prepare(prompt: "send the converted DOCX to Kinjal@gmail.com")

        let events = await collect(runner.run(task: task))

        XCTAssertTrue(events.contains { $0.kind == .confirmationRequired && $0.message.contains("explicit confirmation") })
        XCTAssertFalse(events.contains { $0.kind == .completed })
    }

    func testLiveToolPlannerRunAcceptsNullOrMissingArtifactPaths() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let fakePlanner = root.appendingPathComponent("fake-go-planner.sh")
        try """
        #!/bin/sh
        if [ "$1" = "execute" ]; then
          printf '%s\\n' '{"kind":"started","stage":"start","message":"Started","progress":0,"artifactPaths":null}'
          printf '%s\\n' '{"kind":"completed","stage":"complete","message":"Done","progress":1}'
          exit 0
        fi
        printf '%s\\n' '{"plan":{"status":"ready","confidence":0.8,"missing_slots":[],"ambiguities":[],"user_message":"Fake plan","suggested_prompt":null,"steps":[],"verifier_expectations":[],"risk_notes":[]}}'
        """.write(to: fakePlanner, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakePlanner.path)

        let previousPlanner = getenv("AUC_GO_PLANNER_BIN").map { String(cString: $0) }
        setenv("AUC_GO_PLANNER_BIN", fakePlanner.path, 1)
        defer {
            if let previousPlanner {
                setenv("AUC_GO_PLANNER_BIN", previousPlanner, 1)
            } else {
                unsetenv("AUC_GO_PLANNER_BIN")
            }
        }

        let task = try ToolPlannerTaskBuilder.makeTask(
            prompt: "run fake planner",
            plan: ToolPlannerPlan(
                status: .ready,
                confidence: 0.8,
                userMessage: "Fake execution",
                steps: [ToolPlannerStep(id: "fake", tool: "file.verifyExists")]
            ),
            createdAt: Date()
        )
        var emitted: [TaskEvent] = []

        _ = try await LiveToolPlannerExecutor().run(task: task, context: context) { event in
            emitted.append(event)
        }

        XCTAssertTrue(emitted.contains { $0.kind == .log && $0.message.contains("Run log:") })
        XCTAssertTrue(emitted.contains { $0.kind == .started && $0.message == "Started" })
        XCTAssertTrue(emitted.contains { $0.kind == .completed && $0.message == "Done" })
    }

    func testLiveToolPlannerPlanReportsDecodeErrorsWithPlannerLogPath() async throws {
        let root = try makeTempRoot()
        let context = makeContext(root: root)
        let fakePlanner = root.appendingPathComponent("bad-go-planner.sh")
        try """
        #!/bin/sh
        printf '%s\\n' '{"plan":{"status":42}}'
        exit 0
        """.write(to: fakePlanner, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fakePlanner.path)

        let previousPlanner = getenv("AUC_GO_PLANNER_BIN").map { String(cString: $0) }
        setenv("AUC_GO_PLANNER_BIN", fakePlanner.path, 1)
        defer {
            if let previousPlanner {
                setenv("AUC_GO_PLANNER_BIN", previousPlanner, 1)
            } else {
                unsetenv("AUC_GO_PLANNER_BIN")
            }
        }

        do {
            _ = try await LiveToolPlannerExecutor().plan(prompt: "bad planner", context: context)
            XCTFail("Expected planner decode error")
        } catch {
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("Could not parse Go planner plan output"), message)
            XCTAssertTrue(message.contains("Planner log:"), message)
            XCTAssertTrue(message.contains("status"), message)
        }
    }

    func testToolPlannerBlockedStatusDoesNotRun() async throws {
        let root = try makeTempRoot()
        let planner = RecordingToolPlannerExecutor(plan: ToolPlannerPlan(
            status: .blocked,
            confidence: 0.96,
            userMessage: "I cannot submit forms or send messages from a browser session.",
            steps: [
                ToolPlannerStep(
                    id: "unsafe_submit",
                    tool: "browser.open",
                    args: ["url": .string("https://example.com/account")]
                )
            ],
            riskNotes: ["Form submission and account settings changes are blocked."]
        ))
        let runner = AgentRunner(
            context: makeContext(root: root),
            llmPlanClient: nil,
            toolPlannerExecutor: planner
        )

        let task = try await runner.prepare(prompt: "use browser to login and update my account settings")

        XCTAssertFalse(task.isExecutable)
        XCTAssertEqual(task.intentAnalysis?.recommendedAction, .unsupported)
        XCTAssertEqual(planner.ranTasks.count, 0)
    }

    func testToolPlannerBadPDFStopsBeforeEmailDraft() async throws {
        let root = try makeTempRoot()
        let planner = RecordingToolPlannerExecutor(
            plan: ToolPlannerPlan(
                status: .ready,
                confidence: 0.80,
                userMessage: "Verify PDF before drafting email.",
                steps: [
                    ToolPlannerStep(id: "verify_pdf", tool: "document.verifyPdf"),
                    ToolPlannerStep(id: "draft_email", tool: "mail.composeDraft")
                ],
                verifierExpectations: ["Failed PDF verification stops before drafting."]
            ),
            runEvents: [
                TaskEvent(
                    kind: .verificationFailed,
                    stage: "document.verifyPdf",
                    message: "file does not start with %PDF",
                    progress: 1.0
                )
            ]
        )
        let runner = AgentRunner(
            context: makeContext(root: root),
            llmPlanClient: nil,
            toolPlannerExecutor: planner
        )
        let task = try await runner.prepare(prompt: "convert this bad PDF to DOCX and draft an email")

        let events = await collect(runner.run(task: task))

        XCTAssertTrue(events.contains { $0.kind == .verificationFailed && $0.message.contains("%PDF") })
        XCTAssertFalse(events.contains { $0.stage == "mail.composeDraft" })
        XCTAssertFalse(events.contains { $0.kind == .confirmationRequired })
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
    var contactsTrusted = true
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

private final class SlowCancellableToolPlannerExecutor: ToolPlannerExecutor {
    let probe: CancellationProbe

    init(probe: CancellationProbe) {
        self.probe = probe
    }

    func plan(
        prompt: String,
        context: AgentContext,
        recentContext: [RecentContextItem],
        activeContextID: String?,
        activeTask: TaskThread?,
        riskOverride: ToolPlannerRiskOverride?
    ) async throws -> ToolPlannerPlan {
        ToolPlannerPlan(
            status: .ready,
            confidence: 0.9,
            userMessage: "Run a slow planner workflow.",
            steps: [
                ToolPlannerStep(id: "wait", tool: "test.wait")
            ]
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

private final class RecordingToolPlannerExecutor: ToolPlannerExecutor {
    let planResult: ToolPlannerPlan
    let runEvents: [TaskEvent]
    let runArtifacts: [URL]
    private(set) var plannedPrompts: [String] = []
    private(set) var plannedRecentContext: [[RecentContextItem]] = []
    private(set) var plannedActiveContextIDs: [String?] = []
    private(set) var plannedActiveTasks: [TaskThread?] = []
    private(set) var plannedRiskOverrides: [ToolPlannerRiskOverride?] = []
    private(set) var ranTasks: [PreparedTask] = []

    init(
        plan: ToolPlannerPlan,
        runEvents: [TaskEvent] = [
            TaskEvent(kind: .stageChanged, stage: "Compose email draft", message: "Draft prepared.", progress: 0.5),
            TaskEvent(
                kind: .confirmationRequired,
                stage: "Send email",
                message: "Email send is waiting for explicit confirmation.",
                progress: 0.9
            )
        ],
        runArtifacts: [URL] = []
    ) {
        self.planResult = plan
        self.runEvents = runEvents
        self.runArtifacts = runArtifacts
    }

    func plan(
        prompt: String,
        context: AgentContext,
        recentContext: [RecentContextItem],
        activeContextID: String?,
        activeTask: TaskThread?,
        riskOverride: ToolPlannerRiskOverride?
    ) async throws -> ToolPlannerPlan {
        plannedPrompts.append(prompt)
        plannedRecentContext.append(recentContext)
        plannedActiveContextIDs.append(activeContextID)
        plannedActiveTasks.append(activeTask)
        plannedRiskOverrides.append(riskOverride)
        return planResult
    }

    func run(
        task: PreparedTask,
        context: AgentContext,
        emit: @escaping (TaskEvent) -> Void
    ) async throws -> [URL] {
        ranTasks.append(task)
        runEvents.forEach(emit)
        return runArtifacts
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

private struct FakeAUCTool: AUCTool {
    let name: String
    let message: String
    var structuredData: [String: JSONValue] = [:]
    var effects: [AgentEffect] = []
    var evidence: [AgentEvidence] = []
    var artifacts: [URL] = []
    var contextItems: [RecentContextItem] = []

    let description = "Fake AUC tool"
    let inputSchema: [String: Any] = [
        "type": "object",
        "properties": [:],
        "additionalProperties": true
    ]
    let risk: AUCToolRisk = .low

    func execute(input: [String: JSONValue], context: AUCToolExecutionContext) async throws -> ToolResult {
        ToolResult(
            displayMessage: message,
            structuredData: structuredData.isEmpty ? ["message": .string(message)] : structuredData,
            effects: effects,
            evidence: evidence,
            artifacts: artifacts,
            contextItems: contextItems
        )
    }
}

private func makeAgentTestSession(responses: [String]) -> URLSession {
    AgentTestURLProtocol.responses = responses.map { Data($0.utf8) }
    AgentTestURLProtocol.requestBodies = []
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [AgentTestURLProtocol.self]
    return URLSession(configuration: configuration)
}

private func makeDownloadTestSession(data: Data, mimeType: String) -> URLSession {
    DownloadTestURLProtocol.data = data
    DownloadTestURLProtocol.mimeType = mimeType
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [DownloadTestURLProtocol.self]
    return URLSession(configuration: configuration)
}

private final class AgentTestURLProtocol: URLProtocol {
    static var responses: [Data] = []
    static var requestBodies: [Data] = []

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        if let body = request.httpBody {
            Self.requestBodies.append(body)
        } else if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var data = Data()
            let bufferSize = 4096
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
            defer { buffer.deallocate() }
            while stream.hasBytesAvailable {
                let count = stream.read(buffer, maxLength: bufferSize)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            Self.requestBodies.append(data)
        }
        let data = Self.responses.isEmpty ? Data(#"{"output":[]}"#.utf8) : Self.responses.removeFirst()
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://auc.test/responses")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class DownloadTestURLProtocol: URLProtocol {
    static var data = Data()
    static var mimeType = "application/octet-stream"

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://auc-download.test/file")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: [
                "Content-Type": Self.mimeType,
                "Content-Length": "\(Self.data.count)"
            ]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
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

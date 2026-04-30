import AppKit
import Foundation

@MainActor
final class AgentPanelModel: ObservableObject {
    @Published var prompt = ""
    @Published var preparedTask: PreparedTask?
    @Published var events: [TaskEvent] = []
    @Published var errorMessage: String?
    @Published var runSummary: TaskRunSummary?
    @Published var extractionPreview: ExtractionPreview?
    @Published var runHistory: [TaskRunSummary] = []
    @Published var doctorReport: DoctorReport?
    @Published var demoDataSet: DemoDataSet?
    @Published var isPreparing = false
    @Published var isRunning = false
    @Published var isRunningDoctor = false
    @Published var hasDismissedSetup: Bool

    private let context: AgentContext
    private let runner: AgentRunner
    private let historyStore: RunHistoryStore
    private let setupDismissedKey = "AgentUsesComputer.hasDismissedSetup.v1"

    init(context: AgentContext = .live()) {
        self.context = context
        self.runner = AgentRunner(context: context)
        self.historyStore = RunHistoryStore(outputRoot: context.outputRoot)
        self.runHistory = historyStore.load()
        self.hasDismissedSetup = UserDefaults.standard.bool(forKey: setupDismissedKey)
    }

    var canPrepare: Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isPreparing && !isRunning
    }

    var canRun: Bool {
        preparedTask?.isExecutable == true && !isPreparing && !isRunning
    }

    var completedArtifacts: [URL] {
        events.last(where: { $0.kind == .completed })?.artifactPaths ?? []
    }

    var isDemoMode: Bool {
        context.docConverter.modeDescription.localizedCaseInsensitiveContains("mock")
    }

    func prepare() {
        guard canPrepare else { return }
        isPreparing = true
        errorMessage = nil
        preparedTask = nil
        events = []
        runSummary = nil
        extractionPreview = nil

        let prompt = prompt
        Task {
            do {
                preparedTask = try await runner.prepare(prompt: prompt)
            } catch {
                errorMessage = displayMessage(for: error)
            }
            isPreparing = false
        }
    }

    func runPreparedTask() {
        guard let preparedTask, !isRunning else { return }
        isRunning = true
        errorMessage = nil
        events = []
        runSummary = nil
        extractionPreview = nil

        Task {
            for await event in runner.run(task: preparedTask) {
                events.append(event)
                if let preview = event.extractionPreview {
                    extractionPreview = preview
                }
                if event.kind == .verificationFailed {
                    errorMessage = event.message
                }
            }
            if preparedTask.recipeName != PlanningPipeline.visualExtractionRecipeName || extractionPreview == nil {
                let summary = TaskRunSummary.make(task: preparedTask, events: events)
                runSummary = summary
                try? historyStore.append(summary)
                runHistory = historyStore.load()
            }
            isRunning = false
        }
    }

    func saveExtractionPreview() {
        guard let preparedTask, let extractionPreview, !isRunning else { return }
        isRunning = true
        errorMessage = nil

        Task {
            do {
                let summary = try runner.saveExtractionPreview(extractionPreview, for: preparedTask)
                runSummary = summary
                try? historyStore.append(summary)
                runHistory = historyStore.load()
            } catch {
                errorMessage = displayMessage(for: error)
            }
            isRunning = false
        }
    }

    func reset() {
        preparedTask = nil
        events = []
        errorMessage = nil
        runSummary = nil
        extractionPreview = nil
    }

    func runDoctor() {
        guard !isRunningDoctor else { return }
        isRunningDoctor = true
        errorMessage = nil

        Task {
            doctorReport = await runner.runDoctor()
            isRunningDoctor = false
        }
    }

    func runFirstLaunchDoctorIfNeeded() {
        guard !hasDismissedSetup, doctorReport == nil, !isRunningDoctor else {
            return
        }
        runDoctor()
    }

    func dismissSetup() {
        hasDismissedSetup = true
        UserDefaults.standard.set(true, forKey: setupDismissedKey)
    }

    func createDemoData() {
        do {
            demoDataSet = try runner.createDemoData()
            errorMessage = nil
        } catch {
            errorMessage = displayMessage(for: error)
        }
    }

    func usePrompt(_ prompt: String) {
        self.prompt = prompt
        preparedTask = nil
        events = []
        errorMessage = nil
        runSummary = nil
        extractionPreview = nil
    }

    func applyClarification(_ clarification: String) {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        prompt = [trimmedPrompt, clarification]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        prepare()
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openOutputsFolder() {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("AgentUsesComputer/Outputs", isDirectory: true)
        NSWorkspace.shared.open(root)
    }

    func openAccessibilitySettings() {
        openPrivacySettings(anchor: "Privacy_Accessibility")
    }

    func openScreenRecordingSettings() {
        openPrivacySettings(anchor: "Privacy_ScreenCapture")
    }

    func openAutomationSettings() {
        openPrivacySettings(anchor: "Privacy_Automation")
    }

    func openFilesAndFoldersSettings() {
        openPrivacySettings(anchor: "Privacy_FilesAndFolders")
    }

    private func openPrivacySettings(anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func displayMessage(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

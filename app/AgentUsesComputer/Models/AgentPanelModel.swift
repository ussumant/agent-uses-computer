import AppKit
import Foundation

@MainActor
final class AgentPanelModel: ObservableObject {
    @Published var prompt = ""
    @Published var preparedTask: PreparedTask?
    @Published var events: [TaskEvent] = []
    @Published var errorMessage: String?
    @Published var runSummary: TaskRunSummary?
    @Published var runHistory: [TaskRunSummary] = []
    @Published var doctorReport: DoctorReport?
    @Published var demoDataSet: DemoDataSet?
    @Published var isPreparing = false
    @Published var isRunning = false
    @Published var isRunningDoctor = false

    private let context: AgentContext
    private let runner: AgentRunner
    private let historyStore: RunHistoryStore

    init(context: AgentContext = .live()) {
        self.context = context
        self.runner = AgentRunner(context: context)
        self.historyStore = RunHistoryStore(outputRoot: context.outputRoot)
        self.runHistory = historyStore.load()
    }

    var canPrepare: Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isPreparing && !isRunning
    }

    var canRun: Bool {
        preparedTask != nil && !isPreparing && !isRunning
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

        Task {
            for await event in runner.run(task: preparedTask) {
                events.append(event)
                if event.kind == .verificationFailed {
                    errorMessage = event.message
                }
            }
            let summary = TaskRunSummary.make(task: preparedTask, events: events)
            runSummary = summary
            try? historyStore.append(summary)
            runHistory = historyStore.load()
            isRunning = false
        }
    }

    func reset() {
        preparedTask = nil
        events = []
        errorMessage = nil
        runSummary = nil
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
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openOutputsFolder() {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("AgentUsesComputer/Outputs", isDirectory: true)
        NSWorkspace.shared.open(root)
    }

    private func displayMessage(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

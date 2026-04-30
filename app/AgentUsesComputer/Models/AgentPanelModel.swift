import ApplicationServices
import AppKit
import CoreGraphics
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
    @Published var permissionNudgeMessage: String?
    @Published var permissionFlows: [PermissionKind: PermissionFlowItem] = PermissionFlowItem.defaults(now: Date())
    @Published var hasDismissedSetup: Bool
    @Published var isShowingSettings = false

    private var context: AgentContext
    private var runner: AgentRunner
    private var historyStore: RunHistoryStore
    private let setupDismissedKey = "AgentUsesComputer.hasDismissedSetup.v1"
    private let permissionPollAttempts = 15
    private let permissionPollInterval: UInt64 = 2_000_000_000
    private var permissionWatchTasks: [PermissionKind: Task<Void, Never>] = [:]
    private var activePrepareTask: Task<Void, Never>?
    private var activeRunTask: Task<Void, Never>?
    private var activeSaveTask: Task<Void, Never>?
    private var activeOperationID: UUID?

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

    var canSubmit: Bool {
        canPrepare
    }

    var canRun: Bool {
        preparedTask?.isExecutable == true && !isPreparing && !isRunning
    }

    var completedArtifacts: [URL] {
        events.last(where: { $0.kind == .completed })?.artifactPaths ?? []
    }

    var canSaveExtractionPreview: Bool {
        guard let extractionPreview else { return false }
        return !isRunning
            && !extractionPreview.rows.isEmpty
            && extractionPreview.saveRecommendation != .blocked
    }

    var isDemoMode: Bool {
        context.docConverter.modeDescription.localizedCaseInsensitiveContains("mock")
    }

    var outputRoot: URL {
        context.outputRoot
    }

    var workspaceRoot: URL {
        context.workspaceRoot
    }

    var allowedReadRoots: [URL] {
        context.allowedReadRoots
    }

    var orderedPermissionFlows: [PermissionFlowItem] {
        let order: [PermissionKind] = [.managedFolders, .accessibility, .screenRecording, .automation]
        return order.compactMap { permissionFlows[$0] }
    }

    var corePermissionFlows: [PermissionFlowItem] {
        [.managedFolders].compactMap { permissionFlows[$0] }
    }

    var docConverterDescription: String {
        context.docConverter.modeDescription
    }

    var understandingModeDescription: String {
        context.understandingConnector.modeDescription
    }

    var needsAccessibilityRepair: Bool {
        guard let message = errorMessage?.lowercased() else { return false }
        return message.contains("accessibility")
            || message.contains("not allowed to send keystrokes")
            || message.contains("system events")
            || message.contains("(1002)")
    }

    func prepare() {
        guard canPrepare else { return }
        cancelActiveOperation()
        isPreparing = true
        errorMessage = nil
        preparedTask = nil
        events = []
        runSummary = nil
        extractionPreview = nil

        let prompt = prompt
        let operationID = beginOperation()
        activePrepareTask = Task { @MainActor in
            do {
                let task = try await runner.prepare(prompt: prompt)
                guard isCurrentOperation(operationID), !Task.isCancelled else { return }
                preparedTask = task
                handlePreparedTaskSideEffects(task)
                isPreparing = false
                activePrepareTask = nil
                finishOperation(operationID)
            } catch is CancellationError {
                guard isCurrentOperation(operationID) else { return }
                isPreparing = false
                activePrepareTask = nil
                finishOperation(operationID)
            } catch {
                guard isCurrentOperation(operationID) else { return }
                errorMessage = displayMessage(for: error)
                isPreparing = false
                activePrepareTask = nil
                finishOperation(operationID)
            }
        }
    }

    func submitPrompt() {
        guard canSubmit else { return }
        cancelActiveOperation()
        isPreparing = true
        errorMessage = nil
        preparedTask = nil
        events = []
        runSummary = nil
        extractionPreview = nil

        let prompt = prompt
        let operationID = beginOperation()
        activePrepareTask = Task { @MainActor in
            do {
                let task = try await runner.prepare(prompt: prompt)
                guard isCurrentOperation(operationID), !Task.isCancelled else { return }
                preparedTask = task
                handlePreparedTaskSideEffects(task)
                isPreparing = false
                activePrepareTask = nil
                finishOperation(operationID)

                if task.isExecutable && (task.intentAnalysis?.canExecute ?? true) {
                    run(task: task)
                }
            } catch is CancellationError {
                guard isCurrentOperation(operationID) else { return }
                isPreparing = false
                activePrepareTask = nil
                finishOperation(operationID)
            } catch {
                guard isCurrentOperation(operationID) else { return }
                errorMessage = displayMessage(for: error)
                isPreparing = false
                activePrepareTask = nil
                finishOperation(operationID)
            }
        }
    }

    func runPreparedTask() {
        guard let preparedTask, !isRunning else { return }
        run(task: preparedTask)
    }

    private func run(task preparedTask: PreparedTask) {
        guard !isRunning else { return }
        cancelActiveOperation()
        isRunning = true
        errorMessage = nil
        events = []
        runSummary = nil
        extractionPreview = nil

        let operationID = beginOperation()
        activeRunTask = Task { @MainActor in
            for await event in runner.run(task: preparedTask) {
                guard isCurrentOperation(operationID), !Task.isCancelled else { return }
                events.append(event)
                if let preview = event.extractionPreview {
                    extractionPreview = preview
                }
                if event.kind == .verificationFailed {
                    errorMessage = event.message
                }
            }
            guard isCurrentOperation(operationID), !Task.isCancelled else { return }
            if preparedTask.recipeName != PlanningPipeline.visualExtractionRecipeName || extractionPreview == nil {
                let summary = TaskRunSummary.make(task: preparedTask, events: events)
                runSummary = summary
                try? historyStore.append(summary)
                runHistory = historyStore.load()
            }
            isRunning = false
            activeRunTask = nil
            finishOperation(operationID)
        }
    }

    func saveExtractionPreview() {
        guard let preparedTask, let extractionPreview, !isRunning else { return }
        cancelActiveOperation()
        isRunning = true
        errorMessage = nil

        let operationID = beginOperation()
        activeSaveTask = Task { @MainActor in
            do {
                let summary = try runner.saveExtractionPreview(extractionPreview, for: preparedTask)
                guard isCurrentOperation(operationID), !Task.isCancelled else { return }
                runSummary = summary
                try? historyStore.append(summary)
                runHistory = historyStore.load()
            } catch is CancellationError {
                guard isCurrentOperation(operationID) else { return }
            } catch {
                guard isCurrentOperation(operationID) else { return }
                errorMessage = displayMessage(for: error)
            }
            isRunning = false
            activeSaveTask = nil
            finishOperation(operationID)
        }
    }

    func retryVisualExtractionCapture() {
        guard preparedTask?.recipeName == PlanningPipeline.visualExtractionRecipeName else { return }
        runPreparedTask()
    }

    func reset() {
        cancelActiveOperation()
        preparedTask = nil
        events = []
        errorMessage = nil
        runSummary = nil
        extractionPreview = nil
    }

    func cancelCurrentRun() {
        guard isPreparing || isRunning else { return }

        let shouldSummarize = isRunning
        let taskToSummarize = preparedTask
        activePrepareTask?.cancel()
        activeRunTask?.cancel()
        activeSaveTask?.cancel()
        activePrepareTask = nil
        activeRunTask = nil
        activeSaveTask = nil
        activeOperationID = nil

        isPreparing = false
        isRunning = false
        errorMessage = nil
        extractionPreview = nil

        guard shouldSummarize, let taskToSummarize else {
            return
        }

        let cancelledEvent = TaskEvent(
            kind: .cancelled,
            stage: "cancelled",
            message: "Cancelled by user.",
            progress: events.last?.progress ?? 0
        )
        events.append(cancelledEvent)
        let summary = TaskRunSummary.make(task: taskToSummarize, events: events)
        runSummary = summary
        try? historyStore.append(summary)
        runHistory = historyStore.load()
    }

    func toggleSettings() {
        isShowingSettings.toggle()
        if isShowingSettings, doctorReport == nil {
            runDoctor()
        }
    }

    func runDoctor() {
        guard !isRunningDoctor else { return }
        isRunningDoctor = true
        errorMessage = nil
        permissionNudgeMessage = nil

        Task {
            let report = await runner.runDoctor()
            applyDoctorReport(report)
            isRunningDoctor = false
        }
    }

    func recheckPermissionsAfterFocus() {
        guard !isRunningDoctor else { return }
        Task {
            let report = await runner.runDoctor()
            applyDoctorReport(report)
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

    func applyClarification(_ option: ClarificationOption) {
        switch option.kind {
        case .appendToPrompt:
            guard let appendText = option.appendText, !appendText.isEmpty else { return }
            applyClarificationText(appendText)
        case .chooseFolder:
            chooseFolderForClarification()
        }
    }

    func applyClarification(_ clarification: String) {
        applyClarificationText(clarification)
    }

    private func applyClarificationText(_ clarification: String) {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        prompt = [trimmedPrompt, clarification]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        submitPrompt()
    }

    private func chooseFolderForClarification() {
        let panel = NSOpenPanel()
        panel.title = "Choose Folder"
        panel.prompt = "Use Folder"
        panel.message = "Choose the folder this command should read."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        applyClarificationText("in \"\(url.standardizedFileURL.path)\"")
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openOutputsFolder() {
        NSWorkspace.shared.open(outputRoot)
    }

    func openWorkspaceFolder() {
        NSWorkspace.shared.open(workspaceRoot)
    }

    func addAllowedReadFolder() {
        let panel = NSOpenPanel()
        panel.title = "Add Allowed Input Folder"
        panel.prompt = "Allow"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        let nextRoots = context.allowedReadRoots + [url]
        SafetySettingsStore.saveAllowedReadRoots(nextRoots)
        reloadLiveContext()
        errorMessage = nil
    }

    func removeAllowedReadFolder(_ url: URL) {
        let nextRoots = context.allowedReadRoots.filter { $0.standardizedFileURL.path != url.standardizedFileURL.path }
        SafetySettingsStore.saveAllowedReadRoots(nextRoots)
        reloadLiveContext()
    }

    func resetAllowedReadFolders() {
        _ = SafetySettingsStore.resetAllowedReadRoots(outputRoot: outputRoot)
        reloadLiveContext()
    }

    func openAccessibilitySettings() {
        openPrivacySettings(anchor: "Privacy_Accessibility")
        markPermission(
            .accessibility,
            event: .waiting(message: "Accessibility settings are open. Enable auc or Xcode, then return here to recheck."),
            now: Date()
        )
        watchPermissionChanges(
            kind: .accessibility,
            targetCheckID: "spotify-ui-automation",
            waitingMessage: "Still waiting on Computer Use permission. Enable auc or Xcode in Accessibility, then quit/reopen if macOS does not refresh immediately."
        )
    }

    func openScreenRecordingSettings() {
        openPrivacySettings(anchor: "Privacy_ScreenCapture")
        markPermission(
            .screenRecording,
            event: .waiting(message: "Screen Recording settings are open. Enable auc or Xcode, then return here to recheck."),
            now: Date()
        )
        watchPermissionChanges(
            kind: .screenRecording,
            targetCheckID: "screen-recording",
            waitingMessage: "Still waiting on Screen Recording. Enable auc or Xcode, then quit/reopen if macOS does not refresh immediately."
        )
    }

    func openAutomationSettings() {
        openPrivacySettings(anchor: "Privacy_Automation")
        markPermission(
            .automation,
            event: .waiting(message: "Automation settings are open. macOS grants app-control access after the first Spotify control prompt."),
            now: Date()
        )
    }

    func openFilesAndFoldersSettings() {
        openPrivacySettings(anchor: "Privacy_FilesAndFolders")
        markPermission(
            .managedFolders,
            event: .waiting(message: "Files and Folders settings are open. Recheck after changing folder access."),
            now: Date()
        )
    }

    func requestAccessibilityPermission() {
        markPermission(
            .accessibility,
            event: .requestStarted(message: "Requesting Computer Use permission from macOS."),
            now: Date()
        )
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPrivacySettings(anchor: "Privacy_Accessibility")
        watchPermissionChanges(
            kind: .accessibility,
            targetCheckID: "spotify-ui-automation",
            waitingMessage: "Still waiting on Computer Use permission. Enable auc or Xcode in Accessibility, then quit/reopen if macOS does not refresh immediately."
        )
    }

    func requestScreenRecordingPermission() {
        markPermission(
            .screenRecording,
            event: .requestStarted(message: "Requesting Screen Recording permission from macOS."),
            now: Date()
        )
        NSApp.activate(ignoringOtherApps: true)
        let granted = CGRequestScreenCaptureAccess()
        if !granted {
            _ = CGWindowListCreateImage(
                CGRect(x: 0, y: 0, width: 1, height: 1),
                .optionOnScreenOnly,
                kCGNullWindowID,
                [.bestResolution]
            )
            permissionNudgeMessage = "macOS may ask you to add or toggle auc or Xcode in Screen Recording. After enabling it, quit and relaunch the app."
        }
        openPrivacySettings(anchor: "Privacy_ScreenCapture")
        watchPermissionChanges(
            kind: .screenRecording,
            targetCheckID: "screen-recording",
            waitingMessage: "Still waiting on Screen Recording permission. Enable auc or Xcode in Screen Recording, then quit/reopen if macOS does not refresh immediately."
        )
    }

    func skipOptionalPermissions() {
        let now = Date()
        for kind in [PermissionKind.accessibility, .screenRecording, .automation] {
            guard permissionFlows[kind]?.state != .granted else { continue }
            markPermission(
                kind,
                event: .skipped(message: "Skipped for now. You can enable this later from Settings."),
                now: now
            )
        }
    }

    func copyPermissionDiagnostics() {
        let flowLines = orderedPermissionFlows.map {
            "- \($0.title): \($0.state.rawValue) - \($0.detail)"
        }
        let doctorLines = (doctorReport?.checks ?? []).map {
            "- \($0.name): \($0.status.rawValue) - \($0.message)"
        }
        let text = ([
            "auc permission diagnostics",
            "",
            "Permission flows:",
        ] + flowLines + [
            "",
            "Doctor checks:",
        ] + doctorLines).joined(separator: "\n")

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        permissionNudgeMessage = "Copied permission diagnostics to the clipboard."
    }

    private func openPrivacySettings(anchor: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func beginOperation() -> UUID {
        let id = UUID()
        activeOperationID = id
        return id
    }

    private func isCurrentOperation(_ id: UUID) -> Bool {
        activeOperationID == id
    }

    private func finishOperation(_ id: UUID) {
        if activeOperationID == id {
            activeOperationID = nil
        }
    }

    private func cancelActiveOperation() {
        activePrepareTask?.cancel()
        activeRunTask?.cancel()
        activeSaveTask?.cancel()
        activePrepareTask = nil
        activeRunTask = nil
        activeSaveTask = nil
        activeOperationID = nil
    }

    private func watchPermissionChanges(
        kind: PermissionKind,
        targetCheckID: String,
        waitingMessage: String
    ) {
        permissionNudgeMessage = nil
        permissionWatchTasks[kind]?.cancel()
        markPermission(kind, event: .waiting(message: waitingMessage), now: Date())

        permissionWatchTasks[kind] = Task {
            for attempt in 0..<permissionPollAttempts {
                try? await Task.sleep(nanoseconds: permissionPollInterval)
                guard !Task.isCancelled else { return }
                let report = await runner.runDoctor(includeAdvanced: true)
                applyDoctorReport(report)
                let permissionReady = report.checks.first(where: { $0.id == targetCheckID })?.status == .passed
                if permissionReady {
                    markPermission(
                        kind,
                        event: .pollFinished(
                            granted: true,
                            attempt: attempt,
                            maxAttempts: permissionPollAttempts,
                            waitingMessage: waitingMessage
                        ),
                        now: Date()
                    )
                    permissionNudgeMessage = nil
                    return
                }
                markPermission(
                    kind,
                    event: .pollFinished(
                        granted: false,
                        attempt: attempt,
                        maxAttempts: permissionPollAttempts,
                        waitingMessage: waitingMessage
                    ),
                    now: Date()
                )
                if attempt == permissionPollAttempts - 1 {
                    permissionNudgeMessage = waitingMessage
                }
            }
        }
    }

    private func applyDoctorReport(_ report: DoctorReport) {
        doctorReport = report
        let now = Date()
        updateManagedFolderFlow(from: report, now: now)
        if report.checks.contains(where: { $0.id == "spotify-ui-automation" }) {
            updateFlow(kind: .accessibility, checkID: "spotify-ui-automation", from: report, now: now)
        }
        if report.checks.contains(where: { $0.id == "screen-recording" }) {
            updateFlow(kind: .screenRecording, checkID: "screen-recording", from: report, now: now)
        }
        if report.checks.contains(where: { $0.id == "apple-events" || $0.id == "spotify-scripting" }) {
            updateAutomationFlow(from: report, now: now)
        }
    }

    private func updateManagedFolderFlow(from report: DoctorReport, now: Date) {
        let output = report.checks.first { $0.id == "output-folder" }
        let whitelist = report.checks.first { $0.id == "readable-whitelist" }
        let outputReady = output?.status == .passed
        let whitelistFailed = whitelist?.status == .failed
        let granted = outputReady && !whitelistFailed
        let message = [output?.message, whitelist?.message]
            .compactMap { $0 }
            .joined(separator: " ")
        updatePermissionFlow(
            kind: .managedFolders,
            granted: granted,
            failed: output?.status == .failed || whitelistFailed,
            message: message.isEmpty ? "Managed output and input folders are being checked." : message,
            now: now
        )
    }

    private func updateAutomationFlow(from report: DoctorReport, now: Date) {
        let purpose = report.checks.first { $0.id == "apple-events" }
        let spotifyScripting = report.checks.first { $0.id == "spotify-scripting" }
        let message = [purpose?.message, spotifyScripting?.message]
            .compactMap { $0 }
            .joined(separator: " ")
        let granted = purpose?.status == .passed && spotifyScripting?.status == .passed
        updatePermissionFlow(
            kind: .automation,
            granted: granted,
            failed: false,
            message: message.isEmpty
                ? "macOS prompts for Automation the first time the app controls Spotify."
                : message,
            now: now
        )
    }

    private func updateFlow(
        kind: PermissionKind,
        checkID: String,
        from report: DoctorReport,
        now: Date
    ) {
        guard let check = report.checks.first(where: { $0.id == checkID }) else {
            updatePermissionFlow(
                kind: kind,
                granted: false,
                failed: false,
                message: "Doctor has not reported this permission yet.",
                now: now
            )
            return
        }

        updatePermissionFlow(
            kind: kind,
            granted: check.status == .passed,
            failed: check.status == .failed,
            message: check.message,
            now: now
        )
    }

    private func updatePermissionFlow(
        kind: PermissionKind,
        granted: Bool,
        failed: Bool,
        message: String,
        now: Date
    ) {
        let current = permissionFlows[kind] ?? PermissionFlowItem(
            kind: kind,
            isOptional: kind != .managedFolders,
            detail: message
        )

        if granted {
            markPermission(kind, event: .checkFinished(granted: true, message: message), now: now)
            return
        }

        if current.state == .waiting || current.state == .requesting || current.state == .nudging {
            var next = current
            if current.state == .requesting {
                next = current.applying(.waiting(message: message), now: now)
            } else {
                next.detail = current.detail.isEmpty ? message : current.detail
                next.lastCheckedAt = now
            }
            permissionFlows[kind] = next
            return
        }

        if current.state == .optionalSkipped {
            return
        }

        if failed {
            markPermission(kind, event: .failed(message: message), now: now)
        } else {
            markPermission(kind, event: .checkFinished(granted: false, message: message), now: now)
        }
    }

    private func markPermission(_ kind: PermissionKind, event: PermissionFlowEvent, now: Date) {
        let current = permissionFlows[kind] ?? PermissionFlowItem(
            kind: kind,
            isOptional: kind != .managedFolders,
            detail: ""
        )
        permissionFlows[kind] = current.applying(event, now: now)
    }

    private func handlePreparedTaskSideEffects(_ task: PreparedTask) {
        if task.intentAnalysis?.missingSlots.contains(where: {
            $0.localizedCaseInsensitiveContains("Accessibility") || $0.localizedCaseInsensitiveContains("Computer Use")
        }) == true {
            isShowingSettings = true
            requestAccessibilityPermission()
        }
    }

    private func displayMessage(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private func reloadLiveContext() {
        let nextContext = AgentContext.live()
        context = nextContext
        runner = AgentRunner(context: nextContext)
        historyStore = RunHistoryStore(outputRoot: nextContext.outputRoot)
        runHistory = historyStore.load()
        doctorReport = nil
        runDoctor()
    }
}

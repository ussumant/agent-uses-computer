import ApplicationServices
import AppKit
import Contacts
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
    @Published var taskRecords: [TaskRecord] = []
    @Published var selectedTaskRecord: TaskRecord?
    @Published var launcherSearch = ""
    @Published var recentContextItems: [RecentContextItem] = []
    @Published var activeContextItem: RecentContextItem?
    @Published var activeTaskThread: TaskThread?
    @Published var activeTaskRuns: [TaskRunSummary] = []
    @Published var isFollowUpMode = false
    @Published var doctorReport: DoctorReport?
    @Published var demoDataSet: DemoDataSet?
    @Published var isPreparing = false
    @Published var isRunning = false
    @Published var isRunningDoctor = false
    @Published var permissionNudgeMessage: String?
    @Published var permissionFlows: [PermissionKind: PermissionFlowItem] = PermissionFlowItem.defaults(now: Date())
    @Published var hasDismissedSetup: Bool
    @Published var isShowingSettings = false
    @Published var openAIAPIKeyInput = ""
    @Published var openAIModelInput: String
    @Published var openAIReasoningEffortInput: String
    @Published var hasOpenAIAPIKey: Bool
    @Published var hasSavedOpenAIAPIKey: Bool
    @Published var isOpenAIDemoMode = false
    @Published var isDemoKeyActive = false
    @Published var hasSeededDemoKey = false
    @Published var demoReleaseVersion = AgentPanelModel.bundleOnboardingVersion
    @Published var demoBudgetLabel = "$5 budget"
    @Published var yoloModeEnabled = true
    @Published var isNotchLauncherEnabled: Bool
    @Published var isPrivateNotchOverlayEnabled: Bool
    @Published var useBottomLauncherFallback: Bool
    @Published var notchDisplayMode: AUCNotchDisplayMode
    @Published var selectedRiskOverride: ToolPlannerRiskOverride = .high

    private var context: AgentContext
    private var runner: AgentRunner
    private var taskRuntime: TaskRuntimeService
    private var historyStore: RunHistoryStore
    private var recentContextStore = RecentContextStore()
    private var taskThreadStore = TaskThreadStore()
    private var preparedTaskThreads: [UUID: TaskThreadPreparation] = [:]
    private let setupDismissedKey = "AgentUsesComputer.hasDismissedSetup.v1"
    private let permissionPollAttempts = 15
    private let permissionPollInterval: UInt64 = 2_000_000_000
    private var permissionWatchTasks: [PermissionKind: Task<Void, Never>] = [:]
    private var activePrepareTask: Task<Void, Never>?
    private var activeRunTask: Task<Void, Never>?
    private var activeSaveTask: Task<Void, Never>?
    private var activeOperationID: UUID?
    private let installID: UUID
    private let onboardingCompletedVersionKey = "AgentUsesComputer.onboardingCompletedVersion.v1"
    private static var bundleOnboardingVersion: String {
        let info = Bundle.main.infoDictionary
        let shortVersion = (info?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let buildVersion = (info?["CFBundleVersion"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch (shortVersion?.isEmpty == false ? shortVersion : nil, buildVersion?.isEmpty == false ? buildVersion : nil) {
        case let (short?, build?):
            return "\(short)-\(build)"
        case let (short?, nil):
            return short
        case let (nil, build?):
            return build
        default:
            return "standard"
        }
    }

    init(context: AgentContext = .live()) {
        self.context = context
        self.runner = AgentRunner(context: context)
        self.taskRuntime = TaskRuntimeService(context: context)
        self.historyStore = RunHistoryStore(outputRoot: context.outputRoot)
        self.installID = AgentInstallIdentity.installID()
        let loadedHistory = historyStore.load()
        self.runHistory = loadedHistory
        for summary in loadedHistory.reversed() where summary.succeeded {
            recentContextStore.ingest(summary: summary)
        }
        self.hasDismissedSetup = UserDefaults.standard.bool(forKey: setupDismissedKey)
        self.openAIModelInput = PlannerCredentialStore.resolvedModel()
        self.openAIReasoningEffortInput = PlannerCredentialStore.resolvedReasoningEffort()
        self.hasOpenAIAPIKey = PlannerCredentialStore.hasConfiguredOpenAIAPIKey(checkKeychain: false)
        self.hasSavedOpenAIAPIKey = false
        self.isNotchLauncherEnabled = AUCNotchSettingsStore.isNotchEnabled()
        self.isPrivateNotchOverlayEnabled = AUCNotchSettingsStore.isPrivateOverlayEnabled()
        self.useBottomLauncherFallback = AUCNotchSettingsStore.isBottomFallbackEnabled()
        self.notchDisplayMode = AUCNotchSettingsStore.displayMode()
        refreshRecentContextPublishedState()
        refreshTaskThreadPublishedState()
        Task { @MainActor [weak self] in
            await self?.refreshTaskRecords()
        }
    }

    var openAIOnboardingStatusTitle: String {
        if isDemoKeyActive {
            return "Demo key active · \(demoBudgetLabel)"
        }
        if hasOpenAIAPIKey {
            return "OpenAI connected"
        }
        if hasSeededDemoKey {
            return "Demo key ready"
        }
        return "OpenAI key needed"
    }

    var openAIOnboardingStatusDetail: String {
        if isDemoKeyActive {
            return "AUC is using the packaged demo key for this release."
        }
        if hasOpenAIAPIKey {
            return "AUC will use the saved key and model for tasks."
        }
        if hasSeededDemoKey {
            return "AUC can save the packaged demo key locally before tasks run."
        }
        return "Paste a key now, or add one later in Settings."
    }

    var shouldPresentOnboarding: Bool {
        let completedVersion = UserDefaults.standard.string(forKey: onboardingCompletedVersionKey)
        return completedVersion != demoReleaseVersion
    }

    func configureDemoRelease(_ config: DemoReleaseConfig?) {
        guard let config, config.isOpenAIDemo else {
            demoReleaseVersion = Self.bundleOnboardingVersion
            hasSeededDemoKey = false
            isOpenAIDemoMode = false
            refreshOpenAISettingsStatus(checkKeychain: false)
            return
        }
        isOpenAIDemoMode = true
        demoReleaseVersion = config.effectiveReleaseVersion
        demoBudgetLabel = config.effectiveBudgetLabel
        hasSeededDemoKey = config.trimmedSeededKey != nil
        if let key = config.trimmedSeededKey {
            PlannerCredentialStore.activateDemoOpenAIAPIKey(key)
            PlannerCredentialStore.saveModel(PlannerCredentialStore.defaultModel)
            PlannerCredentialStore.saveReasoningEffort(PlannerCredentialStore.defaultReasoningEffort)
            isDemoKeyActive = true
        }
        refreshOpenAISettingsStatus(checkKeychain: false)
    }

    func applySeededDemoKeyIfNeeded(_ config: DemoReleaseConfig?) {
        if isOpenAIDemoMode, let key = config?.trimmedSeededKey {
            PlannerCredentialStore.activateDemoOpenAIAPIKey(key)
            isDemoKeyActive = true
        }
        refreshOpenAISettingsStatus(checkKeychain: false)
    }

    func completeOnboarding() {
        UserDefaults.standard.set(demoReleaseVersion, forKey: onboardingCompletedVersionKey)
    }

    func resetOnboardingForCurrentVersion() {
        UserDefaults.standard.removeObject(forKey: onboardingCompletedVersionKey)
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

    var canRunAnyway: Bool {
        !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isPreparing && !isRunning
    }

    var pendingConfirmationEvent: TaskEvent? {
        events.last(where: { $0.kind == .confirmationRequired })
    }

    var canConfirmPendingSend: Bool {
        pendingConfirmationEvent != nil && preparedTask != nil && !isPreparing && !isRunning
    }

    var effectiveRiskOverride: ToolPlannerRiskOverride {
        yoloModeEnabled ? .high : .medium
    }

    var completedArtifacts: [URL] {
        if let summary = runSummary {
            return summary.primaryArtifactPaths
        }
        let completed = events.last(where: { $0.kind == .completed })?.artifactPaths ?? []
        let contextItems = events.flatMap(\.contextItems)
        return DisplayArtifactResolver.resolve(
            rawArtifactPaths: completed,
            plannedOutputs: preparedTask?.outputPaths ?? [],
            contextItems: contextItems,
            prompt: preparedTask?.prompt ?? prompt
        ).primary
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
        let order: [PermissionKind] = [.managedFolders, .automation, .contacts, .accessibility, .screenRecording]
        return order.compactMap { permissionFlows[$0] }
    }

    var corePermissionFlows: [PermissionFlowItem] {
        orderedPermissionFlows
    }

    var docConverterDescription: String {
        context.docConverter.modeDescription
    }

    var understandingModeDescription: String {
        context.understandingConnector.modeDescription
    }

    var openAIKeyStatusDescription: String {
        if isDemoKeyActive || PlannerCredentialStore.demoOpenAIAPIKey() != nil {
            return "Demo key active · \(demoBudgetLabel)"
        }
        if ProcessInfo.processInfo.environment["OPENAI_API_KEY"]?.isEmpty == false {
            return "Using environment"
        }
        return hasSavedOpenAIAPIKey ? "Stored in Keychain" : "Missing"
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
        let thread = prepareTaskThread(for: prompt)
        let operationID = beginOperation()
        activePrepareTask = Task { @MainActor in
            do {
                let task = try await runner.prepare(
                    prompt: prompt,
                    recentContext: currentRunContextItems(),
                    activeContextID: currentRunActiveContextID(),
                    activeTask: thread.thread
                )
                guard isCurrentOperation(operationID), !Task.isCancelled else { return }
                preparedTask = task
                preparedTaskThreads[task.id] = thread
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
        selectedTaskRecord = nil
        events = []
        runSummary = nil
        extractionPreview = nil

        let prompt = prompt
        let thread = prepareTaskThread(for: prompt)
        let operationID = beginOperation()
        activePrepareTask = Task { @MainActor in
            let runtimeRun = taskRuntime.start(
                prompt: prompt,
                contextItems: currentRunContextItems(),
                taskThreadID: thread.thread.id,
                parentTaskID: thread.parentRunID,
                taskTitle: thread.thread.title,
                isFollowUp: thread.isFollowUp
            )
            guard isCurrentOperation(operationID), !Task.isCancelled else { return }
            preparedTask = runtimeRun.task
            preparedTaskThreads[runtimeRun.task.id] = thread
            handlePreparedTaskSideEffects(runtimeRun.task)
            isPreparing = false
            activePrepareTask = nil
            finishOperation(operationID)
            run(runtimeRun: runtimeRun)
        }
    }

    func runPreparedTask() {
        guard let preparedTask, !isRunning else { return }
        run(task: preparedTask)
    }

    func confirmPendingSend() {
        guard canConfirmPendingSend, let preparedTask, let confirmation = pendingConfirmationEvent else { return }
        if confirmation.metadata["local.route"] == "send_message" {
            var metadata = confirmation.metadata
            metadata["allowSend"] = "true"
            let thread = preparedTaskThreads[preparedTask.id] ?? prepareTaskThread(for: preparedTask.prompt)
            let runtimeRun = taskRuntime.start(
                prompt: preparedTask.prompt,
                contextItems: currentRunContextItems(),
                taskThreadID: thread.thread.id,
                parentTaskID: thread.parentRunID,
                taskTitle: thread.thread.title,
                isFollowUp: thread.isFollowUp,
                forcedMetadata: metadata
            )
            self.preparedTask = runtimeRun.task
            preparedTaskThreads[runtimeRun.task.id] = thread
            run(runtimeRun: runtimeRun)
            return
        }
        let confirmedTask = preparedTask.withMetadata(["allowSend": "true"])
        self.preparedTask = confirmedTask
        run(task: confirmedTask)
    }

    func cancelPendingSend() {
        guard pendingConfirmationEvent != nil, !isRunning else { return }
        events.append(TaskEvent(
            kind: .cancelled,
            stage: "confirmation",
            message: "Send cancelled by user.",
            progress: 1.0
        ))
        if let preparedTask {
            let summary = makeThreadedSummary(task: preparedTask, events: events)
            runSummary = summary
            try? historyStore.append(summary)
            runHistory = historyStore.load()
            rememberCompletedRun(summary)
        }
    }

    func runAnywayWithRiskOverride() {
        guard canRunAnyway else { return }
        let riskOverride = effectiveRiskOverride
        selectedRiskOverride = riskOverride
        submitPrompt()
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
                rememberRecentContext(from: event)
                if let preview = event.extractionPreview {
                    extractionPreview = preview
                }
                if event.kind == .verificationFailed {
                    errorMessage = event.message
                }
            }
            guard isCurrentOperation(operationID), !Task.isCancelled else { return }
            let isWaitingForConfirmation = events.last(where: { $0.kind == .confirmationRequired }) != nil
                && !events.contains(where: { [.verificationPassed, .verificationFailed, .cancelled, .completed].contains($0.kind) })
            if !isWaitingForConfirmation,
               preparedTask.recipeName != PlanningPipeline.visualExtractionRecipeName || extractionPreview == nil {
                let summary = makeThreadedSummary(task: preparedTask, events: events)
                runSummary = summary
                try? historyStore.append(summary)
                runHistory = historyStore.load()
                rememberCompletedRun(summary)
            }
            isRunning = false
            activeRunTask = nil
            finishOperation(operationID)
        }
    }

    private func run(runtimeRun: TaskRuntimeRun) {
        guard !isRunning else { return }
        cancelActiveOperation()
        isRunning = true
        errorMessage = nil
        events = []
        runSummary = nil
        extractionPreview = nil

        let preparedTask = runtimeRun.task
        let operationID = beginOperation()
        activeRunTask = Task { @MainActor in
            for await event in runtimeRun.events {
                guard isCurrentOperation(operationID), !Task.isCancelled else { return }
                events.append(event)
                rememberRecentContext(from: event)
                if let preview = event.extractionPreview {
                    extractionPreview = preview
                }
                if event.kind == .verificationFailed {
                    errorMessage = event.message
                }
            }
            guard isCurrentOperation(operationID), !Task.isCancelled else { return }
            let isWaitingForConfirmation = events.contains(where: { $0.kind == .confirmationRequired })
                && !events.contains(where: { [.completed, .cancelled, .verificationFailed].contains($0.kind) })
            if isWaitingForConfirmation {
                isRunning = false
                activeRunTask = nil
                finishOperation(operationID)
                return
            }
            let summary = makeThreadedSummary(task: preparedTask, events: events)
            runSummary = summary
            try? historyStore.append(summary)
            runHistory = historyStore.load()
            rememberCompletedRun(summary)
            await refreshTaskRecords()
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
                rememberRecentContext(from: summary)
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
        selectedTaskRecord = nil
        events = []
        errorMessage = nil
        runSummary = nil
        extractionPreview = nil
    }

    func startFollowUp(draft: String = "") {
        reset()
        isFollowUpMode = true
        prompt = draft
        refreshTaskThreadPublishedState()
    }

    func detachActiveContext() {
        recentContextStore.clearActive()
        isFollowUpMode = false
        refreshRecentContextPublishedState()
    }

    func closeActiveTaskThread() {
        taskThreadStore.closeActiveThread()
        isFollowUpMode = false
        refreshTaskThreadPublishedState()
    }

    func cancelCurrentRun() {
        guard isPreparing || isRunning else { return }

        let shouldSummarize = isRunning
        let taskToSummarize = preparedTask
        activePrepareTask?.cancel()
        activeRunTask?.cancel()
        activeSaveTask?.cancel()
        if let taskToSummarize {
            taskRuntime.cancel(taskID: taskToSummarize.id)
        }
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
        let summary = makeThreadedSummary(task: taskToSummarize, events: events)
        runSummary = summary
        try? historyStore.append(summary)
        rememberCompletedRun(summary)
        runHistory = historyStore.load()
    }

    func toggleSettings() {
        isShowingSettings.toggle()
        if isShowingSettings {
            refreshOpenAISettingsStatus()
        }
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
        launcherSearch = prompt
        preparedTask = nil
        selectedTaskRecord = nil
        events = []
        errorMessage = nil
        runSummary = nil
        extractionPreview = nil
    }

    func submitLauncherPrompt(_ prompt: String) {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else { return }
        self.prompt = trimmedPrompt
        launcherSearch = trimmedPrompt
        selectedTaskRecord = nil
        submitPrompt()
    }

    func openTaskRecord(_ record: TaskRecord) {
        let relatedRecords = recordsInSameThread(as: record)
        _ = taskThreadStore.resume(record: record, relatedRecords: relatedRecords)
        selectedTaskRecord = record
        prompt = record.prompt
        launcherSearch = record.prompt
        errorMessage = nil
        extractionPreview = nil
        runSummary = nil
        preparedTask = record.status == .running || record.status == .queued
            ? taskRuntime.prepare(prompt: record.prompt, createdAt: record.createdAt)
            : nil
        events = relatedRecords.flatMap { related in
            related.messages.map { message in
                TaskEvent(
                    kind: message.kind == .user ? .started : .answer,
                    stage: message.kind.rawValue,
                    message: message.content,
                    progress: related.status == .completed ? 1.0 : 0.5,
                    artifactPaths: related.artifacts.map(\.path),
                    contextItems: related.contextItems
                )
            }
        }
        if let latest = relatedRecords.last, latest.status == .completed {
            events.append(TaskEvent(
                kind: .completed,
                stage: "history",
                message: latest.verifierMessage ?? "Loaded from task history.",
                progress: 1.0,
                artifactPaths: latest.artifacts.map(\.path),
                contextItems: latest.contextItems
            ))
        }
        for related in relatedRecords {
            rememberContext(from: related)
        }
        refreshTaskThreadPublishedState()
    }

    func submitFollowUpFromSelectedTask(_ draft: String) {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        selectedTaskRecord = nil
        isFollowUpMode = true
        prompt = trimmed
        launcherSearch = trimmed
        submitPrompt()
    }

    func applyClarification(_ option: ClarificationOption) {
        recentContextStore.activateItem(matching: [
            option.label,
            option.detail,
            option.appendText ?? "",
            option.replacementPrompt ?? ""
        ].joined(separator: " "))
        refreshRecentContextPublishedState()
        switch option.kind {
        case .appendToPrompt:
            guard let appendText = option.appendText, !appendText.isEmpty else { return }
            applyClarificationText(appendText)
        case .replacePrompt:
            let replacement = option.replacementPrompt ?? option.appendText ?? option.label
            applyReplacementPrompt(replacement)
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

    private func applyReplacementPrompt(_ replacement: String) {
        let trimmedReplacement = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedReplacement.isEmpty else { return }
        prompt = trimmedReplacement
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

    func saveOpenAISettings() {
        do {
            try PlannerCredentialStore.saveOpenAIAPIKey(openAIAPIKeyInput)
            PlannerCredentialStore.saveModel(openAIModelInput)
            PlannerCredentialStore.saveReasoningEffort(openAIReasoningEffortInput)
            openAIAPIKeyInput = ""
            isDemoKeyActive = false
            refreshOpenAISettingsStatus()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveOpenAIAPIKeyFromOnboarding(_ key: String) {
        openAIAPIKeyInput = key
        saveOpenAISettings()
        if hasSavedOpenAIAPIKey {
            isDemoKeyActive = false
        }
    }

    func pasteOpenAIAPIKeyFromClipboard() {
        guard let value = NSPasteboard.general.string(forType: .string) else {
            return
        }
        openAIAPIKeyInput = value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func clearOpenAIAPIKey() {
        do {
            try PlannerCredentialStore.deleteOpenAIAPIKey()
            openAIAPIKeyInput = ""
            isDemoKeyActive = false
            refreshOpenAISettingsStatus()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshOpenAISettingsStatus(checkKeychain: Bool = true) {
        openAIModelInput = PlannerCredentialStore.resolvedModel()
        openAIReasoningEffortInput = PlannerCredentialStore.resolvedReasoningEffort()
        isDemoKeyActive = isOpenAIDemoMode && PlannerCredentialStore.demoOpenAIAPIKey() != nil
        hasOpenAIAPIKey = PlannerCredentialStore.hasConfiguredOpenAIAPIKey(checkKeychain: checkKeychain)
        hasSavedOpenAIAPIKey = checkKeychain ? PlannerCredentialStore.savedOpenAIAPIKey() != nil : false
    }

    func setNotchLauncherEnabled(_ enabled: Bool) {
        isNotchLauncherEnabled = enabled
        if enabled {
            useBottomLauncherFallback = false
            AUCNotchSettingsStore.setBottomFallbackEnabled(false)
        }
        AUCNotchSettingsStore.setNotchEnabled(enabled)
    }

    func setPrivateNotchOverlayEnabled(_ enabled: Bool) {
        isPrivateNotchOverlayEnabled = enabled
        AUCNotchSettingsStore.setPrivateOverlayEnabled(enabled)
    }

    func setBottomLauncherFallback(_ enabled: Bool) {
        useBottomLauncherFallback = enabled
        if enabled {
            isNotchLauncherEnabled = false
            AUCNotchSettingsStore.setNotchEnabled(false)
        }
        AUCNotchSettingsStore.setBottomFallbackEnabled(enabled)
    }

    func setNotchDisplayMode(_ mode: AUCNotchDisplayMode) {
        notchDisplayMode = mode
        AUCNotchSettingsStore.setDisplayMode(mode)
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
            event: .waiting(message: "Automation settings are open. macOS grants app-control access per target app, such as Messages, Mail, Finder, and System Events."),
            now: Date()
        )
    }

    func openContactsSettings() {
        openPrivacySettings(anchor: "Privacy_Contacts")
        markPermission(
            .contacts,
            event: .waiting(message: "Contacts settings are open. Enable auc or Xcode, then return here to recheck."),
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

    func requestContactsPermission() {
        markPermission(
            .contacts,
            event: .requestStarted(message: "Requesting Contacts permission from macOS."),
            now: Date()
        )
        CNContactStore().requestAccess(for: .contacts) { [weak self] granted, error in
            DispatchQueue.main.async {
                guard let self else { return }
                let detail: String
                if granted {
                    detail = "Contacts access is granted. AUC can resolve names before message or email confirmations."
                } else if let error {
                    detail = "Contacts access was not granted: \(error.localizedDescription). You can still type exact phone numbers or emails."
                } else {
                    detail = "Contacts access was not granted. You can still type exact phone numbers or emails."
                }
                self.markPermission(
                    .contacts,
                    event: .checkFinished(granted: granted, message: detail),
                    now: Date()
                )
                if !granted {
                    self.permissionNudgeMessage = detail
                }
            }
        }
    }

    func requestAutomationPermission() {
        markPermission(
            .automation,
            event: .requestStarted(message: "Requesting Automation access for Messages, Mail, Finder, and System Events."),
            now: Date()
        )

        let probes = [
            ("Messages", "tell application \"Messages\" to count windows"),
            ("Mail", "tell application \"Mail\" to count windows"),
            ("Finder", "tell application \"Finder\" to get name"),
            ("System Events", "tell application \"System Events\" to count processes")
        ]
        var failures: [String] = []
        for (appName, source) in probes {
            var error: NSDictionary?
            _ = NSAppleScript(source: source)?.executeAndReturnError(&error)
            if let error {
                let message = error[NSAppleScript.errorMessage] as? String
                    ?? error.description
                failures.append("\(appName): \(message)")
            }
        }

        if failures.isEmpty {
            markPermission(
                .automation,
                event: .checkFinished(
                    granted: true,
                    message: "Automation access is available for Messages, Mail, Finder, and System Events."
                ),
                now: Date()
            )
            permissionNudgeMessage = nil
        } else {
            let message = "Automation still needs attention. Open Privacy & Security > Automation and allow auc or Xcode for the listed apps. \(failures.joined(separator: " "))"
            markPermission(.automation, event: .waiting(message: message), now: Date())
            permissionNudgeMessage = message
            openAutomationSettings()
        }
    }

    func skipOptionalPermissions() {
        let now = Date()
        for kind in [PermissionKind.accessibility, .screenRecording, .automation, .contacts] {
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
        if report.checks.contains(where: { $0.id == "contacts" }) {
            updateFlow(kind: .contacts, checkID: "contacts", from: report, now: now)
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
        taskRuntime = TaskRuntimeService(context: nextContext)
        historyStore = RunHistoryStore(outputRoot: nextContext.outputRoot)
        runHistory = historyStore.load()
        recentContextStore = RecentContextStore()
        for summary in runHistory.reversed() where summary.succeeded {
            recentContextStore.ingest(summary: summary)
        }
        refreshRecentContextPublishedState()
        refreshTaskThreadPublishedState()
        Task { @MainActor [weak self] in
            await self?.refreshTaskRecords()
        }
        doctorReport = nil
        runDoctor()
    }

    private func refreshTaskRecords() async {
        taskRecords = await taskRuntime.loadTasks()
    }

    private func recordsInSameThread(as record: TaskRecord) -> [TaskRecord] {
        guard let taskThreadID = record.taskThreadID else {
            return [record]
        }
        let related = taskRecords.filter { $0.taskThreadID == taskThreadID }
        guard !related.isEmpty else { return [record] }
        return related.sorted {
            ($0.startedAt ?? $0.createdAt) < ($1.startedAt ?? $1.createdAt)
        }
    }

    private func prepareTaskThread(for prompt: String) -> TaskThreadPreparation {
        let preparation = taskThreadStore.prepareRun(
            prompt: prompt,
            activeContextID: currentRunActiveContextID()
        )
        isFollowUpMode = preparation.isFollowUp || taskThreadStore.activeThread?.runIDs.isEmpty == false
        refreshTaskThreadPublishedState()
        return preparation
    }

    private func makeThreadedSummary(task: PreparedTask, events: [TaskEvent]) -> TaskRunSummary {
        let preparation = preparedTaskThreads[task.id]
        return TaskRunSummary.make(
            task: task,
            events: events,
            taskThreadID: preparation?.thread.id,
            parentRunID: preparation?.parentRunID,
            taskTitle: preparation?.thread.title,
            isFollowUp: preparation?.isFollowUp ?? false
        )
    }

    private func rememberCompletedRun(_ summary: TaskRunSummary) {
        rememberRecentContext(from: summary)
        _ = taskThreadStore.append(
            summary: summary,
            activeContextID: recentContextStore.activeItem?.id,
            now: summary.finishedAt
        )
        refreshTaskThreadPublishedState()
    }

    private func rememberRecentContext(from summary: TaskRunSummary) {
        recentContextStore.ingest(summary: summary)
        refreshRecentContextPublishedState()
    }

    private func rememberRecentContext(from event: TaskEvent) {
        guard !event.contextItems.isEmpty else { return }
        for item in event.contextItems {
            recentContextStore.remember(
                item,
                promoteToActive: item.source.localizedCaseInsensitiveContains("opened by auc")
                    || event.stage?.localizedCaseInsensitiveContains("file.open") == true
            )
        }
        refreshRecentContextPublishedState()
    }

    private func rememberContext(from record: TaskRecord) {
        let shouldPromote = record.status == .completed
        for item in record.contextItems {
            recentContextStore.remember(item, promoteToActive: shouldPromote && item.kind.canBecomeActiveContext)
        }
        for artifact in record.artifacts where DisplayArtifactResolver.isUserVisibleArtifact(artifact.path) {
            let item = RecentContextItem(
                id: "artifact:\(artifact.path.path)",
                kind: .artifact,
                label: artifact.label,
                value: artifact.path.path,
                path: artifact.path.path,
                source: record.prompt,
                createdAt: artifact.createdAt,
                confidence: 1.0,
                supportedActions: ["open", "send", "reveal"]
            )
            recentContextStore.remember(item, promoteToActive: shouldPromote)
        }
        refreshRecentContextPublishedState()
    }

    private func currentRunContextItems() -> [RecentContextItem] {
        if let activeThread = taskThreadStore.activeThread {
            let scoped = contextItems(for: activeThread)
            if !scoped.isEmpty {
                return scoped
            }
            let summaryScoped = runHistoryContextItems(for: activeThread)
            if !summaryScoped.isEmpty {
                return summaryScoped
            }
        }
        return recentContextStore.snapshot()
    }

    private func currentRunActiveContextID() -> String? {
        if let activeThread = taskThreadStore.activeThread,
           let activeContextID = activeThread.activeContextID,
           contextItems(for: activeThread).contains(where: { $0.id == activeContextID }) {
            return activeContextID
        }
        return recentContextStore.activeItem?.id
    }

    private func contextItems(for thread: TaskThread, limit: Int = 12) -> [RecentContextItem] {
        let threadRunIDs = Set(thread.runIDs)
        let related = taskRecords
            .filter { record in
                record.taskThreadID == thread.id || threadRunIDs.contains(record.id)
            }
            .sorted {
                ($0.startedAt ?? $0.createdAt) < ($1.startedAt ?? $1.createdAt)
            }
        guard !related.isEmpty else { return [] }

        let activeContextID = thread.activeContextID
        var candidates: [RecentContextItem] = []
        var seen = Set<String>()

        func append(_ item: RecentContextItem) {
            let identity = "\(item.kind.rawValue):\(item.path ?? item.value):\(item.id)"
            guard !seen.contains(identity), candidates.count < limit else { return }
            seen.insert(identity)
            candidates.append(item.withActive(item.id == activeContextID))
        }

        append(threadTranscriptContextItem(for: thread, relatedRecords: related))

        if let activeContextID {
            for record in related.reversed() {
                if let active = record.contextItems.first(where: { $0.id == activeContextID }) {
                    append(active)
                    break
                }
            }
        }

        for record in related.reversed() {
            for item in record.contextItems.reversed() {
                append(item)
            }
            for artifact in record.artifacts.reversed() {
                append(RecentContextItem(
                    id: "artifact:\(artifact.path.path)",
                    kind: .artifact,
                    label: artifact.label,
                    value: artifact.path.path,
                    path: artifact.path.path,
                    source: record.prompt,
                    createdAt: artifact.createdAt,
                    confidence: 1.0,
                    supportedActions: ["open", "send", "reveal"]
                ))
            }
        }

        if !candidates.contains(where: \.isActive),
           let firstActiveIndex = candidates.firstIndex(where: { $0.kind.canBecomeActiveContext }) {
            candidates[firstActiveIndex] = candidates[firstActiveIndex].withActive(true)
        }
        return candidates
    }

    private func threadTranscriptContextItem(for thread: TaskThread, relatedRecords: [TaskRecord]) -> RecentContextItem {
        let transcript = relatedRecords
            .suffix(6)
            .flatMap { record -> [String] in
                let userLine = "User: \(record.prompt)"
                let assistantLine: String? = record.summary
                    ?? record.messages.last(where: { $0.kind == .assistant })?.content
                if let assistantLine, !assistantLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return [userLine, "AUC: \(assistantLine)"]
                }
                return [userLine]
            }
            .joined(separator: "\n")

        return RecentContextItem(
            id: "thread:\(thread.id.uuidString):transcript",
            kind: .queryResult,
            label: "Conversation so far in this task",
            value: transcript,
            source: thread.title,
            createdAt: thread.updatedAt,
            confidence: 1.0,
            supportedActions: ["answer", "followUp"]
        )
    }

    private func runHistoryContextItems(for thread: TaskThread) -> [RecentContextItem] {
        let runIDs = Set(thread.runIDs)
        let related = runHistory
            .filter { summary in
                summary.taskThreadID == thread.id || runIDs.contains(summary.id)
            }
            .sorted { $0.startedAt < $1.startedAt }

        guard !related.isEmpty else { return [] }

        let transcript = related
            .suffix(6)
            .flatMap { summary -> [String] in
                let userLine = "User: \(summary.prompt)"
                if let answer = summary.resultMessage?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !answer.isEmpty {
                    return [userLine, "AUC: \(answer)"]
                }
                return [userLine]
            }
            .joined(separator: "\n")

        let transcriptItem = RecentContextItem(
            id: "thread:\(thread.id.uuidString):summary-transcript",
            kind: .queryResult,
            label: "Conversation so far in this task",
            value: transcript,
            source: thread.title,
            createdAt: thread.updatedAt,
            confidence: 1.0,
            supportedActions: ["answer", "followUp"]
        )

        var items = [transcriptItem]
        var seen = Set(["\(transcriptItem.kind.rawValue):\(transcriptItem.value)"])
        for summary in related.reversed() {
            for item in summary.contextItems.reversed() {
                let identity = "\(item.kind.rawValue):\(item.path ?? item.value)"
                guard seen.insert(identity).inserted else { continue }
                items.append(item.withActive(item.id == thread.activeContextID))
                if items.count >= 12 { return items }
            }
        }
        return items
    }

    private func refreshRecentContextPublishedState() {
        recentContextItems = recentContextStore.snapshot()
        activeContextItem = recentContextStore.activeItem
    }

    private func refreshTaskThreadPublishedState() {
        activeTaskThread = taskThreadStore.activeThread
        activeTaskRuns = taskThreadStore.runs(in: activeTaskThread, from: runHistory)
    }
}

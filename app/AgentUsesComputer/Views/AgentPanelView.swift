import AppKit
import SwiftUI

struct AgentPanelView: View {
    @ObservedObject var model: AgentPanelModel
    let openDetachedWindow: (() -> Void)?
    let quitAction: () -> Void
    private let usesFullSizeTitlebar: Bool
    private let panelWidth: CGFloat = 1080
    private let panelHeight: CGFloat = 720
    @FocusState private var promptFocused: Bool
    @State private var isSetupExpanded = false
    @State private var isShowingInteractionPrototype = false
    @State private var followUpDraft = ""

    init(
        model: AgentPanelModel,
        openDetachedWindow: (() -> Void)? = nil,
        usesFullSizeTitlebar: Bool = false,
        quitAction: @escaping () -> Void = { NSApp.terminate(nil) }
    ) {
        self.model = model
        self.openDetachedWindow = openDetachedWindow
        self.usesFullSizeTitlebar = usesFullSizeTitlebar
        self.quitAction = quitAction
    }

    var body: some View {
        VStack(spacing: 0) {
            windowChrome

            if model.isShowingSettings {
                settingsWorkspace
            } else {
                taskWorkspace
            }
        }
        .frame(width: panelWidth, height: panelHeight)
        .background(DesignTokens.Colors.backgroundSurface.opacity(0.78))
        .font(DesignTokens.Typography.body(12.5))
        .tint(DesignTokens.Colors.primaryLight)
        .onAppear {
            promptFocused = true
            model.runFirstLaunchDoctorIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.recheckPermissionsAfterFocus()
        }
    }

    private var windowChrome: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                AUCChromeCubeMark(size: 18, spinDuration: 40, glowOpacity: 0.14)
                Text("auc")
                    .font(DesignTokens.Typography.body(14, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.n900)
                Text(model.isShowingSettings ? "Settings" : "Tasks")
                    .font(DesignTokens.Typography.body(12, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.n500)
            }

            Spacer()

            if model.isRunning || model.isPreparing {
                Button(action: model.cancelCurrentRun) {
                    Label("Cancel", systemImage: "stop.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(DesignTokens.Colors.error)
            }

            Button(action: model.openOutputsFolder) {
                Image(systemName: "folder")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(DesignTokens.Colors.n600)
            .help("Outputs")

            Button(action: model.runDoctor) {
                Image(systemName: "stethoscope")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(DesignTokens.Colors.n600)
            .disabled(model.isRunningDoctor)
            .help("Doctor")

            Button(action: model.toggleSettings) {
                Image(systemName: model.isShowingSettings ? "list.bullet.rectangle" : "gearshape")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(DesignTokens.Colors.n700)
            .help(model.isShowingSettings ? "Back to tasks" : "Settings")

            Button(action: quitAction) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(DesignTokens.Colors.n500)
            .help("Quit auc")
        }
        .padding(.leading, usesFullSizeTitlebar ? 92 : 18)
        .padding(.trailing, 18)
        .frame(height: 48)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(DesignTokens.Colors.borderSubtle)
                .frame(height: 1)
        }
    }

    private var taskWorkspace: some View {
        HStack(spacing: 0) {
            launcherSurface
                .frame(width: 520)

            Rectangle()
                .fill(DesignTokens.Colors.borderSubtle.opacity(0.55))
                .frame(width: 1)

            taskDetailPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(
            LinearGradient(
                colors: [
                    DesignTokens.Colors.backgroundSurface.opacity(0.82),
                    DesignTokens.Colors.backgroundVoid.opacity(0.92)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var taskDetailPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            detailHeader

            if model.isPreparing {
                AccomplishNoticeView(
                    title: "Preparing",
                    message: "Understanding the task, checking safety, and starting the OpenAI runtime.",
                    systemImage: "hourglass"
                )
            }

            if let errorMessage = model.errorMessage {
                AccomplishNoticeView(
                    title: "Needs attention",
                    message: errorMessage,
                    systemImage: "checkmark",
                    tint: Color(red: 1.0, green: 0.64, blue: 0.16)
                )
            }

            if model.needsAccessibilityRepair {
                AccomplishPermissionCard(
                    nudge: model.permissionNudgeMessage,
                    requestAccessibility: model.requestAccessibilityPermission,
                    openAccessibilitySettings: model.openAccessibilitySettings,
                    openAutomationSettings: model.openAutomationSettings,
                    rerunDoctor: model.runDoctor
                )
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let selectedTask = model.selectedTaskRecord, !model.isPreparing, !model.isRunning {
                        AccomplishCompletedTaskDetail(
                            record: selectedTask,
                            followUpDraft: $followUpDraft,
                            submitFollowUp: submitSelectedTaskFollowUp,
                            reveal: model.reveal
                        )
                    } else if let preparedTask = model.preparedTask {
                        AccomplishPlanCard(task: preparedTask, runAction: runPreparedTask, canRun: model.canRun)
                    } else {
                        AccomplishEmptyTaskView(
                            hasHistory: !model.taskRecords.isEmpty,
                            selectLatest: {
                                if let latest = model.taskRecords.first {
                                    model.openTaskRecord(latest)
                                }
                            }
                        )
                    }

                    if let event = model.pendingConfirmationEvent {
                        SendConfirmationCard(
                            event: event,
                            confirm: model.confirmPendingSend,
                            cancel: model.cancelPendingSend,
                            canConfirm: model.canConfirmPendingSend
                        )
                    }

                    if let extractionPreview = model.extractionPreview {
                        ExtractionPreviewCard(
                            preview: extractionPreview,
                            saveAction: model.saveExtractionPreview,
                            retryAction: model.retryVisualExtractionCapture,
                            reveal: model.reveal,
                            canSave: model.canSaveExtractionPreview
                        )
                    }

                    if let preparedTask = model.preparedTask, !model.events.isEmpty {
                        AccomplishTimelineCard(task: preparedTask, events: model.events)
                    }

                    if let runSummary = model.runSummary {
                        AccomplishProofCard(
                            summary: runSummary,
                            reveal: model.reveal,
                            followUp: { model.startFollowUp(draft: $0) }
                        )
                        AccomplishFollowUpComposer(
                            title: "Continue from this result",
                            placeholder: "Ask the next step...",
                            draft: $followUpDraft,
                            submit: submitSelectedTaskFollowUp
                        )
                    } else if !model.completedArtifacts.isEmpty {
                        AccomplishArtifactsCard(artifacts: model.completedArtifacts, reveal: model.reveal)
                    }

                    compactSetupSurface
                }
                .padding(.bottom, 8)
            }
        }
        .padding(16)
        .background(.ultraThinMaterial.opacity(0.24))
    }

    private var detailHeader: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(detailTitle)
                    .font(DesignTokens.Typography.body(21, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.n900)
                    .lineLimit(2)
                    .minimumScaleFactor(0.86)
                Text(detailSubtitle)
                    .font(DesignTokens.Typography.body(12.5, weight: .medium))
                    .foregroundStyle(DesignTokens.Colors.n500)
                    .lineLimit(2)
            }

            Spacer()

            AccomplishStatusPill(
                title: statusTitle,
                color: statusColor,
                isBusy: model.isPreparing || model.isRunning
            )
        }
    }

    private var detailTitle: String {
        if let preparedTask = model.preparedTask {
            return preparedTask.prompt
        }
        if let selected = model.selectedTaskRecord {
            return selected.displayTitle
        }
        return "Ready for the next task"
    }

    private var detailSubtitle: String {
        if let preparedTask = model.preparedTask {
            return preparedTask.prompt
        }
        if let selected = model.selectedTaskRecord {
            return selected.prompt
        }
        if model.taskRecords.isEmpty {
            return "Search or create a task from the launcher."
        }
        return "Select a recent task, or start a new one from the launcher."
    }

    private var statusTitle: String {
        if model.isPreparing { return "Preparing" }
        if model.isRunning { return "Working" }
        if model.pendingConfirmationEvent != nil { return "Needs attention" }
        if model.runSummary?.succeeded == true { return "Done" }
        if let selected = model.selectedTaskRecord { return selected.status.displayLabel }
        if model.errorMessage != nil { return "Needs attention" }
        return "Ready"
    }

    private var statusColor: Color {
        if model.errorMessage != nil || model.pendingConfirmationEvent != nil {
            return DesignTokens.Colors.warning
        }
        if model.isPreparing || model.isRunning {
            return DesignTokens.Colors.primaryLight
        }
        if model.runSummary?.succeeded == true {
            return DesignTokens.Colors.success
        }
        if let selected = model.selectedTaskRecord {
            return selected.status.statusColor
        }
        return DesignTokens.Colors.n500
    }

    @ViewBuilder
    private var compactSetupSurface: some View {
        if !model.hasDismissedSetup {
            CompactPreflightView(
                report: model.doctorReport,
                isRunningDoctor: model.isRunningDoctor,
                expand: { isSetupExpanded = true },
                rerun: model.runDoctor,
                hide: model.dismissSetup
            )
            .padding(.top, 2)
        } else if let doctorReport = model.doctorReport, doctorReport.hasFailures {
            CompactPreflightView(
                report: doctorReport,
                isRunningDoctor: model.isRunningDoctor,
                expand: { isSetupExpanded = true },
                rerun: model.runDoctor,
                hide: {}
            )
            .padding(.top, 2)
        }
    }

    private var settingsWorkspace: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Settings")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                        Text("OpenAI runtime, permissions, and managed storage.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.50))
                    }
                    Spacer()
                    Button(action: model.toggleSettings) {
                        Label("Back to tasks", systemImage: "list.bullet.rectangle")
                    }
                }

                SettingsPanelView(
                    report: model.doctorReport,
                    permissionFlows: model.corePermissionFlows,
                    permissionNudge: model.permissionNudgeMessage,
                    isRunningDoctor: model.isRunningDoctor,
                    allowedReadRoots: model.allowedReadRoots,
                    outputRoot: model.outputRoot,
                    workspaceRoot: model.workspaceRoot,
                    docConverterDescription: model.docConverterDescription,
                    understandingModeDescription: model.understandingModeDescription,
                    openAIAPIKeyInput: $model.openAIAPIKeyInput,
                    openAIModelInput: $model.openAIModelInput,
                    openAIReasoningEffortInput: $model.openAIReasoningEffortInput,
                    openAIKeyStatusDescription: model.openAIKeyStatusDescription,
                    hasSavedOpenAIAPIKey: model.hasSavedOpenAIAPIKey,
                    isNotchLauncherEnabled: model.isNotchLauncherEnabled,
                    isPrivateNotchOverlayEnabled: model.isPrivateNotchOverlayEnabled,
                    useBottomLauncherFallback: model.useBottomLauncherFallback,
                    notchDisplayMode: model.notchDisplayMode,
                    setNotchLauncherEnabled: model.setNotchLauncherEnabled,
                    setPrivateNotchOverlayEnabled: model.setPrivateNotchOverlayEnabled,
                    setBottomLauncherFallback: model.setBottomLauncherFallback,
                    setNotchDisplayMode: model.setNotchDisplayMode,
                    pasteOpenAIAPIKey: model.pasteOpenAIAPIKeyFromClipboard,
                    saveOpenAISettings: model.saveOpenAISettings,
                    clearOpenAIAPIKey: model.clearOpenAIAPIKey,
                    runDoctor: model.runDoctor,
                    requestAccessibilityPermission: model.requestAccessibilityPermission,
                    openAccessibilitySettings: model.openAccessibilitySettings,
                    requestAutomationPermission: model.requestAutomationPermission,
                    requestScreenRecordingPermission: model.requestScreenRecordingPermission,
                    openScreenRecordingSettings: model.openScreenRecordingSettings,
                    openAutomationSettings: model.openAutomationSettings,
                    requestContactsPermission: model.requestContactsPermission,
                    openContactsSettings: model.openContactsSettings,
                    openFilesAndFoldersSettings: model.openFilesAndFoldersSettings,
                    openOutputs: model.openOutputsFolder,
                    openWorkspace: model.openWorkspaceFolder,
                    addAllowedReadFolder: model.addAllowedReadFolder,
                    removeAllowedReadFolder: model.removeAllowedReadFolder,
                    resetAllowedReadFolders: model.resetAllowedReadFolders,
                    copyPermissionDiagnostics: model.copyPermissionDiagnostics
                )
            }
            .padding(22)
        }
        .background(Color(red: 0.03, green: 0.03, blue: 0.036))
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("auc")
                        .font(DesignTokens.Typography.body(16, weight: .bold))
                        .foregroundStyle(DesignTokens.Colors.n900)
                    if model.isDemoMode {
                        Text("DOCX Mock")
                            .font(DesignTokens.Typography.body(10.5, weight: .semibold))
                            .foregroundStyle(DesignTokens.Colors.primaryLight)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(DesignTokens.Colors.primary.opacity(0.16), in: Capsule())
                    }
                }
                Text("Ask, act, verify, show proof.")
                    .font(DesignTokens.Typography.body(12))
                    .foregroundStyle(DesignTokens.Colors.n600)
            }

            Spacer()

            Button(action: model.reset) {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.borderless)
            .help("Reset")

            Button(action: model.toggleSettings) {
                Image(systemName: model.isShowingSettings ? "gearshape.fill" : "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")

            if let openDetachedWindow {
                Button(action: openDetachedWindow) {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.borderless)
                .help("Open persistent window")
            }

            Button(action: quitAction) {
                Image(systemName: "power")
            }
            .buttonStyle(.borderless)
            .help("Quit auc")
        }
    }

    private func runPreparedTask() {
        openDetachedWindow?()
        model.runPreparedTask()
    }

    private func submitPrompt() {
        openDetachedWindow?()
        model.submitPrompt()
    }

    private func submitLauncherPrompt(_ prompt: String) {
        openDetachedWindow?()
        model.submitLauncherPrompt(prompt)
    }

    private func submitSelectedTaskFollowUp() {
        let draft = followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty else { return }
        model.submitFollowUpFromSelectedTask(draft)
        followUpDraft = ""
    }

    private func submitFollowUpPrompt() {
        guard model.activeContextItem != nil || model.activeTaskThread != nil else {
            model.startFollowUp()
            promptFocused = true
            return
        }
        model.isFollowUpMode = true
        openDetachedWindow?()
        model.submitPrompt()
    }

    private func runAnyway() {
        openDetachedWindow?()
        model.runAnywayWithRiskOverride()
    }

    private var launcherSurface: some View {
        AUCTaskLauncherView(
            searchText: $model.launcherSearch,
            records: model.taskRecords,
            isBusy: model.isPreparing || model.isRunning,
            submitTask: submitLauncherPrompt,
            selectTask: { record in
                followUpDraft = ""
                model.openTaskRecord(record)
            },
            openSettings: model.toggleSettings,
            close: model.reset,
            presentation: .embedded
        )
    }

    private var promptField: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let thread = model.activeTaskThread {
                ActiveTaskPreviewChip(thread: thread) {
                    model.closeActiveTaskThread()
                }
            }

            if (model.isFollowUpMode || model.activeTaskThread != nil), let item = model.activeContextItem {
                ActiveContextPreviewChip(item: item) {
                    model.detachActiveContext()
                }
            }

            HStack(spacing: 8) {
                TextField("Find the 3 largest files in ~/Downloads and zip them", text: $model.prompt)
                    .textFieldStyle(.plain)
                    .font(DesignTokens.Typography.body(14))
                    .foregroundStyle(DesignTokens.Colors.n900)
                    .tint(DesignTokens.Colors.primaryLight)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(DesignTokens.Colors.backgroundElevated.opacity(0.78))
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(
                                promptFocused ? DesignTokens.Colors.primary.opacity(0.85) : DesignTokens.Colors.borderMedium,
                                lineWidth: promptFocused ? 1.5 : 0.75
                            )
                    }
                    .focused($promptFocused)
                    .onSubmit(submitPrompt)
                    .background(
                        CommandReturnMonitor(
                            isEnabled: true,
                            onCommandReturn: submitFollowUpPrompt
                        )
                        .frame(width: 0, height: 0)
                    )

                Button {
                    model.yoloModeEnabled.toggle()
                } label: {
                Label("Fast", systemImage: model.yoloModeEnabled ? "bolt.fill" : "bolt.slash")
                        .labelStyle(.titleAndIcon)
                        .font(DesignTokens.Typography.body(11.5, weight: .semibold))
                        .foregroundStyle(model.yoloModeEnabled ? DesignTokens.Colors.primaryLight : DesignTokens.Colors.n500)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(model.yoloModeEnabled ? DesignTokens.Colors.primary.opacity(0.16) : Color.white.opacity(0.06))
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(
                                    model.yoloModeEnabled ? DesignTokens.Colors.primary.opacity(0.36) : DesignTokens.Colors.borderMedium,
                                    lineWidth: 0.75
                                )
                        }
                }
                .buttonStyle(.plain)
                .fixedSize()
                .help(model.yoloModeEnabled ? "Fast run mode is on" : "Fast run mode is off")

                Button(action: runAnyway) {
                    Text("Run anyway")
                        .font(DesignTokens.Typography.body(11.5, weight: .semibold))
                        .frame(height: 32)
                }
                .disabled(!model.canRunAnyway)
                .buttonStyle(.plain)
                .foregroundStyle(model.canRunAnyway ? DesignTokens.Colors.warning : DesignTokens.Colors.n500)
                .padding(.horizontal, 9)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(DesignTokens.Colors.warning.opacity(model.canRunAnyway ? 0.14 : 0.06))
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(DesignTokens.Colors.warning.opacity(model.canRunAnyway ? 0.34 : 0.12), lineWidth: 0.75)
                }
                .help("Re-plan with the current fast-run setting, then run if the planner can produce validated steps.")

                Button(action: submitPrompt) {
                    Image(systemName: "play.fill")
                        .frame(width: 32, height: 32)
                }
                .disabled(!model.canSubmit)
                .buttonStyle(.plain)
                .foregroundStyle(model.canSubmit ? DesignTokens.Colors.backgroundVoid : DesignTokens.Colors.n500)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(model.canSubmit ? DesignTokens.Colors.primaryLight : DesignTokens.Colors.n300.opacity(0.55))
                )
                .help("Run. The app prepares and checks safety in the background.")
            }
        }
    }

    private var footer: some View {
        HStack {
            Button(action: model.openOutputsFolder) {
                Label("Outputs", systemImage: "folder")
            }
            .buttonStyle(.borderless)

            Button(action: model.runDoctor) {
                Label("Doctor", systemImage: "stethoscope")
            }
            .buttonStyle(.borderless)
            .disabled(model.isRunningDoctor)

            Button(action: model.createDemoData) {
                Label("Demo", systemImage: "sparkles")
            }
            .buttonStyle(.borderless)

            Button {
                withAnimation(DesignTokens.AnimationToken.spring) {
                    isShowingInteractionPrototype.toggle()
                }
            } label: {
                Label("Prototype", systemImage: "wand.and.stars")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(isShowingInteractionPrototype ? DesignTokens.Colors.primaryLight : DesignTokens.Colors.n700)

            Button(action: model.toggleSettings) {
                Label("Settings", systemImage: "gearshape")
            }
            .buttonStyle(.borderless)

            Spacer()

            if model.isRunning || model.isRunningDoctor {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .foregroundStyle(DesignTokens.Colors.n700)
    }
}

private struct AccomplishStatusPill: View {
    let title: String
    let color: Color
    let isBusy: Bool

    var body: some View {
        HStack(spacing: 8) {
            if isBusy {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.75)
            } else {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
            }
            Text(title)
                .font(DesignTokens.Typography.body(11.5, weight: .bold))
        }
        .foregroundStyle(DesignTokens.Colors.n800)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(color.opacity(0.12), in: Capsule())
        .overlay {
            Capsule()
                .stroke(color.opacity(0.30), lineWidth: 0.75)
        }
    }
}

private struct AccomplishNoticeView: View {
    let title: String
    let message: String
    let systemImage: String
    var tint: Color = Color(red: 0.58, green: 0.39, blue: 0.96)

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.14), in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
                Text(message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
        }
        .padding(14)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(tint.opacity(0.20), lineWidth: 1)
        }
    }
}

private struct AccomplishPlanCard: View {
    let task: PreparedTask
    let runAction: () -> Void
    let canRun: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Execution plan", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white.opacity(0.88))
                Spacer()
                Button(action: runAction) {
                    Label("Run", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
                .disabled(!canRun)
                .foregroundStyle(canRun ? .white : .white.opacity(0.35))
                .background(Color(red: 0.50, green: 0.30, blue: 0.94).opacity(canRun ? 1 : 0.25), in: RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(task.stageLabels.enumerated()), id: \.offset) { index, stage in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.74))
                            .frame(width: 22, height: 22)
                            .background(Color.white.opacity(0.10), in: Circle())
                        Text(humanPlanLabel(stage))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.76))
                        Spacer()
                    }
                }
            }

            if !task.safetyWarnings.isEmpty {
                Text(task.safetyWarnings.joined(separator: " "))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.25))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accomplishCard()
    }

    private func humanPlanLabel(_ label: String) -> String {
        switch label {
        case "context_resolveReference":
            return "Use current context"
        case "agent_plan":
            return "Plan route"
        case "agent_execute":
            return "Run action"
        case "agent_verify":
            return "Verify result"
        case "file_count":
            return "Count files"
        case "file_search":
            return "Find files"
        case "file_open":
            return "Open file"
        case "folder_list":
            return "List folder"
        case "web_search":
            return "Search web"
        case "web_download":
            return "Download file"
        case "document_extractText":
            return "Read document"
        case "document_summarize":
            return "Summarize document"
        case "document_queryText":
            return "Answer from document"
        case "message_prepareSend":
            return "Prepare message"
        case "message_sendConfirmed":
            return "Send message"
        case "mail_prepareSend":
            return "Prepare email"
        case "mail_sendConfirmed":
            return "Send email"
        case "shell_plan":
            return "Plan command"
        case "shell_run":
            return "Run command"
        case "applescript_plan":
            return "Plan app action"
        case "applescript_run":
            return "Run app action"
        case "verify_count":
            return "Verify count"
        case "confirm_send":
            return "Confirm send"
        default:
            return fallbackHumanPlanLabel(label)
        }
    }

    private func fallbackHumanPlanLabel(_ label: String) -> String {
        var spaced = label
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: ".", with: " ")

        spaced = spaced.replacingOccurrences(
            of: "([a-z])([A-Z])",
            with: "$1 $2",
            options: .regularExpression
        )

        let words = spaced
            .split(separator: " ")
            .map { word -> String in
                let lowercased = word.lowercased()
                guard let first = lowercased.first else { return "" }
                return first.uppercased() + lowercased.dropFirst()
            }

        return words.joined(separator: " ")
    }
}

private struct AccomplishTimelineCard: View {
    let task: PreparedTask
    let events: [TaskEvent]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Activity", systemImage: "list.bullet.clipboard")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(0.88))

            ForEach(events.suffix(8)) { event in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol(for: event.kind))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(color(for: event.kind))
                        .frame(width: 24, height: 24)
                        .background(color(for: event.kind).opacity(0.13), in: Circle())

                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.message)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(4)
                        if let stage = event.stage {
                            Text(stage)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.36))
                        }
                    }

                    Spacer()

                    Text("\(Int(event.progress * 100))%")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.36))
                }
            }
        }
        .accomplishCard()
    }

    private func symbol(for kind: TaskEventKind) -> String {
        switch kind {
        case .started: "play.circle.fill"
        case .stageChanged, .log, .progress, .contextUpdated: "terminal"
        case .verificationPassed, .completed: "checkmark.circle.fill"
        case .verificationFailed: "xmark.octagon.fill"
        case .confirmationRequired: "exclamationmark.triangle.fill"
        case .answer: "text.bubble.fill"
        case .cancelled: "stop.circle.fill"
        }
    }

    private func color(for kind: TaskEventKind) -> Color {
        switch kind {
        case .completed, .verificationPassed:
            Color(red: 0.12, green: 0.82, blue: 0.42)
        case .verificationFailed, .cancelled:
            Color(red: 0.94, green: 0.26, blue: 0.32)
        case .confirmationRequired:
            Color(red: 1.0, green: 0.72, blue: 0.25)
        default:
            Color(red: 0.58, green: 0.39, blue: 0.96)
        }
    }
}

private struct AccomplishProofCard: View {
    let summary: TaskRunSummary
    let reveal: (URL) -> Void
    let followUp: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                Image(systemName: summary.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(summary.succeeded ? Color(red: 0.12, green: 0.82, blue: 0.42) : Color(red: 0.94, green: 0.26, blue: 0.32))

                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.succeeded ? "Completed with proof" : "Task failed")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                    Text(summary.resultMessage ?? summary.verifierMessage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.58))
                        .lineLimit(3)
                }

                Spacer()

                Text(String(format: "%.1fs", summary.elapsedSeconds))
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white.opacity(0.72))
            }

            if !summary.primaryArtifactPaths.isEmpty {
                AccomplishArtifactsCard(artifacts: summary.primaryArtifactPaths, reveal: reveal)
                    .padding(.top, 2)
            }

            Button {
                followUp("")
            } label: {
                Label("Ask follow-up", systemImage: "arrow.turn.down.right")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color(red: 0.72, green: 0.58, blue: 1.0))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Color(red: 0.50, green: 0.30, blue: 0.94).opacity(0.18), in: RoundedRectangle(cornerRadius: 9))
        }
        .accomplishCard()
    }
}

private struct AccomplishArtifactsCard: View {
    let artifacts: [URL]
    let reveal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Artifacts", systemImage: "doc.text")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(0.88))

            ForEach(artifacts, id: \.path) { artifact in
                HStack(spacing: 10) {
                    Image(systemName: "doc")
                        .foregroundStyle(.white.opacity(0.54))
                    Text(artifact.lastPathComponent)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                    Spacer()
                    Button(action: { reveal(artifact) }) {
                        Image(systemName: "arrow.up.forward.square")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.white.opacity(0.56))
                }
                .padding(10)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .accomplishCard()
    }
}

private struct AccomplishEmptyTaskView: View {
    let hasHistory: Bool
    let selectLatest: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "command")
                    .font(DesignTokens.Typography.body(18, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.primaryLight)
                    .frame(width: 34, height: 34)
                    .background(DesignTokens.Colors.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Ready for the next task")
                        .font(DesignTokens.Typography.body(16, weight: .bold))
                        .foregroundStyle(DesignTokens.Colors.n900)
                    Text(hasHistory ? "Choose a task on the left to resume with its proof, or search and start fresh." : "Type in the launcher and press Return to start.")
                        .font(DesignTokens.Typography.body(12.5, weight: .medium))
                        .foregroundStyle(DesignTokens.Colors.n600)
                        .lineLimit(2)
                }

                Spacer()
            }

            if hasHistory {
                Button(action: selectLatest) {
                    Label("Open latest", systemImage: "clock.arrow.circlepath")
                        .font(DesignTokens.Typography.body(12.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.primaryLight)
                .background(DesignTokens.Colors.primary.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(DesignTokens.Colors.primary.opacity(0.24), lineWidth: 0.75)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial.opacity(0.42), in: RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
    }
}

private struct AccomplishCompletedTaskDetail: View {
    let record: TaskRecord
    @Binding var followUpDraft: String
    let submitFollowUp: () -> Void
    let reveal: (URL) -> Void

    private var assistantMessage: String? {
        record.messages.last(where: { $0.kind == .assistant })?.content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: record.status == .completed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(record.status.statusColor)

                VStack(alignment: .leading, spacing: 3) {
                    Text(record.status == .completed ? "Completed" : record.status.displayLabel)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white.opacity(0.92))
                    Text(record.verifierMessage ?? record.errorMessage ?? "Loaded from task history.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.54))
                        .lineLimit(3)
                }

                Spacer()
            }

            if let assistantMessage {
                Text(assistantMessage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.76))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
            }

            if !record.artifacts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Files")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.74))
                    ForEach(record.artifacts) { artifact in
                        HStack(spacing: 10) {
                            Image(systemName: "doc")
                                .foregroundStyle(.white.opacity(0.50))
                            Text(artifact.label)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.80))
                                .lineLimit(1)
                            Spacer()
                            Button(action: { reveal(artifact.path) }) {
                                Image(systemName: "arrow.up.forward.square")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.white.opacity(0.58))
                        }
                        .padding(10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            AccomplishFollowUpComposer(
                title: record.status == .completed ? "Continue from this task" : "Try again with context",
                placeholder: "Ask the next step...",
                draft: $followUpDraft,
                submit: submitFollowUp
            )
        }
        .accomplishCard()
    }
}

private struct AccomplishFollowUpComposer: View {
    let title: String
    let placeholder: String
    @Binding var draft: String
    let submit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white.opacity(0.72))

            HStack(spacing: 10) {
                TextField(placeholder, text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.90))
                    .tint(Color(red: 0.58, green: 0.39, blue: 0.96))
                    .lineLimit(1...4)
                    .onSubmit(submit)

                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .foregroundStyle(.white)
                .background(Color(red: 0.50, green: 0.30, blue: 0.94), in: Circle())
            }
            .padding(10)
            .background(Color.black.opacity(0.20), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            }
        }
    }
}

private struct AccomplishPermissionCard: View {
    let nudge: String?
    let requestAccessibility: () -> Void
    let openAccessibilitySettings: () -> Void
    let openAutomationSettings: () -> Void
    let rerunDoctor: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AccomplishNoticeView(
                title: "Permission needed",
                message: nudge ?? "Computer Use permission may be required for app control.",
                systemImage: "hand.raised.fill",
                tint: Color(red: 1.0, green: 0.64, blue: 0.16)
            )

            HStack(spacing: 8) {
                Button("Enable") { requestAccessibility() }
                Button("Accessibility") { openAccessibilitySettings() }
                Button("Automation") { openAutomationSettings() }
                Button("Recheck") { rerunDoctor() }
            }
            .controlSize(.small)
        }
        .accomplishCard()
    }
}

private extension TaskRecordStatus {
    var displayLabel: String {
        switch self {
        case .queued: "Queued"
        case .running: "Working"
        case .waitingPermission: "Needs attention"
        case .completed: "Done"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }

    var statusColor: Color {
        switch self {
        case .completed:
            Color(red: 0.12, green: 0.82, blue: 0.42)
        case .running, .queued, .waitingPermission:
            Color(red: 1.0, green: 0.72, blue: 0.25)
        case .failed, .cancelled:
            Color(red: 0.94, green: 0.26, blue: 0.32)
        }
    }
}

private extension View {
    func accomplishCard() -> some View {
        self
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            }
    }
}

private struct PermissionRepairCard: View {
    let nudge: String?
    let requestAccessibility: () -> Void
    let openAccessibilitySettings: () -> Void
    let openAutomationSettings: () -> Void
    let rerunDoctor: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Permission needed for Spotify search", systemImage: "hand.raised.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.orange)

            Text("Spotify can be opened with AppleScript, but searching by typing into the app requires Computer Use permission through macOS Accessibility. Click Enable Computer Use, approve the prompt, then re-check when you return.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let nudge {
                Text(nudge)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                Button(action: requestAccessibility) {
                    Label("Enable Computer Use", systemImage: "cursorarrow.click")
                }
                Button(action: openAccessibilitySettings) {
                    Label("Accessibility", systemImage: "figure.walk")
                }
                Button(action: openAutomationSettings) {
                    Label("Automation", systemImage: "applescript")
                }
                Button(action: rerunDoctor) {
                    Label("Recheck", systemImage: "arrow.clockwise")
                }
            }
            .controlSize(.small)
        }
        .padding(12)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(.orange.opacity(0.24))
        }
    }
}

struct PermissionFlowListView: View {
    let flows: [PermissionFlowItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(flows) { flow in
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: symbol(for: flow.state, fallback: flow.systemImage))
                        .foregroundStyle(color(for: flow.state))
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(flow.title)
                                .font(.caption.weight(.semibold))
                            Text(flow.state.rawValue.camelSplit.capitalized)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(color(for: flow.state))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(color(for: flow.state).opacity(0.12), in: Capsule())
                            if flow.isOptional {
                                Text("Optional")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(flow.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func symbol(for state: PermissionFlowState, fallback: String) -> String {
        switch state {
        case .checking:
            "circle.dashed"
        case .ready:
            fallback
        case .requesting:
            "arrow.up.forward.app"
        case .waiting:
            "hourglass"
        case .nudging:
            "exclamationmark.triangle.fill"
        case .granted:
            "checkmark.circle.fill"
        case .failed:
            "xmark.octagon.fill"
        case .optionalSkipped:
            "minus.circle"
        }
    }

    private func color(for state: PermissionFlowState) -> Color {
        switch state {
        case .checking, .requesting, .waiting:
            .blue
        case .ready, .nudging:
            .orange
        case .granted:
            .green
        case .failed:
            .red
        case .optionalSkipped:
            .secondary
        }
    }
}

private struct SettingsPanelView: View {
    let report: DoctorReport?
    let permissionFlows: [PermissionFlowItem]
    let permissionNudge: String?
    let isRunningDoctor: Bool
    let allowedReadRoots: [URL]
    let outputRoot: URL
    let workspaceRoot: URL
    let docConverterDescription: String
    let understandingModeDescription: String
    @Binding var openAIAPIKeyInput: String
    @Binding var openAIModelInput: String
    @Binding var openAIReasoningEffortInput: String
    let openAIKeyStatusDescription: String
    let hasSavedOpenAIAPIKey: Bool
    let isNotchLauncherEnabled: Bool
    let isPrivateNotchOverlayEnabled: Bool
    let useBottomLauncherFallback: Bool
    let notchDisplayMode: AUCNotchDisplayMode
    let setNotchLauncherEnabled: (Bool) -> Void
    let setPrivateNotchOverlayEnabled: (Bool) -> Void
    let setBottomLauncherFallback: (Bool) -> Void
    let setNotchDisplayMode: (AUCNotchDisplayMode) -> Void
    let pasteOpenAIAPIKey: () -> Void
    let saveOpenAISettings: () -> Void
    let clearOpenAIAPIKey: () -> Void
    let runDoctor: () -> Void
    let requestAccessibilityPermission: () -> Void
    let openAccessibilitySettings: () -> Void
    let requestAutomationPermission: () -> Void
    let requestScreenRecordingPermission: () -> Void
    let openScreenRecordingSettings: () -> Void
    let openAutomationSettings: () -> Void
    let requestContactsPermission: () -> Void
    let openContactsSettings: () -> Void
    let openFilesAndFoldersSettings: () -> Void
    let openOutputs: () -> Void
    let openWorkspace: () -> Void
    let addAllowedReadFolder: () -> Void
    let removeAllowedReadFolder: (URL) -> Void
    let resetAllowedReadFolders: () -> Void
    let copyPermissionDiagnostics: () -> Void

    private var notchLauncherBinding: Binding<Bool> {
        Binding(get: { isNotchLauncherEnabled }, set: setNotchLauncherEnabled)
    }

    private var privateOverlayBinding: Binding<Bool> {
        Binding(get: { isPrivateNotchOverlayEnabled }, set: setPrivateNotchOverlayEnabled)
    }

    private var bottomFallbackBinding: Binding<Bool> {
        Binding(get: { useBottomLauncherFallback }, set: setBottomLauncherFallback)
    }

    private var notchDisplayBinding: Binding<AUCNotchDisplayMode> {
        Binding(get: { notchDisplayMode }, set: setNotchDisplayMode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Settings", systemImage: "gearshape")
                    .font(.headline)
                Spacer()
                Button(action: runDoctor) {
                    Label(isRunningDoctor ? "Checking" : "Recheck", systemImage: "arrow.clockwise")
                }
                .disabled(isRunningDoctor)
                .controlSize(.small)
            }

            SettingsSection(title: "Core Setup", systemImage: "lock.shield") {
                QuickBarShortcutCard()

                PermissionFlowListView(flows: permissionFlows)

                if let permissionNudge {
                    Text(permissionNudge)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let report {
                    Label(report.summary, systemImage: report.hasFailures ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(report.hasFailures ? .orange : report.hasWarnings ? .orange : .green)

                    ForEach(priorityPermissionChecks(in: report)) { check in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: symbol(for: check.status))
                                .foregroundStyle(color(for: check.status))
                                .frame(width: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(check.name)
                                    .font(.caption.weight(.semibold))
                                Text(check.message)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Run Doctor to check current permission state.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 7) {
                    Button("Files/Folders") { openFilesAndFoldersSettings() }
                    Button("Contacts") { requestContactsPermission() }
                    Button("Automation") { requestAutomationPermission() }
                    Button("Run Doctor") { runDoctor() }
                        .disabled(isRunningDoctor)
                    Button("Copy Diagnostics") { copyPermissionDiagnostics() }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }

            SettingsSection(title: "Launcher Surface", systemImage: "macwindow.and.cursorarrow") {
                Toggle("Show loading notch", isOn: notchLauncherBinding)
                    .font(.caption.weight(.semibold))

                Toggle("Use private overlay mode", isOn: privateOverlayBinding)
                    .font(.caption.weight(.semibold))
                    .disabled(!isNotchLauncherEnabled)

                Picker("Display", selection: notchDisplayBinding) {
                    ForEach(AUCNotchDisplayMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!isNotchLauncherEnabled)

                Toggle("Use bottom launcher fallback", isOn: bottomFallbackBinding)
                    .font(.caption.weight(.semibold))

                Text("AUC now lives in the notch by default. Private overlay mode is adapted from Boring Notch and can be disabled if a macOS update changes overlay behavior.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SettingsSection(title: "Advanced Capabilities", systemImage: "sparkles") {
                Text("Enable these for broader Mac actions: app control, UI clicking/typing, screen observation, and recipient lookup. Risky actions still require exact in-app confirmation.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 7) {
                    Button("Enable App Control") { requestAutomationPermission() }
                    Button("Enable Contacts") { requestContactsPermission() }
                    Button("Enable Computer Use") { requestAccessibilityPermission() }
                    Button("Accessibility") { openAccessibilitySettings() }
                    Button("Automation") { openAutomationSettings() }
                    Button("Contacts Settings") { openContactsSettings() }
                    Button("Enable Screen Recording") { requestScreenRecordingPermission() }
                    Button("Screen Recording") { openScreenRecordingSettings() }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }

            SettingsSection(title: "OpenAI Runtime", systemImage: "brain.head.profile") {
                HStack(alignment: .center, spacing: 8) {
                    SettingsInfoRow(title: "OpenAI key", value: openAIKeyStatusDescription)
                    Spacer()
                    Button("Clear") { clearOpenAIAPIKey() }
                        .disabled(!hasSavedOpenAIAPIKey)
                }

                HStack(spacing: 8) {
                    SecureField("OpenAI API key", text: $openAIAPIKeyInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button(action: pasteOpenAIAPIKey) {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                }

                HStack(spacing: 8) {
                    Text("Model")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(PlannerCredentialStore.defaultModel, text: $openAIModelInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                }

                HStack(spacing: 8) {
                    Text("Reasoning")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField(PlannerCredentialStore.defaultReasoningEffort, text: $openAIReasoningEffortInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button(action: saveOpenAISettings) {
                        Label("Save", systemImage: "checkmark")
                    }
                    .disabled(openAIAPIKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasSavedOpenAIAPIKey)
                }

                Text("Broad launcher tasks use the OpenAI Responses API. Web searches can return sources, and download requests are saved under managed Outputs when a direct file URL is found.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SettingsSection(title: "Safety Whitelist", systemImage: "checklist.checked") {
                Text("Readable input folders for file workflows. The agent still writes only to managed Outputs or task workspaces.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(allowedReadRoots, id: \.path) { root in
                        HStack(alignment: .center, spacing: 8) {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                            Text(displayPath(root))
                                .font(.caption)
                                .lineLimit(2)
                                .textSelection(.enabled)
                            Spacer()
                            Button(action: { removeAllowedReadFolder(root) }) {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Remove from allowed input folders")
                        }
                        .padding(7)
                        .background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                    }
                }

                HStack(spacing: 8) {
                    Button(action: addAllowedReadFolder) {
                        Label("Add Folder", systemImage: "plus")
                    }
                    Button(action: resetAllowedReadFolders) {
                        Label("Defaults", systemImage: "arrow.counterclockwise")
                    }
                    Spacer()
                }
                .controlSize(.small)
            }

            SettingsSection(title: "Managed Storage", systemImage: "externaldrive") {
                StoragePathRow(title: "Outputs", url: outputRoot, open: openOutputs)
                StoragePathRow(title: "Workspace", url: workspaceRoot, open: openWorkspace)
            }

            SettingsSection(title: "Core Converter", systemImage: "doc.richtext") {
                SettingsInfoRow(title: "DOCX converter", value: docConverterDescription)
            }

            SettingsSection(title: "Advanced Connectors", systemImage: "point.3.connected.trianglepath.dotted") {
                SettingsInfoRow(title: "Screenshot understanding", value: understandingModeDescription)
            }
        }
    }

    private func priorityPermissionChecks(in report: DoctorReport) -> [DoctorCheck] {
        let ids = [
            "output-folder",
            "readable-whitelist",
            "zip",
            "unzip",
            "network",
            "doc-converter"
        ]
        return ids.compactMap { id in
            report.checks.first { $0.id == id }
        }
    }

    private func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~/" + String(path.dropFirst(home.count + 1))
        }
        return path
    }

    private func symbol(for status: DoctorCheckStatus) -> String {
        switch status {
        case .passed:
            "checkmark.circle.fill"
        case .warning:
            "exclamationmark.triangle.fill"
        case .failed:
            "xmark.octagon.fill"
        }
    }

    private func color(for status: DoctorCheckStatus) -> Color {
        switch status {
        case .passed:
            .green
        case .warning:
            .orange
        case .failed:
            .red
        }
    }
}

private struct SettingsSection<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
            content
        }
        .padding(12)
        .background(DesignTokens.Colors.backgroundElevated.opacity(0.72), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.borderSubtle)
        }
    }
}

private struct StoragePathRow: View {
    let title: String
    let url: URL
    let open: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(url.path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            Spacer()
            Button(action: open) {
                Label("Open", systemImage: "arrow.up.forward.square")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct SettingsInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption.weight(.semibold))
            Text(value)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

private struct SetupPermissionsView: View {
    let report: DoctorReport?
    let permissionFlows: [PermissionFlowItem]
    let permissionNudge: String?
    let isRunningDoctor: Bool
    let isDemoMode: Bool
    let runDoctor: () -> Void
    let createDemoData: () -> Void
    let openOutputs: () -> Void
    let requestAccessibilityPermission: () -> Void
    let openAccessibilitySettings: () -> Void
    let requestScreenRecordingPermission: () -> Void
    let openScreenRecordingSettings: () -> Void
    let openAutomationSettings: () -> Void
    let openFilesAndFoldersSettings: () -> Void
    let skipOptionalPermissions: () -> Void
    let dismiss: () -> Void
    let collapse: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checklist.checked")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(DesignTokens.Colors.primaryLight)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Core Setup")
                        .font(.subheadline.weight(.semibold))
                    Text("Run the assignment preflight once: outputs, folder whitelist, zip/unzip, Hacker News network, and DOCX conversion mode.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            if let report {
                SetupChecklist(report: report)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(isRunningDoctor ? "Running preflight..." : "Preflight has not run yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            QuickBarShortcutCard()

            PermissionFlowListView(flows: permissionFlows)

            if let permissionNudge {
                Text(permissionNudge)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Core shortcuts")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                    Button("Files") { openFilesAndFoldersSettings() }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }

            HStack(spacing: 10) {
                Button(action: runDoctor) {
                    Label("Rerun", systemImage: "stethoscope")
                }
                .disabled(isRunningDoctor)

                if let collapse {
                    Button(action: collapse) {
                        Label("Minimize", systemImage: "chevron.up")
                    }
                }

                Button(action: createDemoData) {
                    Label("Demo Data", systemImage: "sparkles")
                }

                Button(action: openOutputs) {
                    Label("Outputs", systemImage: "folder")
                }

                Spacer()

                Button(action: dismiss) {
                    Label("Continue", systemImage: "checkmark")
                }
                .buttonStyle(.borderedProminent)
            }
            .font(.caption)

            Text(isDemoMode ? "DOCX conversion is using the documented mock converter. This is allowed for the assignment when LibreOffice is unavailable." : "DOCX conversion will use LibreOffice. Spotify, Screen Recording, and Computer Use are optional advanced features.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(12)
        .background(DesignTokens.Colors.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.primary.opacity(0.20))
        }
    }
}

private struct CompactPreflightView: View {
    let report: DoctorReport?
    let isRunningDoctor: Bool
    let expand: () -> Void
    let rerun: () -> Void
    let hide: () -> Void

    private var statusSymbol: String {
        if isRunningDoctor { return "arrow.triangle.2.circlepath" }
        guard let report else { return "stethoscope" }
        if report.hasFailures { return "exclamationmark.triangle.fill" }
        if report.hasWarnings { return "exclamationmark.circle.fill" }
        return "checkmark.circle.fill"
    }

    private var statusColor: Color {
        if isRunningDoctor { return .secondary }
        guard let report else { return .secondary }
        if report.hasFailures { return .red }
        if report.hasWarnings { return .orange }
        return .green
    }

    private var message: String {
        if isRunningDoctor { return "Checking setup..." }
        return report?.summary ?? "Setup has not been checked yet."
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: statusSymbol)
                .foregroundStyle(statusColor)
                .font(.caption.weight(.semibold))
            VStack(alignment: .leading, spacing: 2) {
                Text("Preflight")
                    .font(.caption.weight(.semibold))
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: expand) {
                Label("Details", systemImage: "chevron.down")
            }
            .buttonStyle(.borderless)

            Button(action: rerun) {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(isRunningDoctor)
            .help("Recheck setup")

            Button(action: hide) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Hide preflight")
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(DesignTokens.Colors.n50.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.n300.opacity(0.35))
        }
    }
}

private struct QuickBarShortcutCard: View {
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "keyboard")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignTokens.Colors.primaryLight)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 4) {
                Text("Quick command bar")
                    .font(.caption.weight(.semibold))

                Text("Press Control+Space anytime to type a command without opening the full panel.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("If another app owns that shortcut, use the menu-bar sparkle icon for the full panel.")
                    .font(.caption2)
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            HStack(spacing: 5) {
                Keycap("Control")
                Text("+")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DesignTokens.Colors.n600)
                Keycap("Space")
            }
        }
        .padding(10)
        .background(DesignTokens.Colors.backgroundElevated.opacity(0.76), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.primary.opacity(0.24))
        }
    }
}

private struct Keycap: View {
    let label: String

    init(_ label: String) {
        self.label = label
    }

    var body: some View {
        Text(label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(DesignTokens.Colors.n800)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(DesignTokens.Colors.n200.opacity(0.88), in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(DesignTokens.Colors.borderMedium)
            }
    }
}

private struct SetupChecklist: View {
    let report: DoctorReport

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(report.summary, systemImage: report.hasFailures ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(report.hasFailures ? .orange : .green)
                Spacer()
            }

            ForEach(report.checks) { check in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: symbol(for: check.status))
                        .foregroundStyle(color(for: check.status))
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(check.name)
                            .font(.caption.weight(.semibold))
                        Text(check.message)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func symbol(for status: DoctorCheckStatus) -> String {
        switch status {
        case .passed:
            "checkmark.circle.fill"
        case .warning:
            "exclamationmark.triangle.fill"
        case .failed:
            "xmark.octagon.fill"
        }
    }

    private func color(for status: DoctorCheckStatus) -> Color {
        switch status {
        case .passed:
            .green
        case .warning:
            .orange
        case .failed:
            .red
        }
    }
}

private struct IntentPlanCard: View {
    let task: PreparedTask
    let runAction: () -> Void
    let clarifyAction: (ClarificationOption) -> Void
    let canRun: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Ready to Run", systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let intent = task.intentAnalysis {
                    ConfidenceBadge(intent: intent)
                }
                Button(action: runAction) {
                    Label("Run", systemImage: "play.fill")
                }
                .disabled(!canRun)
                .help("Run this prepared plan")
            }

            if let intent = task.intentAnalysis {
                SummaryLine(title: "Understood", value: intent.normalizedIntent)

                if let request = task.clarificationRequest {
                    SummaryLine(title: "Needs", value: request.title)
                    Text(request.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !request.reason.isEmpty {
                        Text(request.reason)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ClarificationChips(request: request, apply: clarifyAction)
                } else if !intent.missingSlots.isEmpty {
                    SummarySection(title: "Needs", items: intent.missingSlots.map(humanMissingSlotLabel))
                }

                if !intent.reasons.isEmpty {
                    SummarySection(title: "Why", items: intent.reasons)
                }
            }

            if let plan = task.executionPlan {
                SummaryLine(title: "Plan", value: plan.summary)
                if !plan.steps.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Steps")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Array(plan.steps.enumerated()), id: \.element.id) { index, step in
                            HStack(alignment: .top, spacing: 8) {
                                Text("\(index + 1)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(step.title)
                                        .font(.caption.weight(.semibold))
                                    Text(step.actionID)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            SummarySection(title: "Inputs", items: task.inputSummary)
            SummarySection(title: "Will do", items: task.dryRunSummary)

            if !task.safetyWarnings.isEmpty {
                SummarySection(title: "Safety", items: task.safetyWarnings)
            }

            if task.outputPaths.isEmpty {
                Text("No files will be written.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Outputs")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(task.outputPaths, id: \.path) { output in
                    Text(output.path)
                        .font(.caption)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(12)
        .background(DesignTokens.Colors.backgroundElevated.opacity(0.72), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.borderSubtle)
        }
    }

    private func humanMissingSlotLabel(_ slot: String) -> String {
        switch slot {
        case "trackQuery":
            return "a song name"
        case "folderPath", "folder", "path":
            return "a folder"
        case "count":
            return "how many items"
        case "app":
            return "an app"
        case "Computer Use permission":
            return "Computer Use permission"
        default:
            return slot.replacingOccurrences(
                of: "([a-z0-9])([A-Z])",
                with: "$1 $2",
                options: .regularExpression
            ).lowercased()
        }
    }
}

private struct ConfidenceBadge: View {
    let intent: IntentAnalysis

    var body: some View {
        Text("\(intent.confidenceBand.rawValue.capitalized) \(Int(intent.confidence * 100))%")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
            .help("Planner confidence")
    }

    private var color: Color {
        switch intent.confidenceBand {
        case .high:
            .green
        case .medium:
            .orange
        case .low:
            .red
        }
    }
}

private struct ClarificationChips: View {
    let request: ClarificationRequest
    let apply: (ClarificationOption) -> Void

    var body: some View {
        if !request.options.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text(request.freeformAllowed ? "Choose one or edit the prompt" : "Choose one")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(request.options) { option in
                        Button {
                            apply(option)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(option.label)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    if option.isRecommended {
                                        Text("Recommended")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(DesignTokens.Colors.warning)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(DesignTokens.Colors.warning.opacity(0.12)))
                                    }
                                }
                                if !option.detail.isEmpty {
                                    Text(shortPath(option.detail))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(DesignTokens.Colors.backgroundSurface.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                        .overlay {
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(DesignTokens.Colors.borderSubtle)
                        }
                        .help(option.detail.isEmpty ? option.label : option.detail)
                    }
                }
            }
        }
    }

    private func shortPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if path == home {
            return "~"
        }
        if path.hasPrefix(home + "/") {
            return "~/" + String(path.dropFirst(home.count + 1))
        }
        return path
    }
}

private struct SummarySection: View {
    let title: String
    let items: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(items, id: \.self) { item in
                Text("• \(item)")
                    .font(.caption)
                    .lineLimit(3)
                    .textSelection(.enabled)
            }
        }
    }
}

private struct EventTimelineView: View {
    let task: PreparedTask
    let events: [TaskEvent]

    var body: some View {
        let stageStates = TaskStageState.states(labels: task.stageLabels, events: events)
        let statusByStage = Dictionary(uniqueKeysWithValues: stageStates.map { ($0.label.lowercased(), $0.status) })

        VStack(alignment: .leading, spacing: 8) {
            Text("Task steps")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(stageStates) { stage in
                HStack(spacing: 8) {
                    Image(systemName: symbol(for: stage.status))
                        .foregroundStyle(color(for: stage.status))
                        .frame(width: 16)
                    Text(stage.label)
                        .font(.caption)
                    Spacer()
                    Text(stage.status.rawValue.capitalized)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            Text("Run details")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(events) { event in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: eventSymbol(for: event, statusByStage: statusByStage))
                        .foregroundStyle(eventColor(for: event, statusByStage: statusByStage))
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.message)
                            .font(.caption)
                        if let stage = event.stage {
                            Text(stage)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text("\(Int(event.progress * 100))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func symbol(for status: TaskStageStatus) -> String {
        switch status {
        case .pending:
            "circle"
        case .running:
            "circle.dashed"
        case .passed:
            "checkmark.circle.fill"
        case .failed:
            "xmark.octagon.fill"
        }
    }

    private func color(for status: TaskStageStatus) -> Color {
        switch status {
        case .pending:
            .secondary
        case .running:
            .blue
        case .passed:
            .green
        case .failed:
            .red
        }
    }

    private func eventSymbol(for event: TaskEvent, statusByStage: [String: TaskStageStatus]) -> String {
        if let status = status(for: event, statusByStage: statusByStage) {
            return symbol(for: status)
        }

        return symbol(for: event.kind)
    }

    private func eventColor(for event: TaskEvent, statusByStage: [String: TaskStageStatus]) -> Color {
        if let status = status(for: event, statusByStage: statusByStage) {
            return color(for: status)
        }

        return color(for: event.kind)
    }

    private func status(for event: TaskEvent, statusByStage: [String: TaskStageStatus]) -> TaskStageStatus? {
        switch event.kind {
        case .stageChanged, .progress, .log, .answer, .contextUpdated:
            guard let stage = event.stage else { return nil }
            return statusByStage[stage.lowercased()]
        default:
            return nil
        }
    }

    private func symbol(for kind: TaskEventKind) -> String {
        switch kind {
        case .started:
            "play.circle"
        case .stageChanged:
            "circle.dashed"
        case .log:
            "text.bubble"
        case .progress:
            "arrow.triangle.2.circlepath"
        case .answer:
            "text.quote"
        case .verificationPassed:
            "checkmark.seal.fill"
        case .verificationFailed:
            "xmark.octagon.fill"
        case .confirmationRequired:
            "hand.raised.fill"
        case .contextUpdated:
            "link.badge.plus"
        case .cancelled:
            "stop.circle.fill"
        case .completed:
            "flag.checkered"
        }
    }

    private func color(for kind: TaskEventKind) -> Color {
        switch kind {
        case .answer, .verificationPassed, .completed:
            .green
        case .verificationFailed:
            .red
        case .confirmationRequired:
            .orange
        case .contextUpdated:
            .purple
        case .cancelled:
            .orange
        default:
            .secondary
        }
    }
}

private struct SendConfirmationCard: View {
    let event: TaskEvent
    let confirm: () -> Void
    let cancel: () -> Void
    let canConfirm: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(DesignTokens.Colors.warning)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ready to send")
                        .font(DesignTokens.Typography.body(15, weight: .bold))
                        .foregroundStyle(DesignTokens.Colors.n900)
                    Text(event.message)
                        .font(DesignTokens.Typography.body(12.5))
                        .foregroundStyle(DesignTokens.Colors.n700)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !event.artifactPaths.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Attachment")
                        .font(DesignTokens.Typography.body(11, weight: .semibold))
                        .foregroundStyle(DesignTokens.Colors.n500)
                    ForEach(event.artifactPaths.prefix(3), id: \.path) { url in
                        Label(url.lastPathComponent, systemImage: "paperclip")
                            .font(DesignTokens.Typography.body(12))
                            .foregroundStyle(DesignTokens.Colors.n700)
                            .lineLimit(1)
                    }
                }
            }

            HStack(spacing: 8) {
                Button(action: confirm) {
                    Label("Send", systemImage: "paperplane.fill")
                        .font(DesignTokens.Typography.body(12.5, weight: .semibold))
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
                .disabled(!canConfirm)
                .foregroundStyle(canConfirm ? DesignTokens.Colors.n50 : DesignTokens.Colors.n500)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(canConfirm ? DesignTokens.Colors.warning.opacity(0.85) : Color.white.opacity(0.06))
                )

                Button(action: cancel) {
                    Text("Cancel")
                        .font(DesignTokens.Typography.body(12.5, weight: .semibold))
                        .frame(height: 30)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.n700)
                .padding(.horizontal, 10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
            }
        }
        .padding(14)
        .background(DesignTokens.Colors.warning.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.warning.opacity(0.30), lineWidth: 0.75)
        }
    }
}

private struct ArtifactListView: View {
    let artifacts: [URL]
    let reveal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Saved Files")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(artifacts, id: \.path) { artifact in
                HStack {
                    Text(artifact.lastPathComponent)
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button(action: { reveal(artifact) }) {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                    .help("Reveal saved file in Finder")
                }
            }
        }
    }
}

private struct ExtractionPreviewCard: View {
    let preview: ExtractionPreview
    let saveAction: () -> Void
    let retryAction: () -> Void
    let reveal: (URL) -> Void
    let canSave: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("CSV Preview", systemImage: "tablecells")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(preview.rows.count)/\(preview.requestedCount) rows")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(preview.rows.count < preview.requestedCount ? .orange : .green)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background((preview.rows.count < preview.requestedCount ? Color.orange : Color.green).opacity(0.12), in: Capsule())
                Button(action: saveAction) {
                    Label(preview.saveRecommendation == .needsReview ? "Save Anyway" : "Save CSV", systemImage: "square.and.arrow.down")
                }
                .disabled(!canSave || preview.rows.isEmpty)
            }

            if let understanding = preview.understandingResult {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Label(saveLabel(for: understanding.saveRecommendation), systemImage: saveSymbol(for: understanding.saveRecommendation))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(saveColor(for: understanding.saveRecommendation))
                        Spacer()
                        Text("OCR \(Int(understanding.ocrConfidence * 100))%")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("Meaning \(Int(understanding.semanticConfidence * 100))%")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(understanding.semanticConfidence < 0.70 ? .orange : .secondary)
                    }

                    if let retry = understanding.recommendedRetryAction, !retry.isEmpty {
                        Text(retry)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !understanding.rejectedOCR.isEmpty {
                        SummarySection(title: "Rejected OCR", items: Array(understanding.rejectedOCR.prefix(4)))
                    }
                }
                .padding(10)
                .background(saveColor(for: understanding.saveRecommendation).opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            if !preview.warnings.isEmpty {
                SummarySection(title: "Warnings", items: preview.warnings)
            }

            if preview.saveRecommendation != .safeToSave {
                HStack(spacing: 8) {
                    Button(action: retryAction) {
                        Label("Retry Capture", systemImage: "arrow.clockwise")
                    }
                    Button(action: retryAction) {
                        Label("Retry After Scroll", systemImage: "arrow.up.and.down")
                    }
                    Button(action: {}) {
                        Label("Select Region", systemImage: "selection.pin.in.out")
                    }
                    .disabled(true)
                    .help("Manual region selection is reserved for the next UI pass.")
                }
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(preview.rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(row.index)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18, alignment: .leading)
                            Text(row.title)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            Text("\(Int(row.confidence * 100))%")
                                .font(.caption2)
                                .foregroundStyle(row.confidence < 0.55 ? .orange : .secondary)
                        }
                        HStack(spacing: 6) {
                            Text(row.artists.isEmpty ? "Unknown artist" : row.artists)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            if !row.albumOrSource.isEmpty {
                                Text("•")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(row.albumOrSource)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Text(row.rawOCR)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .textSelection(.enabled)
                    }
                    .padding(8)
                    .background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }
            }

            SummaryLine(title: "Proposed CSV", value: preview.proposedOutputPath.path)
            HStack {
                SummaryLine(title: "Screenshot proof", value: preview.sourceScreenshotPath.path)
                Spacer()
                Button(action: { reveal(preview.sourceScreenshotPath) }) {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Reveal screenshot")
            }
        }
        .padding(12)
        .background(DesignTokens.Colors.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.primary.opacity(0.18))
        }
    }

    private func saveLabel(for recommendation: VisualSaveRecommendation) -> String {
        switch recommendation {
        case .safeToSave:
            "Looks like liked songs"
        case .needsReview:
            "Needs review"
        case .blocked:
            "Blocked"
        }
    }

    private func saveSymbol(for recommendation: VisualSaveRecommendation) -> String {
        switch recommendation {
        case .safeToSave:
            "checkmark.seal.fill"
        case .needsReview:
            "exclamationmark.triangle.fill"
        case .blocked:
            "xmark.octagon.fill"
        }
    }

    private func saveColor(for recommendation: VisualSaveRecommendation) -> Color {
        switch recommendation {
        case .safeToSave:
            .green
        case .needsReview:
            .orange
        case .blocked:
            .red
        }
    }
}

private struct TruthCardView: View {
    let summary: TaskRunSummary
    let reveal: (URL) -> Void
    let followUp: (String) -> Void

    var body: some View {
        let outputs = summary.primaryArtifactPaths
        let sources = summary.sourceArtifactPaths
        let supporting = summary.supportingArtifactPaths

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: statusSymbol)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(statusColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.title3.weight(.semibold))
                    if let resultMessage = summary.resultMessage {
                        Text(resultMessage)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    } else {
                        Text(summary.verifierMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "%.1fs", summary.elapsedSeconds))
                        .font(.title3.weight(.semibold))
                    Text(outputSummaryLabel(outputs.count))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            FollowUpActionRow(
                summary: summary,
                reveal: reveal,
                followUp: followUp
            )

            if summary.resultMessage != nil {
                DisclosureGroup("Proof") {
                    Text(summary.verifierMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(.top, 6)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            SummaryLine(title: "Prompt", value: summary.prompt)
            SummarySection(title: "Inputs", items: summary.inputs)

            if let errorMessage = summary.errorMessage {
                SummarySection(title: "Error", items: [errorMessage])
            }

            if !outputs.isEmpty {
                Text("Saved File")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(outputs, id: \.path) { artifact in
                    ArtifactProofRow(url: artifact, title: artifact.lastPathComponent, icon: "doc", reveal: reveal)
                }
            } else if summary.resultMessage == nil {
                Label("No files written", systemImage: "hand.raised")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !sources.isEmpty {
                DisclosureGroup("Source") {
                    VStack(spacing: 8) {
                        ForEach(sources, id: \.path) { source in
                            ArtifactProofRow(url: source, title: source.lastPathComponent, icon: "doc.text", reveal: reveal)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }

            if !supporting.isEmpty {
                DisclosureGroup("Details") {
                    VStack(spacing: 8) {
                        ForEach(supporting, id: \.path) { artifact in
                            ArtifactProofRow(url: artifact, title: artifact.lastPathComponent, icon: "doc.badge.gearshape", reveal: reveal)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(statusColor.opacity(summary.succeeded ? 0.10 : 0.06), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(statusColor.opacity(summary.succeeded ? 0.35 : 0.30))
        }
    }

    private var statusTitle: String {
        switch summary.verificationStatus {
        case .passed:
            if isOpenResult {
                return "Opened"
            }
            return summary.primaryArtifactPaths.isEmpty ? "Completed" : "Completed with file saved"
        case .cancelled:
            return "Cancelled"
        case .failed, .notRun:
            return "Needs Attention"
        }
    }

    private var statusSymbol: String {
        switch summary.verificationStatus {
        case .passed:
            "checkmark.seal.fill"
        case .cancelled:
            "stop.circle.fill"
        case .failed, .notRun:
            "xmark.octagon.fill"
        }
    }

    private var statusColor: Color {
        switch summary.verificationStatus {
        case .passed:
            .green
        case .cancelled:
            .orange
        case .failed, .notRun:
            .red
        }
    }

    private func outputSummaryLabel(_ count: Int) -> String {
        if count == 0, summary.resultMessage != nil { return "answer" }
        if count == 0 { return "no saved file" }
        if count == 1 { return "1 saved file" }
        return "\(count) saved files"
    }

    private var isOpenResult: Bool {
        guard summary.verificationStatus == .passed, summary.primaryArtifactPaths.isEmpty else {
            return false
        }
        if summary.contextItems.contains(where: { $0.source.localizedCaseInsensitiveContains("opened by auc") }) {
            return true
        }
        let prompt = summary.prompt.lowercased()
        return ["open", "show", "reveal"].contains { prompt.contains($0) }
    }
}

private struct FollowUpActionRow: View {
    let summary: TaskRunSummary
    let reveal: (URL) -> Void
    let followUp: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                actionButton(title: "Ask follow-up", icon: "arrow.turn.down.right") {
                    followUp("")
                }

                if let artifact = summary.primaryArtifactPaths.first {
                    actionButton(title: "Reveal", icon: "magnifyingglass") {
                        reveal(artifact)
                    }
                    actionButton(title: "Send...", icon: "paperplane") {
                        followUp("send it")
                    }
                }

                if hasRecordsContext {
                    actionButton(title: "Save CSV", icon: "tablecells") {
                        followUp("save those transactions as CSV")
                    }
                }

                if hasDocumentContext {
                    actionButton(title: "Summarize", icon: "doc.text.magnifyingglass") {
                        followUp("summarize this file")
                    }
                    actionButton(title: "Extract records", icon: "list.bullet.rectangle") {
                        followUp("extract records from this file")
                    }
                }
            }
        }
    }

    private var hasRecordsContext: Bool {
        summary.contextItems.contains { $0.kind == .records || $0.kind == .queryResult }
    }

    private var hasDocumentContext: Bool {
        summary.contextItems.contains { $0.kind == .file || $0.kind == .extractedText }
            || !summary.sourceArtifactPaths.isEmpty
    }

    @ViewBuilder
    private func actionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
        .foregroundStyle(DesignTokens.Colors.primaryLight)
        .background(DesignTokens.Colors.primary.opacity(0.10), in: Capsule())
        .overlay {
            Capsule()
                .stroke(DesignTokens.Colors.primary.opacity(0.24), lineWidth: 0.5)
        }
    }
}

private struct CurrentTaskCard: View {
    let thread: TaskThread
    let runs: [TaskRunSummary]
    let close: () -> Void
    let followUp: (String) -> Void
    let reveal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("Current Task", systemImage: "checklist")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .textCase(.uppercase)
                Spacer()
                Button(action: close) {
                    Label("New task", systemImage: "xmark")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.n600)
                .help("Close this task and start fresh")
            }

            Text(thread.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DesignTokens.Colors.n900)
                .lineLimit(2)

            if let answer = thread.lastAnswer {
                Text(answer)
                    .font(.caption)
                    .foregroundStyle(DesignTokens.Colors.n700)
                    .lineLimit(3)
                    .textSelection(.enabled)
            } else if runs.isEmpty {
                Text("This task is ready for its first run.")
                    .font(.caption)
                    .foregroundStyle(DesignTokens.Colors.n600)
            }

            HStack(spacing: 8) {
                taskAction("Ask follow-up", icon: "arrow.turn.down.right") {
                    followUp("")
                }
                if thread.primaryArtifact != nil {
                    taskAction("Send it", icon: "paperplane") {
                        followUp("send it")
                    }
                }
                if runs.contains(where: { $0.contextItems.contains { $0.kind == .records || $0.kind == .queryResult } }) {
                    taskAction("Save CSV", icon: "tablecells") {
                        followUp("save those transactions as CSV")
                    }
                }
            }

            if let artifact = thread.primaryArtifact {
                Button(action: { reveal(artifact) }) {
                    HStack(spacing: 8) {
                        Image(systemName: "doc")
                        Text(artifact.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text("Reveal")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DesignTokens.Colors.primaryLight)
                    }
                    .font(.caption)
                    .padding(8)
                    .background(DesignTokens.Colors.backgroundElevated.opacity(0.72), in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }

            if !runs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(runs.suffix(3)) { run in
                        HStack(spacing: 7) {
                            Image(systemName: run.succeeded ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundStyle(run.succeeded ? .green : .orange)
                            Text(run.prompt)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Text(run.isFollowUp ? "follow-up" : "start")
                                .foregroundStyle(DesignTokens.Colors.n500)
                        }
                        .font(.caption2)
                    }
                }
            }
        }
        .padding(12)
        .background(DesignTokens.Colors.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(DesignTokens.Colors.primary.opacity(0.22), lineWidth: 0.75)
        }
    }

    private func taskAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .foregroundStyle(DesignTokens.Colors.primaryLight)
        .background(DesignTokens.Colors.primary.opacity(0.11), in: Capsule())
    }
}

private struct ArtifactProofRow: View {
    let url: URL
    let title: String
    let icon: String
    let reveal: (URL) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text(url.deletingLastPathComponent().path)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            Spacer()
            Button(action: { reveal(url) }) {
                Label("Reveal", systemImage: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Reveal in Finder")
        }
        .padding(8)
        .background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct DoctorReportView: View {
    let report: DoctorReport
    let permissionFlows: [PermissionFlowItem]
    let permissionNudge: String?
    let isRunningDoctor: Bool
    let runDoctor: () -> Void
    let requestAccessibilityPermission: () -> Void
    let openAccessibilitySettings: () -> Void
    let requestScreenRecordingPermission: () -> Void
    let openScreenRecordingSettings: () -> Void
    let openAutomationSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(report.summary, systemImage: report.hasFailures ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(report.hasFailures ? .orange : .green)
                Spacer()
            }

            PermissionFlowListView(flows: permissionFlows)

            if let permissionNudge {
                Text(permissionNudge)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(report.checks) { check in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: symbol(for: check.status))
                        .foregroundStyle(color(for: check.status))
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(check.name)
                            .font(.caption.weight(.semibold))
                        Text(check.message)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }

            if report.hasWarnings || report.hasFailures {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                    Button(action: runDoctor) {
                        Label("Recheck", systemImage: "arrow.clockwise")
                    }
                    .disabled(isRunningDoctor)
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }
        }
        .padding(12)
        .background(DesignTokens.Colors.backgroundElevated.opacity(0.72), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.borderSubtle)
        }
    }

    private func symbol(for status: DoctorCheckStatus) -> String {
        switch status {
        case .passed:
            "checkmark.circle.fill"
        case .warning:
            "exclamationmark.triangle.fill"
        case .failed:
            "xmark.octagon.fill"
        }
    }

    private func color(for status: DoctorCheckStatus) -> Color {
        switch status {
        case .passed:
            .green
        case .warning:
            .orange
        case .failed:
            .red
        }
    }
}

private extension String {
    var camelSplit: String {
        replacingOccurrences(
            of: #"([a-z])([A-Z])"#,
            with: "$1 $2",
            options: .regularExpression
        )
    }
}

private struct DemoDataView: View {
    let dataSet: DemoDataSet
    let usePrompt: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Demo data ready", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))

            Text(dataSet.root.path)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)

            DemoPromptButton(title: "Largest files", prompt: dataSet.largestFilesPrompt, usePrompt: usePrompt)
            DemoPromptButton(title: "DOCX mock", prompt: dataSet.docxPrompt, usePrompt: usePrompt)
            DemoPromptButton(title: "Hacker News", prompt: dataSet.hackerNewsPrompt, usePrompt: usePrompt)
        }
        .padding(12)
        .background(DesignTokens.Colors.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.primary.opacity(0.20))
        }
    }
}

private struct DemoPromptButton: View {
    let title: String
    let prompt: String
    let usePrompt: (String) -> Void

    var body: some View {
        Button(action: { usePrompt(prompt) }) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                Spacer()
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
        }
        .buttonStyle(.borderless)
        .help(prompt)
    }
}

private struct RecentContextStripView: View {
    let items: [RecentContextItem]
    private var visibleItems: [RecentContextItem] {
        Array(items.prefix(8))
    }

    var body: some View {
        content
        .padding(10)
        .background(DesignTokens.Colors.backgroundElevated.opacity(0.72), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(DesignTokens.Colors.borderSubtle)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            chips
        }
    }

    private var header: some View {
        Label("Recent Context", systemImage: "link")
            .font(.caption.weight(.semibold))
            .foregroundStyle(DesignTokens.Colors.n400)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(visibleItems) { item in
                    RecentContextChipView(item: item)
                }
            }
        }
    }
}

private struct ActiveTaskPreviewChip: View {
    let thread: TaskThread
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checklist")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(DesignTokens.Colors.primaryLight)
            Text("Working on \(thread.title)")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.plain)
            .help("Close this task and start fresh")
        }
        .foregroundStyle(DesignTokens.Colors.n700)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(DesignTokens.Colors.backgroundElevated.opacity(0.80), in: Capsule())
        .overlay {
            Capsule()
                .stroke(DesignTokens.Colors.primary.opacity(0.25), lineWidth: 0.75)
        }
        .help(thread.title)
    }
}

private struct ActiveContextPreviewChip: View {
    let item: RecentContextItem
    let onDetach: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName(for: item.kind))
                .font(.caption2.weight(.semibold))
            Text("Using \(displayLabel(for: item))")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Button(action: onDetach) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.plain)
            .help("Detach follow-up context")
        }
        .foregroundStyle(DesignTokens.Colors.n700)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(DesignTokens.Colors.primary.opacity(0.10), in: Capsule())
        .overlay {
            Capsule()
                .stroke(DesignTokens.Colors.primary.opacity(0.25), lineWidth: 0.75)
        }
        .help(item.value)
    }

    private func displayLabel(for item: RecentContextItem) -> String {
        switch item.kind {
        case .queryResult:
            return "latest answer"
        case .records:
            return "selected records"
        case .extractedText:
            return "document text"
        default:
            return item.label
        }
    }

    private func iconName(for kind: RecentContextKind) -> String {
        switch kind {
        case .file, .extractedText:
            return "doc.text"
        case .folder:
            return "folder"
        case .queryResult, .records:
            return "tablecells"
        case .artifact:
            return "doc.badge.gearshape"
        case .recipient:
            return "person.crop.circle"
        case .browserObservation:
            return "safari"
        }
    }
}

private struct RecentContextChipView: View {
    let item: RecentContextItem

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName(for: item.kind))
                .font(.caption2.weight(.semibold))
            Text(item.label)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(DesignTokens.Colors.n900)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(DesignTokens.Colors.n100, in: Capsule())
        .help(item.value)
    }

    private func iconName(for kind: RecentContextKind) -> String {
        switch kind {
        case .file, .extractedText:
            return "doc.text"
        case .folder:
            return "folder"
        case .queryResult, .records:
            return "tablecells"
        case .artifact:
            return "doc.badge.gearshape"
        case .recipient:
            return "person.crop.circle"
        case .browserObservation:
            return "safari"
        }
    }
}

private enum LauncherPrototypeStage: Int, CaseIterable {
    case idle
    case resolvingLatestFile
    case openedFile
    case followUpPrompt
    case readingTransactions
    case groupingVendors
    case done
    case csvSaved
    case sendConfirm
    case sent

    var next: LauncherPrototypeStage {
        let stages = Self.allCases
        guard let index = stages.firstIndex(of: self), index < stages.count - 1 else {
            return .idle
        }
        return stages[index + 1]
    }
}

private struct LauncherInteractionPrototypeView: View {
    @State private var stage: LauncherPrototypeStage = .idle

    private let sourceFile = "northstar_rho_style_sample_bank_statement.pdf"
    private let csvFile = "northstar_highest_vendor_transactions.csv"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            launcherSurface
            controls
        }
        .padding(12)
        .background(DesignTokens.Colors.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(DesignTokens.Colors.primary.opacity(0.18))
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Label("Interaction prototype", systemImage: "wand.and.stars")
                .font(.caption.weight(.semibold))
                .foregroundStyle(DesignTokens.Colors.primaryLight)
            Spacer()
            Text("UI only")
                .font(DesignTokens.Typography.mono(10.5))
                .foregroundStyle(DesignTokens.Colors.n500)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(DesignTokens.Colors.n100, in: Capsule())
        }
    }

    private var launcherSurface: some View {
        VStack(alignment: .leading, spacing: 0) {
            launcherHeader
                .padding(.horizontal, 16)
                .padding(.top, 15)
                .padding(.bottom, 10)

            inputRow
                .padding(.horizontal, 12)
                .padding(.bottom, 12)

            if stage != .idle {
                Divider()
                    .background(DesignTokens.Colors.borderSubtle)
                stageBody
                    .padding(14)
                    .transition(.opacity.combined(with: .offset(y: -3)))
            }
        }
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.92))
                RoundedRectangle(cornerRadius: 22)
                    .fill(.ultraThinMaterial)
                    .opacity(0.24)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(borderColor, lineWidth: 0.7)
        }
        .shadow(color: DesignTokens.Colors.primary.opacity(stage == .idle ? 0.12 : 0.22), radius: 18, y: 10)
        .animation(DesignTokens.AnimationToken.barMorph, value: stage)
    }

    private var launcherHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("auc")
                    .font(DesignTokens.Typography.body(15, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.n900)
                Text("Ask, act, verify.")
                    .font(DesignTokens.Typography.body(11.5))
                    .foregroundStyle(DesignTokens.Colors.n500)
            }

            Spacer()

            if hasActiveContext {
                HStack(spacing: 5) {
                    Image(systemName: "doc.text")
                    Text("Using latest PDF")
                }
                .font(DesignTokens.Typography.body(10.5, weight: .medium))
                .foregroundStyle(DesignTokens.Colors.success)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(DesignTokens.Colors.success.opacity(0.10), in: Capsule())
            }
        }
    }

    private var inputRow: some View {
        HStack(spacing: 9) {
            Image(systemName: inputIconName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(inputIconColor)
                .frame(width: 18)

            Text(promptText)
                .font(DesignTokens.Typography.body(14.5))
                .foregroundStyle(stage == .idle ? DesignTokens.Colors.n500 : DesignTokens.Colors.n900)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: stage == .idle ? "return" : "play.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(stage == .idle ? DesignTokens.Colors.n500 : DesignTokens.Colors.backgroundVoid)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(stage == .idle ? DesignTokens.Colors.n200 : DesignTokens.Colors.primaryLight)
                )
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(DesignTokens.Colors.backgroundSurface.opacity(0.82), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(DesignTokens.Colors.primary.opacity(stage == .idle ? 0.16 : 0.48), lineWidth: 0.8)
        }
    }

    @ViewBuilder
    private var stageBody: some View {
        switch stage {
        case .idle:
            EmptyView()
        case .resolvingLatestFile:
            compactStatus(
                icon: "magnifyingglass",
                title: "Latest file found",
                detail: "\(sourceFile)\nDownloads • modified 2 min ago",
                accent: DesignTokens.Colors.primaryLight
            )
        case .openedFile:
            compactStatus(
                icon: "checkmark.circle.fill",
                title: "Opened",
                detail: "\(sourceFile)\nThis file is now active context.",
                accent: DesignTokens.Colors.success
            )
        case .followUpPrompt:
            contextCard(
                title: "Follow-up understood",
                detail: "Using \(sourceFile) without asking for the path again."
            )
        case .readingTransactions:
            progressLine("Reading transactions...")
        case .groupingVendors:
            progressLine("Grouping vendors...")
        case .done:
            proofCard
        case .csvSaved:
            savedCard
        case .sendConfirm:
            sendConfirmationCard
        case .sent:
            compactStatus(
                icon: "paperplane.fill",
                title: "Sent",
                detail: "\(csvFile)\nto Kinjal Shah",
                accent: DesignTokens.Colors.success
            )
        }
    }

    private var proofCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(DesignTokens.Colors.success)
                Text("Done")
                    .font(DesignTokens.Typography.body(15, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.n900)
                Spacer()
                Text("3.2s")
                    .font(DesignTokens.Typography.mono(10.5))
                    .foregroundStyle(DesignTokens.Colors.n500)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Highest vendor: RHO CARD SERVICES")
                    .font(DesignTokens.Typography.body(16, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.n900)
                Text("17 transactions")
                    .font(DesignTokens.Typography.body(13, weight: .medium))
                    .foregroundStyle(DesignTokens.Colors.n700)
                Text("Source: pages 2-4")
                    .font(DesignTokens.Typography.body(12))
                    .foregroundStyle(DesignTokens.Colors.n500)
            }

            proofTrail

            HStack(spacing: 8) {
                prototypeButton("Save CSV", systemImage: "square.and.arrow.down") {
                    advance(to: .csvSaved)
                }
                prototypeButton("Send...", systemImage: "paperplane") {
                    advance(to: .sendConfirm)
                }
            }
        }
        .padding(12)
        .background(DesignTokens.Colors.success.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(DesignTokens.Colors.success.opacity(0.26))
        }
    }

    private var proofTrail: some View {
        HStack(spacing: 6) {
            proofPill("Readable PDF")
            proofPill("Read transactions")
            proofPill("Answered")
        }
    }

    private var savedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            compactStatus(
                icon: "checkmark.circle.fill",
                title: "CSV saved",
                detail: "\(csvFile)\n17 rows from the previous answer",
                accent: DesignTokens.Colors.success
            )

            prototypeButton("Send CSV to Kinjal...", systemImage: "paperplane") {
                advance(to: .sendConfirm)
            }
        }
    }

    private var sendConfirmationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(DesignTokens.Colors.warning)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Send CSV to Kinjal?")
                        .font(DesignTokens.Typography.body(15, weight: .bold))
                        .foregroundStyle(DesignTokens.Colors.n900)
                    Text("\(csvFile)\nVia iMessage • Kinjal Shah")
                        .font(DesignTokens.Typography.body(12))
                        .foregroundStyle(DesignTokens.Colors.n600)
                        .lineLimit(2)
                }
            }

            HStack(spacing: 8) {
                prototypeButton("Send", systemImage: "paperplane.fill") {
                    advance(to: .sent)
                }
                prototypeButton("Edit", systemImage: "pencil") {}
                prototypeButton("Cancel", systemImage: "xmark") {
                    advance(to: .done)
                }
            }
        }
        .padding(12)
        .background(DesignTokens.Colors.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .stroke(DesignTokens.Colors.warning.opacity(0.28))
        }
    }

    private var controls: some View {
        HStack {
            Text(stageLabel)
                .font(DesignTokens.Typography.mono(10.5))
                .foregroundStyle(DesignTokens.Colors.n500)

            Spacer()

            Button("Reset") {
                advance(to: .idle)
            }
            .buttonStyle(.borderless)

            Button(stage == .sent ? "Replay" : "Next") {
                advance(to: stage.next)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .font(.caption)
    }

    private func compactStatus(icon: String, title: String, detail: String, accent: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(DesignTokens.Typography.body(14, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.n900)
                Text(detail)
                    .font(DesignTokens.Typography.body(12))
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
    }

    private func contextCard(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "link")
                    .foregroundStyle(DesignTokens.Colors.success)
                Text(title)
                    .font(DesignTokens.Typography.body(14, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.n900)
            }
            Text(detail)
                .font(DesignTokens.Typography.body(12.5))
                .foregroundStyle(DesignTokens.Colors.n600)
        }
        .padding(11)
        .background(DesignTokens.Colors.success.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .stroke(DesignTokens.Colors.success.opacity(0.18))
        }
    }

    private func progressLine(_ label: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(DesignTokens.Colors.primary.opacity(0.18))
                    .frame(width: 18, height: 18)
                Circle()
                    .fill(DesignTokens.Colors.primaryLight)
                    .frame(width: 7, height: 7)
            }

            Text(label)
                .font(DesignTokens.Typography.body(13.5, weight: .medium))
                .foregroundStyle(DesignTokens.Colors.n800)

            Spacer()
        }
        .padding(11)
        .background(DesignTokens.Colors.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9))
    }

    private func proofPill(_ label: String) -> some View {
        Text(label)
            .font(DesignTokens.Typography.body(10.5, weight: .medium))
            .foregroundStyle(DesignTokens.Colors.success)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(DesignTokens.Colors.success.opacity(0.10), in: Capsule())
    }

    private func prototypeButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(DesignTokens.Typography.body(11.5, weight: .semibold))
                .padding(.horizontal, 10)
                .frame(height: 30)
        }
        .buttonStyle(.plain)
        .foregroundStyle(DesignTokens.Colors.n900)
        .background(DesignTokens.Colors.n100, in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.borderSubtle)
        }
    }

    private func advance(to nextStage: LauncherPrototypeStage) {
        withAnimation(DesignTokens.AnimationToken.barMorph) {
            stage = nextStage
        }
    }

    private var promptText: String {
        switch stage {
        case .idle:
            return "Ask anything..."
        case .resolvingLatestFile, .openedFile:
            return "open the latest file in Downloads"
        case .followUpPrompt, .readingTransactions, .groupingVendors, .done:
            return "get the highest vendor"
        case .csvSaved:
            return "save those transactions as CSV"
        case .sendConfirm, .sent:
            return "send it to Kinjal"
        }
    }

    private var stageLabel: String {
        switch stage {
        case .idle:
            return "1 / 10 idle"
        case .resolvingLatestFile:
            return "2 / 10 resolve"
        case .openedFile:
            return "3 / 10 context"
        case .followUpPrompt:
            return "4 / 10 follow-up"
        case .readingTransactions:
            return "5 / 10 reading"
        case .groupingVendors:
            return "6 / 10 grouping"
        case .done:
            return "7 / 10 proof"
        case .csvSaved:
            return "8 / 10 artifact"
        case .sendConfirm:
            return "9 / 10 confirm"
        case .sent:
            return "10 / 10 sent"
        }
    }

    private var hasActiveContext: Bool {
        switch stage {
        case .idle, .resolvingLatestFile:
            return false
        default:
            return true
        }
    }

    private var inputIconName: String {
        stage == .idle ? "magnifyingglass" : "sparkle.magnifyingglass"
    }

    private var inputIconColor: Color {
        stage == .idle ? DesignTokens.Colors.n500 : DesignTokens.Colors.primaryLight
    }

    private var borderColor: Color {
        switch stage {
        case .done, .csvSaved, .sent:
            return DesignTokens.Colors.success.opacity(0.32)
        case .sendConfirm:
            return DesignTokens.Colors.warning.opacity(0.32)
        default:
            return DesignTokens.Colors.borderMedium
        }
    }
}

private struct RunHistoryView: View {
    let history: [TaskRunSummary]
    let reveal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let latest = history.first {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Last Run")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DesignTokens.Colors.n500)
                        .textCase(.uppercase)

                    LastRunProofRow(summary: latest, reveal: reveal)
                }
            }

            let recent = Array(history.dropFirst().prefix(2))
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DesignTokens.Colors.n500)
                        .textCase(.uppercase)

                    ForEach(recent) { summary in
                        CompactRunRow(summary: summary, reveal: reveal)
                    }
                }
            }
        }
    }
}

private struct LastRunProofRow: View {
    let summary: TaskRunSummary
    let reveal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: iconName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(iconColor)
                    .frame(width: 16, height: 16)

                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.prompt.isEmpty ? summary.recipeName : summary.prompt)
                        .font(.caption.weight(.semibold))
                        .lineLimit(2)
                    Text(metaText)
                        .font(.caption2)
                        .foregroundStyle(DesignTokens.Colors.n500)
                        .lineLimit(1)
                }

                Spacer()

                Text(String(format: "%.1fs", summary.elapsedSeconds))
                    .font(DesignTokens.Typography.mono(10.5))
                    .foregroundStyle(DesignTokens.Colors.n500)
            }

            Text(summary.verifierMessage)
                .font(.caption2)
                .foregroundStyle(DesignTokens.Colors.n700)
                .fixedSize(horizontal: false, vertical: true)

            if let artifact = summary.primaryArtifactPaths.first {
                Button(action: { reveal(artifact) }) {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text.magnifyingglass")
                        Text(artifact.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text("Reveal")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DesignTokens.Colors.primaryLight)
                    }
                    .font(.caption2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(DesignTokens.Colors.n100, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("Reveal saved file")
            }
        }
        .padding(10)
        .background(DesignTokens.Colors.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(DesignTokens.Colors.primary.opacity(0.20))
        }
    }

    private var iconName: String {
        switch summary.verificationStatus {
        case .passed: return "checkmark.circle.fill"
        case .cancelled: return "stop.circle.fill"
        case .failed: return "xmark.octagon.fill"
        case .notRun: return "questionmark.circle.fill"
        }
    }

    private var iconColor: Color {
        switch summary.verificationStatus {
        case .passed: return DesignTokens.Colors.success
        case .cancelled: return DesignTokens.Colors.warning
        case .failed: return DesignTokens.Colors.error
        case .notRun: return DesignTokens.Colors.n500
        }
    }

    private var metaText: String {
        let artifactCount = summary.primaryArtifactPaths.count
        let artifactText: String
        if artifactCount == 0 {
            artifactText = "no saved file"
        } else if artifactCount == 1 {
            artifactText = "1 saved file"
        } else {
            artifactText = "\(artifactCount) saved files"
        }
        return "\(statusText) · \(artifactText)"
    }

    private var statusText: String {
        switch summary.verificationStatus {
        case .passed: return "Completed"
        case .cancelled: return "Cancelled"
        case .failed, .notRun: return "Needs attention"
        }
    }
}

private struct CompactRunRow: View {
    let summary: TaskRunSummary
    let reveal: (URL) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: summary.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(summary.succeeded ? DesignTokens.Colors.success : DesignTokens.Colors.error)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.prompt.isEmpty ? (summary.planTitle ?? "Completed run") : summary.prompt)
                    .font(.caption)
                    .lineLimit(1)
                Text(summary.verifierMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let artifact = summary.primaryArtifactPaths.first {
                Button(action: { reveal(artifact) }) {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Reveal saved file")
            }
        }
    }
}

private struct SummaryLine: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption)
                .lineLimit(3)
                .textSelection(.enabled)
        }
    }
}

private struct StatusBanner: View {
    let message: String

    private var isClarification: Bool {
        message.localizedCaseInsensitiveContains("need a folder")
            || message.localizedCaseInsensitiveContains("try:")
            || message.localizedCaseInsensitiveContains("include a readable folder")
    }

    var body: some View {
        Label(message, systemImage: isClarification ? "questionmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(isClarification ? .orange : .red)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((isClarification ? Color.orange : Color.red).opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

import AppKit
import SwiftUI

struct AgentPanelView: View {
    @ObservedObject var model: AgentPanelModel
    let openDetachedWindow: (() -> Void)?
    let quitAction: () -> Void
    @FocusState private var promptFocused: Bool
    @State private var isSetupExpanded = false

    init(
        model: AgentPanelModel,
        openDetachedWindow: (() -> Void)? = nil,
        quitAction: @escaping () -> Void = { NSApp.terminate(nil) }
    ) {
        self.model = model
        self.openDetachedWindow = openDetachedWindow
        self.quitAction = quitAction
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                promptField

                if model.isPreparing {
                    ProgressView("Understanding, checking safety, and preparing to run...")
                        .controlSize(.small)
                }

                if let errorMessage = model.errorMessage {
                    StatusBanner(message: errorMessage)
                }

                if model.needsAccessibilityRepair {
                    PermissionRepairCard(
                        nudge: model.permissionNudgeMessage,
                        requestAccessibility: model.requestAccessibilityPermission,
                        openAccessibilitySettings: model.openAccessibilitySettings,
                        openAutomationSettings: model.openAutomationSettings,
                        rerunDoctor: model.runDoctor
                    )
                }

                if model.isShowingSettings {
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
                        runDoctor: model.runDoctor,
                        requestAccessibilityPermission: model.requestAccessibilityPermission,
                        openAccessibilitySettings: model.openAccessibilitySettings,
                        requestScreenRecordingPermission: model.requestScreenRecordingPermission,
                        openScreenRecordingSettings: model.openScreenRecordingSettings,
                        openAutomationSettings: model.openAutomationSettings,
                        openFilesAndFoldersSettings: model.openFilesAndFoldersSettings,
                        openOutputs: model.openOutputsFolder,
                        openWorkspace: model.openWorkspaceFolder,
                        addAllowedReadFolder: model.addAllowedReadFolder,
                        removeAllowedReadFolder: model.removeAllowedReadFolder,
                        resetAllowedReadFolders: model.resetAllowedReadFolders,
                        copyPermissionDiagnostics: model.copyPermissionDiagnostics
                    )
                } else {
                    if !model.runHistory.isEmpty {
                        RunHistoryView(history: model.runHistory, reveal: model.reveal)
                    }

                    if !model.hasDismissedSetup {
                        if isSetupExpanded || model.runHistory.isEmpty {
                            SetupPermissionsView(
                                report: model.doctorReport,
                                permissionFlows: model.corePermissionFlows,
                                permissionNudge: model.permissionNudgeMessage,
                                isRunningDoctor: model.isRunningDoctor,
                                isDemoMode: model.isDemoMode,
                                runDoctor: model.runDoctor,
                                createDemoData: model.createDemoData,
                                openOutputs: model.openOutputsFolder,
                                requestAccessibilityPermission: model.requestAccessibilityPermission,
                                openAccessibilitySettings: model.openAccessibilitySettings,
                                requestScreenRecordingPermission: model.requestScreenRecordingPermission,
                                openScreenRecordingSettings: model.openScreenRecordingSettings,
                                openAutomationSettings: model.openAutomationSettings,
                                openFilesAndFoldersSettings: model.openFilesAndFoldersSettings,
                                skipOptionalPermissions: model.skipOptionalPermissions,
                                dismiss: model.dismissSetup,
                                collapse: model.runHistory.isEmpty ? nil : { isSetupExpanded = false }
                            )
                        } else {
                            CompactPreflightView(
                                report: model.doctorReport,
                                isRunningDoctor: model.isRunningDoctor,
                                expand: { isSetupExpanded = true },
                                rerun: model.runDoctor,
                                hide: model.dismissSetup
                            )
                        }
                    } else if let doctorReport = model.doctorReport, doctorReport.hasFailures {
                        CompactPreflightView(
                            report: doctorReport,
                            isRunningDoctor: model.isRunningDoctor,
                            expand: { isSetupExpanded = true },
                            rerun: model.runDoctor,
                            hide: {}
                        )
                    }

                    if let demoDataSet = model.demoDataSet {
                        DemoDataView(dataSet: demoDataSet, usePrompt: model.usePrompt)
                    }

                    if let preparedTask = model.preparedTask {
                        IntentPlanCard(
                            task: preparedTask,
                            runAction: runPreparedTask,
                            clarifyAction: model.applyClarification,
                            canRun: model.canRun
                        )
                    }

                    if let preparedTask = model.preparedTask, !model.events.isEmpty {
                        EventTimelineView(task: preparedTask, events: model.events)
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

                    if let runSummary = model.runSummary {
                        TruthCardView(summary: runSummary, reveal: model.reveal)
                    } else if !model.completedArtifacts.isEmpty {
                        ArtifactListView(artifacts: model.completedArtifacts, reveal: model.reveal)
                    }

                }

                footer
            }
            .padding(18)
        }
        .frame(width: 460, height: 680)
        .background(DesignTokens.Colors.backgroundSurface)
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

    private var promptField: some View {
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

private struct PermissionFlowListView: View {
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
    let runDoctor: () -> Void
    let requestAccessibilityPermission: () -> Void
    let openAccessibilitySettings: () -> Void
    let requestScreenRecordingPermission: () -> Void
    let openScreenRecordingSettings: () -> Void
    let openAutomationSettings: () -> Void
    let openFilesAndFoldersSettings: () -> Void
    let openOutputs: () -> Void
    let openWorkspace: () -> Void
    let addAllowedReadFolder: () -> Void
    let removeAllowedReadFolder: (URL) -> Void
    let resetAllowedReadFolders: () -> Void
    let copyPermissionDiagnostics: () -> Void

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
                    Button("Run Doctor") { runDoctor() }
                        .disabled(isRunningDoctor)
                    Button("Copy Diagnostics") { copyPermissionDiagnostics() }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }

            SettingsSection(title: "Advanced Capabilities", systemImage: "sparkles") {
                Text("Not needed for the three assignment tasks. Enable these only if you want to demo Spotify app control or screenshot/OCR extraction.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 7) {
                    Button("Enable Computer Use") { requestAccessibilityPermission() }
                    Button("Accessibility") { openAccessibilitySettings() }
                    Button("Automation") { openAutomationSettings() }
                    Button("Enable Screen Recording") { requestScreenRecordingPermission() }
                    Button("Screen Recording") { openScreenRecordingSettings() }
                }
                .font(.caption)
                .buttonStyle(.borderless)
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
                Label("Intent + Plan", systemImage: "doc.text.magnifyingglass")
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
                Text("Choose one")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(request.options) { option in
                        Button {
                            apply(option)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.label)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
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
            Text("Truth Strip")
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

            Text("Event Log")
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
        case .stageChanged, .progress, .log:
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
        case .verificationPassed:
            "checkmark.seal.fill"
        case .verificationFailed:
            "xmark.octagon.fill"
        case .cancelled:
            "stop.circle.fill"
        case .completed:
            "flag.checkered"
        }
    }

    private func color(for kind: TaskEventKind) -> Color {
        switch kind {
        case .verificationPassed, .completed:
            .green
        case .verificationFailed:
            .red
        case .cancelled:
            .orange
        default:
            .secondary
        }
    }
}

private struct ArtifactListView: View {
    let artifacts: [URL]
    let reveal: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Artifacts")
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
                    .help("Reveal in Finder")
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

    var body: some View {
        let outputs = summary.artifactPaths.isEmpty ? summary.plannedOutputs : summary.artifactPaths

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: statusSymbol)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(statusColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.title3.weight(.semibold))
                    Text(summary.verifierMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(String(format: "%.1fs", summary.elapsedSeconds))
                        .font(.title3.weight(.semibold))
                    Text(outputs.count == 1 ? "1 file" : "\(outputs.count) files")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            SummaryLine(title: "Recipe", value: summary.recipeName)
            if let planTitle = summary.planTitle {
                SummaryLine(title: "Plan", value: planTitle)
            }
            if let intentSummary = summary.intentSummary {
                let confidence = summary.intentConfidence.map { " (\(Int($0 * 100))%)" } ?? ""
                let band = summary.intentConfidenceBand?.rawValue.capitalized ?? "Unknown"
                SummaryLine(title: "Intent", value: "\(intentSummary) - \(band)\(confidence)")
            }
            SummaryLine(title: "Prompt", value: summary.prompt)
            SummarySection(title: "Inputs", items: summary.inputs)

            if let errorMessage = summary.errorMessage {
                SummarySection(title: "Error", items: [errorMessage])
            }

            if !outputs.isEmpty {
                Text("Files")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach(outputs, id: \.path) { artifact in
                    HStack(spacing: 8) {
                        Image(systemName: "doc")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artifact.lastPathComponent)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text(artifact.deletingLastPathComponent().path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .textSelection(.enabled)
                        }
                        Spacer()
                        Button(action: { reveal(artifact) }) {
                            Label("Reveal", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.borderless)
                        .help("Reveal in Finder")
                    }
                    .padding(8)
                    .background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }
            } else {
                Label("No files written", systemImage: "hand.raised")
                    .font(.caption)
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
            "Verified Complete"
        case .cancelled:
            "Cancelled"
        case .failed, .notRun:
            "Needs Attention"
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

            if let artifact = summary.artifactPaths.first {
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
                .help("Reveal latest artifact")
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
        let artifactCount = summary.artifactPaths.count
        let artifactText = artifactCount == 1 ? "1 artifact" : "\(artifactCount) artifacts"
        return "\(summary.recipeName) · \(artifactText)"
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
                Text(summary.recipeName)
                    .font(.caption)
                    .lineLimit(1)
                Text(summary.verifierMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let artifact = summary.artifactPaths.first {
                Button(action: { reveal(artifact) }) {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Reveal artifact")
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

import SwiftUI

struct AgentPanelView: View {
    @ObservedObject var model: AgentPanelModel
    let openDetachedWindow: (() -> Void)?
    @FocusState private var promptFocused: Bool

    init(model: AgentPanelModel, openDetachedWindow: (() -> Void)? = nil) {
        self.model = model
        self.openDetachedWindow = openDetachedWindow
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                promptField

                if model.isPreparing {
                    ProgressView("Preparing dry run...")
                        .controlSize(.small)
                }

                if let errorMessage = model.errorMessage {
                    StatusBanner(message: errorMessage)
                }

                if !model.hasDismissedSetup {
                    SetupPermissionsView(
                        report: model.doctorReport,
                        isRunningDoctor: model.isRunningDoctor,
                        isDemoMode: model.isDemoMode,
                        runDoctor: model.runDoctor,
                        createDemoData: model.createDemoData,
                        openOutputs: model.openOutputsFolder,
                        openAccessibilitySettings: model.openAccessibilitySettings,
                        openScreenRecordingSettings: model.openScreenRecordingSettings,
                        openAutomationSettings: model.openAutomationSettings,
                        openFilesAndFoldersSettings: model.openFilesAndFoldersSettings,
                        dismiss: model.dismissSetup
                    )
                } else if let doctorReport = model.doctorReport {
                    DoctorReportView(report: doctorReport)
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
                        reveal: model.reveal,
                        canSave: !model.isRunning
                    )
                }

                if let runSummary = model.runSummary {
                    TruthCardView(summary: runSummary, reveal: model.reveal)
                } else if !model.completedArtifacts.isEmpty {
                    ArtifactListView(artifacts: model.completedArtifacts, reveal: model.reveal)
                }

                if !model.runHistory.isEmpty {
                    RunHistoryView(history: model.runHistory, reveal: model.reveal)
                }

                footer
            }
            .padding(18)
        }
        .frame(width: 460, height: 680)
        .onAppear {
            promptFocused = true
            model.runFirstLaunchDoctorIfNeeded()
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("Agent Uses Computer")
                        .font(.headline)
                    if model.isDemoMode {
                        Text("Demo Mode")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.blue.opacity(0.12), in: Capsule())
                    }
                }
                Text("Prepare, confirm, execute, verify.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: model.reset) {
                Image(systemName: "arrow.counterclockwise")
            }
            .buttonStyle(.borderless)
            .help("Reset")

            if let openDetachedWindow {
                Button(action: openDetachedWindow) {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(.borderless)
                .help("Open persistent window")
            }
        }
    }

    private func runPreparedTask() {
        openDetachedWindow?()
        model.runPreparedTask()
    }

    private var promptField: some View {
        HStack(spacing: 8) {
            TextField("Find the 3 largest files in ~/Downloads and zip them", text: $model.prompt)
                .textFieldStyle(.roundedBorder)
                .focused($promptFocused)
                .onSubmit(model.prepare)

            Button(action: model.prepare) {
                Image(systemName: "checklist")
            }
            .disabled(!model.canPrepare)
            .help("Prepare dry run")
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

            Spacer()

            if model.isRunning || model.isRunningDoctor {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }
}

private struct SetupPermissionsView: View {
    let report: DoctorReport?
    let isRunningDoctor: Bool
    let isDemoMode: Bool
    let runDoctor: () -> Void
    let createDemoData: () -> Void
    let openOutputs: () -> Void
    let openAccessibilitySettings: () -> Void
    let openScreenRecordingSettings: () -> Void
    let openAutomationSettings: () -> Void
    let openFilesAndFoldersSettings: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checklist.checked")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Setup + Permissions")
                        .font(.subheadline.weight(.semibold))
                    Text("Run the preflight once, create demo data, and grant optional macOS permissions only for the capabilities you want to demo.")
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

            VStack(alignment: .leading, spacing: 6) {
                Text("Permission shortcuts")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                    Button("Files") { openFilesAndFoldersSettings() }
                    Button("Automation") { openAutomationSettings() }
                    Button("Accessibility") { openAccessibilitySettings() }
                    Button("Screen Recording") { openScreenRecordingSettings() }
                }
                .font(.caption)
                .buttonStyle(.borderless)
            }

            HStack(spacing: 10) {
                Button(action: runDoctor) {
                    Label("Rerun", systemImage: "stethoscope")
                }
                .disabled(isRunningDoctor)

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

            Text(isDemoMode ? "Demo mode is on: DOCX conversion uses the documented mock converter." : "For the smoothest assignment demo, launch with `./script/build_and_run.sh --demo-verify` if LibreOffice is not installed.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(12)
        .background(.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(.blue.opacity(0.20))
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
    let clarifyAction: (String) -> Void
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
            }

            if let intent = task.intentAnalysis {
                SummaryLine(title: "Understood", value: intent.normalizedIntent)

                if !intent.missingSlots.isEmpty {
                    SummarySection(title: "Needs", items: intent.missingSlots)
                    ClarificationChips(missingSlots: intent.missingSlots, apply: clarifyAction)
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
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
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
    let missingSlots: [String]
    let apply: (String) -> Void

    var body: some View {
        if !buttons.isEmpty {
            HStack(spacing: 8) {
                ForEach(buttons, id: \.label) { button in
                    Button(button.label) {
                        apply(button.appendText)
                    }
                }
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
    }

    private var buttons: [(label: String, appendText: String)] {
        let normalized = Set(missingSlots.map { $0.lowercased() })
        if normalized.contains("folderpath") {
            return [
                ("Use Downloads", "in ~/Downloads"),
                ("Use Desktop", "in ~/Desktop"),
                ("Use Documents", "in ~/Documents")
            ]
        }
        if normalized.contains("app") {
            return [("Use Spotify", "on Spotify")]
        }
        return []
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
                    Label("Save CSV", systemImage: "square.and.arrow.down")
                }
                .disabled(!canSave || preview.rows.isEmpty)
            }

            if !preview.warnings.isEmpty {
                SummarySection(title: "Warnings", items: preview.warnings)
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
        .background(.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(.blue.opacity(0.18))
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
                Image(systemName: summary.succeeded ? "checkmark.seal.fill" : "xmark.octagon.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(summary.succeeded ? .green : .red)

                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.succeeded ? "Verified Complete" : "Needs Attention")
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
        .background(summary.succeeded ? .green.opacity(0.10) : .red.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .stroke(summary.succeeded ? .green.opacity(0.35) : .red.opacity(0.30))
        }
    }
}

private struct DoctorReportView: View {
    let report: DoctorReport

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(report.summary, systemImage: report.hasFailures ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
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
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 8))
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
        .background(.blue.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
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
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent Runs")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            ForEach(history.prefix(3)) { summary in
                HStack(spacing: 8) {
                    Image(systemName: summary.succeeded ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundStyle(summary.succeeded ? .green : .red)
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
                        .help("Reveal latest artifact")
                    }
                }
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

import SwiftUI

struct AgentPanelView: View {
    @ObservedObject var model: AgentPanelModel
    @FocusState private var promptFocused: Bool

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

                if let doctorReport = model.doctorReport {
                    DoctorReportView(report: doctorReport)
                }

                if let demoDataSet = model.demoDataSet {
                    DemoDataView(dataSet: demoDataSet, usePrompt: model.usePrompt)
                }

                if let preparedTask = model.preparedTask {
                    DryRunCard(task: preparedTask, runAction: model.runPreparedTask, canRun: model.canRun)
                }

                if let preparedTask = model.preparedTask, !model.events.isEmpty {
                    EventTimelineView(task: preparedTask, events: model.events)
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
        }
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

private struct DryRunCard: View {
    let task: PreparedTask
    let runAction: () -> Void
    let canRun: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(task.recipeName, systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(action: runAction) {
                    Label("Run", systemImage: "play.fill")
                }
                .disabled(!canRun)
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

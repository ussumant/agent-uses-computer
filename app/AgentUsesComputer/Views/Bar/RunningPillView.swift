//
//  RunningPillView.swift
//  AgentUsesComputer
//
//  Peripheral running indicator. It intentionally keeps the same full-width
//  footprint as the idle composer so the transparent floating panel never shows
//  a stale input field behind a smaller running chip.
//

import SwiftUI

struct RunningPillView: View {
    let stage: Int
    let totalStages: Int
    let stageLabels: [String]
    let events: [TaskEvent]
    let elapsedSeconds: Double
    var onCancel: () -> Void = {}
    var onOpenPanel: () -> Void = {}

    @State private var expanded = false
    @State private var pulseScale: CGFloat = 1
    @State private var pulseOpacity: Double = 1
    @State private var haloScale: CGFloat = 0.5
    @State private var haloOpacity: Double = 0.6

    private let pillWidth:  CGFloat = 540
    private let pillHeight: CGFloat = 60

    private var progress: CGFloat {
        if let progress = events.last?.progress, progress > 0 {
            return CGFloat(min(max(progress, 0), 1))
        }
        guard totalStages > 0 else { return 0 }
        return CGFloat(stage + 1) / CGFloat(totalStages)
    }

    private var currentLabel: String {
        if let event = latestActionEvent {
            return label(for: event)
        }
        guard stage < stageLabels.count else { return "Working..." }
        return "\(humanStageLabel(stageLabels[stage]))..."
    }

    private var stageStates: [TaskStageState] {
        TaskStageState.states(labels: stageLabels, events: events)
    }

    private var latestActionEvent: TaskEvent? {
        events.reversed().first { event in
            switch event.kind {
            case .stageChanged, .answer, .confirmationRequired, .verificationFailed, .verificationPassed, .cancelled, .contextUpdated:
                return true
            case .log:
                return false
            case .progress:
                return !event.message.localizedCaseInsensitiveContains("Tool completed with local validation")
            case .started, .completed:
                return false
            }
        }
    }

    var body: some View {
        VStack(alignment: .center, spacing: expanded ? 10 : 0) {
            if expanded {
                expandedPanel
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            ZStack {
                // Background pill
                RoundedRectangle(cornerRadius: pillHeight / 2)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.78))
                    .background(
                        RoundedRectangle(cornerRadius: pillHeight / 2)
                            .fill(.ultraThinMaterial)
                    )
                    .overlay(
                        // The ring is drawn ON TOP of the pill border
                        ZStack {
                            RingTrackShape()
                                .stroke(
                                    DesignTokens.Colors.primary.opacity(0.10),
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                                )
                            RingShape(progress: progress)
                                .stroke(
                                    DesignTokens.Colors.primary,
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                                )
                                .shadow(color: DesignTokens.Colors.glowVioletStrong, radius: 4)
                                .animation(
                                    .timingCurve(0.34, 1.2, 0.64, 1, duration: 0.75),
                                    value: progress
                                )
                        }
                    )

                // Pill content
                HStack(spacing: 12) {
                    // Pulse dot with halo
                    ZStack {
                        Circle()
                            .fill(DesignTokens.Colors.glowViolet)
                            .frame(width: 16, height: 16)
                            .scaleEffect(haloScale)
                            .opacity(haloOpacity)
                        Circle()
                            .fill(DesignTokens.Colors.primary)
                            .frame(width: 7, height: 7)
                            .scaleEffect(pulseScale)
                            .opacity(pulseOpacity)
                    }
                    .frame(width: 22, height: 22)

                    Text(currentLabel)
                        .font(DesignTokens.Typography.body(16, weight: .medium))
                        .foregroundStyle(DesignTokens.Colors.n800)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .id(stage) // forces transition when stage changes
                        .transition(
                            .asymmetric(
                                insertion: .opacity.combined(with: .offset(y: 4)),
                                removal:   .opacity.combined(with: .offset(y: -4))
                            )
                        )

                    Spacer(minLength: 0)

                    Text(String(format: "%.1fs", elapsedSeconds))
                        .font(DesignTokens.Typography.mono(13))
                        .foregroundStyle(DesignTokens.Colors.primaryLight.opacity(0.85))
                        .monospacedDigit()

                    Button {
                        onOpenPanel()
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .background(DesignTokens.Colors.backgroundSurface.opacity(0.52), in: Circle())
                    .help("Open the full auc window")

                    Button {
                        onCancel()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DesignTokens.Colors.warning)
                    .background(DesignTokens.Colors.warning.opacity(0.12), in: Circle())
                    .help("Cancel current task")
                }
                .padding(.leading, 24)
                .padding(.trailing, 18)
            }
            .frame(width: pillWidth, height: pillHeight)
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(DesignTokens.AnimationToken.spring) {
                    expanded.toggle()
                }
            }

        }
        .onAppear { startPulse() }
        .animation(DesignTokens.AnimationToken.easeOut, value: stage)
    }

    @ViewBuilder
    private var expandedPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(stageStates.enumerated()), id: \.offset) { index, state in
                    stepRow(index: index, state: state)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()
                .background(DesignTokens.Colors.borderSubtle)

            HStack {
                Text(latestActionEvent.map(label(for:)) ?? "Resolving...")
                    .font(DesignTokens.Typography.body(10.5).smallCaps())
                    .foregroundStyle(DesignTokens.Colors.n500)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Text("\(Int((progress * 100).rounded()))%")
                    .font(DesignTokens.Typography.mono(10.5))
                    .foregroundStyle(DesignTokens.Colors.primaryLight.opacity(0.85))
                    .monospacedDigit()
                Button("Stop") {
                    onCancel()
                }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.body(10.5, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.warning)
                .textCase(.uppercase)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .frame(width: pillWidth)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(DesignTokens.Colors.backgroundElevated.opacity(0.92))
        )
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private func stepRow(index: Int, state: TaskStageState) -> some View {
        let effectiveStatus = status(for: index, state: state)
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                stepMarker(status: effectiveStatus)
                Text(humanStageLabel(state.label))
                    .font(DesignTokens.Typography.body(12))
                    .foregroundStyle(rowColor(status: effectiveStatus))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            if let event = latestEvent(for: state.label), !event.message.isEmpty {
                Text(label(for: event))
                    .font(DesignTokens.Typography.body(10.5))
                    .foregroundStyle(DesignTokens.Colors.n500)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .padding(.leading, 22)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func stepMarker(status: TaskStageStatus) -> some View {
        ZStack {
            Circle()
                .stroke(
                    status == .passed ? DesignTokens.Colors.success
                    : (status == .running ? DesignTokens.Colors.primary : markerStrokeColor(for: status)),
                    lineWidth: 1
                )
                .frame(width: 12, height: 12)
            if status == .passed {
                Circle()
                    .fill(DesignTokens.Colors.success)
                    .frame(width: 12, height: 12)
                Image(systemName: "checkmark")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.backgroundVoid)
            } else if status == .failed {
                Circle()
                    .fill(DesignTokens.Colors.warning)
                    .frame(width: 12, height: 12)
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.backgroundVoid)
            } else if status == .running {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(DesignTokens.Colors.primary, lineWidth: 1.5)
                    .frame(width: 10, height: 10)
                    .rotationEffect(.degrees(haloScale * 360))
            }
        }
    }

    private func status(for index: Int, state: TaskStageState) -> TaskStageStatus {
        if state.status != .pending {
            return state.status
        }
        if index < stage {
            return .passed
        }
        if index == stage {
            return .running
        }
        return .pending
    }

    private func latestEvent(for label: String) -> TaskEvent? {
        events.reversed().first { event in
            guard let stage = event.stage else { return false }
            return stage.caseInsensitiveCompare(label) == .orderedSame
                || normalizedStage(stage) == normalizedStage(label)
        }
    }

    private func label(for event: TaskEvent) -> String {
        let trimmed = event.message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return event.stage.map { "\(humanStageLabel($0))..." } ?? "Working..."
        }
        let firstLine = trimmed.components(separatedBy: .newlines).first ?? trimmed
        return humanProgressLabel(firstLine, stage: event.stage)
    }

    private func humanProgressLabel(_ message: String, stage: String?) -> String {
        let cleaned = message
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "Tool completed with local validation", with: "Checked the result locally")
            .replacingOccurrences(of: "tool completed with local validation", with: "Checked the result locally")
            .replacingOccurrences(of: "Intent + Plan", with: "Preparing a plan")
            .replacingOccurrences(of: "Planner log:", with: "Run details:")
            .replacingOccurrences(of: "Starting LLM tool planner workflow", with: "Starting task")
            .replacingOccurrences(of: "Completed LLM tool planner workflow", with: "Completed task")
            .replacingOccurrences(of: "tool_id", with: "tool")
            .replacingOccurrences(of: "toolID", with: "tool")
            .replacingOccurrences(of: "_", with: " ")

        if cleaned.localizedCaseInsensitiveContains("stageChanged"),
           let stage {
            return "\(humanStageLabel(stage))..."
        }

        return cleaned
            .replacingOccurrences(
                of: "\\b[a-zA-Z]+(?:_[a-zA-Z0-9]+){1,}\\b",
                with: "step",
                options: .regularExpression
            )
    }

    private func humanStageLabel(_ label: String) -> String {
        switch label {
        case "context.resolveReference", "context_resolveReference":
            return "Use current context"
        case "document.verifyPdf", "document_verifyPdf":
            return "Check PDF"
        case "document.extractText", "document.extractPdfText", "document_extractText", "file.readText", "file_readText":
            return "Read document"
        case "document.summarize", "document_summarize":
            return "Write answer"
        case "document.queryPdfText", "document.queryText", "document_queryText":
            return "Answer from evidence"
        case "answer.respond", "answer_respond":
            return "Show answer"
        case "file.findLatest", "file_findLatest":
            return "Find latest file"
        case "file.importLocal", "file_importLocal":
            return "Import file"
        case "file.open", "file_open":
            return "Open file"
        case "file.search", "file_search":
            return "Find matching file"
        case "file.count", "file_count":
            return "Count files"
        case "file.stat", "file_stat":
            return "Check file"
        case "folder.list", "folder_list":
            return "List folder"
        case "browser.search", "browser_search":
            return "Search web"
        case "browser.extractLinks", "browser_extractLinks":
            return "Find links"
        case "browser.open", "browser_open":
            return "Open webpage"
        case "browser.download", "browser_download", "web.download", "web_download":
            return "Download file"
        case "app.open", "app_open":
            return "Open app"
        case "artifact.writeCsv", "artifact_writeCsv":
            return "Save CSV"
        case "message.prepareSend", "message_prepareSend":
            return "Prepare message"
        case "mail.prepareSend", "mail_prepareSend":
            return "Prepare email"
        case "contact.search", "contact_search":
            return "Find contact"
        case "document.convert", "document_convert":
            return "Convert document"
        case "archive.zip", "archive_zip":
            return "Create zip"
        case "verify_count":
            return "Verify count"
        case "verify_open":
            return "Verify opened"
        case "verify_result", "agent_verify":
            return "Verify result"
        case "agent_plan":
            return "Plan route"
        case "agent_execute":
            return "Run action"
        case "confirm_send":
            return "Confirm send"
        case "file.verifyExists", "file.verifyNonEmpty", "file_verifyExists", "file_verifyNonEmpty":
            return "Check saved file"
        default:
            break
        }
        let spaced = label
            .replacingOccurrences(of: "Intent + Plan", with: "Preparing a plan")
            .replacingOccurrences(of: "PlanningClarification", with: "Choosing details")
            .replacingOccurrences(of: "DryRun", with: "Checking changes")
            .replacingOccurrences(of: "dry_run", with: "checking changes")
            .replacingOccurrences(of: "Tool", with: "Action")
            .replacingOccurrences(of: "tool", with: "action")
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(
                of: "([a-z0-9])([A-Z])",
                with: "$1 $2",
                options: .regularExpression
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !spaced.isEmpty else { return "Working" }
        return spaced.prefix(1).uppercased() + String(spaced.dropFirst())
    }

    private func normalizedStage(_ label: String) -> String {
        humanStageLabel(label)
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    private func rowColor(status: TaskStageStatus) -> Color {
        switch status {
        case .passed:
            return DesignTokens.Colors.n800
        case .running:
            return DesignTokens.Colors.n900
        case .failed:
            return DesignTokens.Colors.warning
        case .pending:
            return DesignTokens.Colors.n500
        }
    }

    private func markerStrokeColor(for status: TaskStageStatus) -> Color {
        switch status {
        case .failed:
            return DesignTokens.Colors.warning
        case .pending:
            return DesignTokens.Colors.borderMedium
        case .running:
            return DesignTokens.Colors.primary
        case .passed:
            return DesignTokens.Colors.success
        }
    }

    private func startPulse() {
        withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
            pulseScale   = 0.85
            pulseOpacity = 0.7
        }
        withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
            haloScale   = 2.4
            haloOpacity = 0
        }
    }
}

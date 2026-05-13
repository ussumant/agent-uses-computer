//
//  IdleBarView.swift
//  AgentUsesComputer
//
//  Spotlight-style input. When a planner workflow is ready (preparedTask is set), an
//  inline preview row slides in below the input.
//

import SwiftUI

struct IdleBarView: View {
    @Binding var prompt: String
    let preparedTask: PreparedTask?
    let reviewReason: String?
    let clarificationOptions: [ClarificationOption]
    let activeContextItem: RecentContextItem?
    let activeTaskThread: TaskThread?
    let isFollowUpMode: Bool
    @Binding var yoloModeEnabled: Bool
    var onSubmit: () -> Void
    var onSubmitFollowUp: () -> Void = {}
    var onDetachActiveContext: () -> Void = {}
    var onCloseTaskThread: () -> Void = {}
    var onRunAnyway: () -> Void = {}
    var onDismiss: () -> Void
    var onOpenPanel: () -> Void = {}
    var onClarify: (ClarificationOption) -> Void = { _ in }

    @FocusState private var inputFocused: Bool

    private let pillWidth: CGFloat = 540
    private let promptFieldWidth: CGFloat = 304
    private let minInputHeight: CGFloat = 60

    var body: some View {
        content
            .frame(width: pillWidth, alignment: .leading)
            .clipped()
            .background(pillBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 30)
                    .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.5)
            )
            .animation(DesignTokens.AnimationToken.spring, value: preparedTask?.id)
            .onAppear { inputFocused = true }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let activeTaskThread {
                taskThreadRail(activeTaskThread)
                    .padding(.horizontal, DesignTokens.Spacing.lg)
                    .padding(.top, 10)
                    .padding(.bottom, -2)
            }
            if (isFollowUpMode || activeTaskThread != nil), let activeContextItem {
                activeContextChip(activeContextItem)
                    .padding(.horizontal, DesignTokens.Spacing.lg)
                    .padding(.top, activeTaskThread == nil ? 10 : 6)
                    .padding(.bottom, -2)
            }
            inputRow

            // Inline preview row (slides in when preparedTask appears)
            if let task = preparedTask {
                Divider()
                    .background(DesignTokens.Colors.borderSubtle)

                previewRow(task: task)
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .offset(y: -4)),
                            removal:   .opacity.combined(with: .offset(y: -4))
                        )
                )
            }
        }
    }

    private var inputRow: some View {
        HStack(alignment: .center, spacing: 12) {
            inputIcon
            promptField
            trailingControls
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, 10)
        .frame(width: pillWidth, alignment: .center)
        .frame(minHeight: minInputHeight, alignment: .center)
    }

    private var inputIcon: some View {
        Image(systemName: "magnifyingglass")
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(inputFocused ? DesignTokens.Colors.primaryLight : DesignTokens.Colors.n500)
            .animation(DesignTokens.AnimationToken.easeFirm, value: inputFocused)
            .frame(width: 20)
    }

    private var promptField: some View {
        TextField("Tell auc what to do...", text: $prompt, axis: .vertical)
            .textFieldStyle(.plain)
            .font(DesignTokens.Typography.body(17))
            .foregroundStyle(DesignTokens.Colors.n900)
            .tint(DesignTokens.Colors.primary)
            .focused($inputFocused)
            .lineLimit(1...6)
            .frame(width: promptFieldWidth, alignment: .leading)
            .onSubmit { onSubmit() }
            .background(
                CommandReturnMonitor(
                    isEnabled: true,
                    onCommandReturn: onSubmitFollowUp
                )
                .frame(width: 0, height: 0)
            )
    }

    private func activeContextChip(_ item: RecentContextItem) -> some View {
        HStack(spacing: 6) {
            Image(systemName: iconName(for: item.kind))
                .font(.system(size: 10, weight: .semibold))
            Text("Using \(item.label)")
                .font(DesignTokens.Typography.body(11, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Button {
                onDetachActiveContext()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 14, height: 14)
            }
            .buttonStyle(.plain)
            .help("Detach follow-up context")
        }
        .foregroundStyle(DesignTokens.Colors.n700)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(DesignTokens.Colors.primary.opacity(0.10)))
        .overlay(Capsule().stroke(DesignTokens.Colors.primary.opacity(0.24), lineWidth: 0.5))
        .help(item.value)
    }

    private func taskThreadRail(_ thread: TaskThread) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "checklist")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.primaryLight)
            Text("Working on")
                .font(DesignTokens.Typography.body(10.5, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.n500)
            Text(thread.title)
                .font(DesignTokens.Typography.body(11, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.n800)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Button {
                onCloseTaskThread()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .frame(width: 15, height: 15)
            }
            .buttonStyle(.plain)
            .foregroundStyle(DesignTokens.Colors.n500)
            .help("Close this task and start a fresh one")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(DesignTokens.Colors.backgroundSurface.opacity(0.72)))
        .overlay(Capsule().stroke(DesignTokens.Colors.primary.opacity(0.20), lineWidth: 0.5))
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

    private var trailingControls: some View {
        HStack(spacing: 8) {
            yoloToggle
            dismissOrReviewChip
        }
        .frame(width: 118, alignment: .trailing)
    }

    private var yoloToggle: some View {
        Button {
            yoloModeEnabled.toggle()
        } label: {
            Image(systemName: yoloModeEnabled ? "bolt.fill" : "bolt.slash")
                .font(DesignTokens.Typography.body(10.5, weight: .semibold))
                .foregroundStyle(yoloModeEnabled ? DesignTokens.Colors.primaryLight : DesignTokens.Colors.n500)
                .frame(width: 20)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(yoloModeEnabled ? DesignTokens.Colors.primary.opacity(0.18) : Color.white.opacity(0.06))
                )
                .overlay(
                    Capsule()
                        .stroke(
                            yoloModeEnabled ? DesignTokens.Colors.primary.opacity(0.35) : DesignTokens.Colors.borderMedium,
                            lineWidth: 0.5
                        )
                )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(yoloModeEnabled ? "Faster run mode is on" : "Faster run mode is off")
    }

    @ViewBuilder
    private var dismissOrReviewChip: some View {
        if preparedTask == nil {
            keyChip("esc")
                .onTapGesture { onDismiss() }
        } else {
            keyChip(reviewReason == nil ? "return" : "review")
        }
    }

    private var pillBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 30)
                .fill(DesignTokens.Colors.backgroundElevated.opacity(0.96))
            RoundedRectangle(cornerRadius: 30)
                .fill(.ultraThinMaterial)
                .opacity(0.20)
        }
    }

    @ViewBuilder
    private func previewRow(task: PreparedTask) -> some View {
        if reviewReason != nil {
            clarificationPanel(task: task)
        } else {
            readyPreviewRow(task: task)
        }
    }

    @ViewBuilder
    private func readyPreviewRow(task: PreparedTask) -> some View {
        HStack(spacing: 10) {
            compactWorkflowChip(name: displayName(for: task))

            Text(summaryText(for: task))
                .font(DesignTokens.Typography.body(13))
                .foregroundStyle(DesignTokens.Colors.n700)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 0)

            statusChip

            HStack(spacing: 6) {
                keyChip("return")
                Text("run")
                    .font(DesignTokens.Typography.body(11))
                    .foregroundStyle(DesignTokens.Colors.n700)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, 12)
        .background(DesignTokens.Colors.primary.opacity(0.04))
    }

    @ViewBuilder
    private func clarificationPanel(task: PreparedTask) -> some View {
        let request = task.clarificationRequest
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.warning)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Choose how to proceed")
                        .font(DesignTokens.Typography.body(12, weight: .semibold))
                        .foregroundStyle(DesignTokens.Colors.n900)
                    Text(clarificationMessage(from: task))
                        .font(DesignTokens.Typography.body(11))
                        .foregroundStyle(DesignTokens.Colors.n600)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
                statusChip
            }

            if !clarificationOptions.isEmpty {
                VStack(spacing: 7) {
                    ForEach(clarificationOptions.prefix(4)) { option in
                        clarificationOptionRow(option)
                    }
                }
            }

            HStack(spacing: 12) {
                if request?.freeformAllowed == true {
                    Button {
                        inputFocused = true
                    } label: {
                        Label("Edit prompt", systemImage: "pencil")
                    }
                    .buttonStyle(.plain)
                    .font(DesignTokens.Typography.body(11, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .help("Edit the prompt directly")
                }

                Button {
                    onOpenPanel()
                } label: {
                    Label("Details", systemImage: "rectangle.expand.vertical")
                }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.body(11, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.n600)
                .help("Open the full review panel")

                Spacer(minLength: 0)

                Button("Use current plan") {
                    onRunAnyway()
                }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.body(11, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.n600)
                .help("Proceed with the current plan")
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, 14)
        .background(DesignTokens.Colors.primary.opacity(0.045))
    }

    @ViewBuilder
    private func clarificationOptionRow(_ option: ClarificationOption) -> some View {
        Button {
            onClarify(option)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: option.isRecommended ? "sparkle" : "arrow.turn.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(option.isRecommended ? DesignTokens.Colors.warning : DesignTokens.Colors.primaryLight)
                    .frame(width: 14, height: 16)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(actionTitle(for: option))
                            .font(DesignTokens.Typography.body(12, weight: .semibold))
                            .foregroundStyle(DesignTokens.Colors.n900)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if option.isRecommended {
                            Text("Recommended")
                                .font(DesignTokens.Typography.body(9.5, weight: .semibold))
                                .foregroundStyle(DesignTokens.Colors.warning)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(DesignTokens.Colors.warning.opacity(0.12)))
                        }
                    }

                    if !option.detail.isEmpty {
                        Text(shortDetail(option.detail))
                            .font(DesignTokens.Typography.body(10.5))
                            .foregroundStyle(DesignTokens.Colors.n600)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(DesignTokens.Colors.backgroundSurface.opacity(0.70))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(
                        option.isRecommended ? DesignTokens.Colors.warning.opacity(0.22) : DesignTokens.Colors.borderSubtle,
                        lineWidth: 0.5
                    )
            )
        }
        .buttonStyle(.plain)
        .help(option.detail.isEmpty ? actionTitle(for: option) : option.detail)
    }

    private func displayName(for task: PreparedTask) -> String {
        switch task.recipeName {
        case "PlanningClarification":
            return "Needs a detail"
        case "ToolPlannerWorkflow":
            return task.intentAnalysis?.normalizedIntent.isEmpty == false ? "Ready" : "Planner"
        case "LargestFilesZip":
            return "Zip largest files"
        case "DocxToPdf":
            return "Convert DOCX"
        case "HackerNewsToMarkdown":
            return "Save HN digest"
        case "DynamicFileWorkflow":
            return "File workflow"
        case "MediaPlayback":
            return "Spotify playback"
        case "VisualExtraction":
            return "Visual export"
        case "GenericMacAction":
            return "Mac action"
        default:
            return task.recipeName.replacingOccurrences(
                of: "([a-z0-9])([A-Z])",
                with: "$1 $2",
                options: .regularExpression
            )
        }
    }

    @ViewBuilder
    private func compactWorkflowChip(name: String) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(DesignTokens.Colors.primary)
                .frame(width: 5, height: 5)
                .shadow(color: DesignTokens.Colors.glowVioletStrong, radius: 4)
            Text(name)
                .font(DesignTokens.Typography.body(11, weight: .medium))
                .foregroundStyle(DesignTokens.Colors.primaryLight)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            Capsule().fill(DesignTokens.Colors.primary.opacity(0.14))
        )
        .overlay(
            Capsule().stroke(DesignTokens.Colors.primary.opacity(0.32), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var statusChip: some View {
        let needsReview = reviewReason != nil
        HStack(spacing: 5) {
            Circle()
                .fill(needsReview ? DesignTokens.Colors.warning : DesignTokens.Colors.success)
                .frame(width: 4, height: 4)
                .shadow(
                    color: needsReview ? DesignTokens.Colors.glowAmber : DesignTokens.Colors.glowGreen,
                    radius: 3
                )
            Text(needsReview ? "CHOOSE" : "READY")
                .font(DesignTokens.Typography.body(10, weight: .semibold))
                .foregroundStyle(needsReview ? DesignTokens.Colors.warning : DesignTokens.Colors.success)
        }
        .help(reviewReason ?? "Ready to run with verification.")
    }

    @ViewBuilder
    private func keyChip(_ label: String) -> some View {
        Text(label)
            .font(DesignTokens.Typography.mono(10))
            .foregroundStyle(DesignTokens.Colors.n700)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 3.5)
                    .fill(Color.white.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 3.5)
                    .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.5)
            )
    }

    private func summaryText(for task: PreparedTask) -> String {
        // First input line + arrow + first output filename
        if let reviewReason { return humanReadable(reviewReason) }
        let firstInput = task.inputSummary.first ?? ""
        let firstOut = task.outputPaths.first?.lastPathComponent ?? ""
        if !firstInput.isEmpty, !firstOut.isEmpty {
            return humanReadable("\(firstInput) -> \(firstOut)")
        }
        if !firstInput.isEmpty { return humanReadable(firstInput) }
        return "Ready to resolve"
    }

    private func humanReadable(_ text: String) -> String {
        text
            .replacingOccurrences(of: "PlanningClarification", with: "Needs review")
            .replacingOccurrences(of: "Intent + Plan", with: "Resolve request")
            .replacingOccurrences(of: "YOLO", with: "fast run")
            .replacingOccurrences(of: "trackQuery", with: "song name")
            .replacingOccurrences(of: "folderPath", with: "folder path")
            .replacingOccurrences(of: "sourceFolder", with: "source folder")
            .replacingOccurrences(of: "outputPath", with: "output path")
            .replacingOccurrences(of: "_", with: " ")
    }

    private func clarificationMessage(from task: PreparedTask) -> String {
        if let message = task.clarificationRequest?.message.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty {
            return humanReadable(message)
        }
        if let reviewReason {
            return humanReadable(reviewReason)
        }
        return "Pick the closest action."
    }

    private func shortDetail(_ detail: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        if detail == home {
            return "~"
        }
        if detail.hasPrefix(home + "/") {
            return "~/" + String(detail.dropFirst(home.count + 1))
        }
        return humanReadable(detail)
    }

    private func actionTitle(for option: ClarificationOption) -> String {
        let cleaned = humanReadable(option.label)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return "Use this choice" }

        let lower = cleaned.lowercased()
        if lower.hasPrefix("use ")
            || lower.hasPrefix("open ")
            || lower.hasPrefix("save ")
            || lower.hasPrefix("convert ")
            || lower.hasPrefix("search ")
            || lower.hasPrefix("choose ")
            || lower.hasPrefix("ask ")
            || lower.hasPrefix("edit ")
            || lower.hasPrefix("run ") {
            return cleaned
        }
        return "Use \(cleaned)"
    }
}

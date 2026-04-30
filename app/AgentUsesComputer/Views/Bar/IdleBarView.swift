//
//  IdleBarView.swift
//  AgentUsesComputer
//
//  Spotlight-style input. When a recipe matches (preparedTask is set), an
//  inline preview row slides in below the input.
//

import SwiftUI

struct IdleBarView: View {
    @Binding var prompt: String
    let preparedTask: PreparedTask?
    let reviewReason: String?
    let clarificationOptions: [ClarificationOption]
    var onSubmit: () -> Void
    var onDismiss: () -> Void
    var onOpenPanel: () -> Void = {}
    var onClarify: (ClarificationOption) -> Void = { _ in }

    @FocusState private var inputFocused: Bool

    private let pillWidth: CGFloat = 540
    private let inputHeight: CGFloat = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Input row
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(
                        inputFocused
                        ? DesignTokens.Colors.primaryLight
                        : DesignTokens.Colors.n500
                    )
                    .animation(DesignTokens.AnimationToken.easeFirm, value: inputFocused)

                TextField("Tell auc what to do...", text: $prompt)
                    .textFieldStyle(.plain)
                    .font(DesignTokens.Typography.body(17))
                    .foregroundStyle(DesignTokens.Colors.n900)
                    .tint(DesignTokens.Colors.primary)
                    .focused($inputFocused)
                    .onSubmit { onSubmit() }

                if preparedTask == nil {
                    keyChip("esc")
                        .onTapGesture { onDismiss() }
                } else {
                    keyChip(reviewReason == nil ? "return" : "review")
                }
            }
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .frame(height: inputHeight)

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
        .frame(width: pillWidth)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 30)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.72))
                RoundedRectangle(cornerRadius: 30)
                    .fill(.ultraThinMaterial)
                    .opacity(0.85)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 30)
                .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.5)
        )
        .animation(DesignTokens.AnimationToken.spring, value: preparedTask?.id)
        .onAppear { inputFocused = true }
    }

    @ViewBuilder
    private func previewRow(task: PreparedTask) -> some View {
        HStack(spacing: 10) {
            recipeChip(name: displayName(for: task))

            Text(summaryText(for: task))
                .font(DesignTokens.Typography.body(13))
                .foregroundStyle(DesignTokens.Colors.n700)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 0)

            statusChip

            if reviewReason == nil {
                HStack(spacing: 6) {
                    keyChip("return")
                    Text("run")
                        .font(DesignTokens.Typography.body(11))
                        .foregroundStyle(DesignTokens.Colors.n700)
                }
            } else if !clarificationOptions.isEmpty {
                ForEach(clarificationOptions.prefix(2)) { option in
                    Button(option.label) {
                        onClarify(option)
                    }
                    .buttonStyle(.plain)
                    .font(DesignTokens.Typography.body(11, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.primaryLight)
                    .lineLimit(1)
                    .help(option.detail.isEmpty ? option.label : option.detail)
                }
                if clarificationOptions.count > 2 {
                    Button("More") {
                        onOpenPanel()
                    }
                    .buttonStyle(.plain)
                    .font(DesignTokens.Typography.body(11, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.warning)
                }
            } else {
                Button("Open panel") {
                    onOpenPanel()
                }
                .buttonStyle(.plain)
                .font(DesignTokens.Typography.body(11, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.warning)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, 12)
        .background(DesignTokens.Colors.primary.opacity(0.04))
    }

    private func displayName(for task: PreparedTask) -> String {
        switch task.recipeName {
        case "PlanningClarification":
            return "Needs a detail"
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
    private func recipeChip(name: String) -> some View {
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
            Text(needsReview ? "REVIEW" : "SAFE")
                .font(DesignTokens.Typography.body(10, weight: .semibold))
                .foregroundStyle(needsReview ? DesignTokens.Colors.warning : DesignTokens.Colors.success)
        }
        .help(reviewReason ?? "High-confidence plan will run through the verified agent flow.")
    }

    @ViewBuilder
    private func keyChip(_ label: String) -> some View {
        Text(label)
            .font(DesignTokens.Typography.mono(10))
            .foregroundStyle(DesignTokens.Colors.n700)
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
        return "Ready to run"
    }

    private func humanReadable(_ text: String) -> String {
        text
            .replacingOccurrences(of: "PlanningClarification", with: "Needs review")
            .replacingOccurrences(of: "trackQuery", with: "song name")
            .replacingOccurrences(of: "folderPath", with: "folder path")
            .replacingOccurrences(of: "sourceFolder", with: "source folder")
            .replacingOccurrences(of: "outputPath", with: "output path")
    }
}

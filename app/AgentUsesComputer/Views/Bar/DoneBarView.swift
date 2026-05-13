//
//  DoneBarView.swift
//  AgentUsesComputer
//
//  Completion moment: green check, concise proof, relevant saved file, and a
//  direct follow-up action.
//

import SwiftUI

struct DoneBarView: View {
    let summary: TaskRunSummary
    let taskThread: TaskThread?
    var onReveal: (URL) -> Void
    var onSubmitFollowUp: (String) -> Void
    var onCloseTaskThread: () -> Void
    var onDismiss: () -> Void

    @State private var followUpDraft = ""
    @State private var checkScale: CGFloat = 0
    @State private var checkOpacity: Double = 0
    @State private var checkProgress: CGFloat = 0
    @State private var glowOpacity: Double = 0
    @FocusState private var isFollowUpFocused: Bool

    private let pillWidth: CGFloat = 480

    private var primaryArtifact: URL? {
        summary.primaryArtifactPaths.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let taskThread {
                taskThreadRail(taskThread)
                    .padding(.horizontal, DesignTokens.Spacing.lg)
                    .padding(.top, 12)
                    .padding(.bottom, -4)
            }
            header
            actionRow
            if primaryArtifact != nil {
                Divider()
                    .background(DesignTokens.Colors.borderSubtle)
                artifactRow
            }
        }
        .frame(width: pillWidth)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                    .fill(.regularMaterial)
                RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                    .fill(.ultraThinMaterial)
                    .opacity(0.55)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.xl)
                .stroke(statusColor.opacity(0.30), lineWidth: 0.5)
        )
        .onAppear {
            animateIn()
            if canContinueWithResult {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                    isFollowUpFocused = true
                }
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            checkIcon

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(DesignTokens.Typography.body(19, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.n900)

                Text(resultLine)
                    .font(DesignTokens.Typography.body(12.5))
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .lineLimit(summary.resultMessage == nil ? 2 : 4)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 0)

            Text(String(format: "%.1fs", summary.elapsedSeconds))
                .font(DesignTokens.Typography.mono(13))
                .foregroundStyle(DesignTokens.Colors.n600)
                .monospacedDigit()
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, 18)
    }

    @ViewBuilder
    private var checkIcon: some View {
        ZStack {
            Circle()
                .fill(statusColor.opacity(0.18))
                .frame(width: 30, height: 30)
            Circle()
                .stroke(statusColor.opacity(0.45), lineWidth: 0.5)
                .frame(width: 30, height: 30)
            if summary.verificationStatus == .cancelled {
                Image(systemName: "stop.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(statusColor)
            } else {
                Path { p in
                    p.move(to:    CGPoint(x: 6, y: 14.4))
                    p.addLine(to: CGPoint(x: 12, y: 20))
                    p.addLine(to: CGPoint(x: 22, y: 8.8))
                }
                .trim(from: 0, to: checkProgress)
                .stroke(
                    statusColor,
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 28, height: 28)
            }
        }
        .scaleEffect(checkScale)
        .opacity(checkOpacity)
    }

    private var title: String {
        switch summary.verificationStatus {
        case .passed:
            if isOpenResult {
                return "Opened"
            }
            return summary.primaryArtifactPaths.isEmpty ? "Completed" : "Completed with file saved"
        case .cancelled:
            return "Cancelled"
        case .failed, .notRun:
            return "Needs attention"
        }
    }

    private var resultLine: String {
        if summary.verificationStatus == .passed,
           let result = summary.resultMessage {
            return humanReadable(result)
        }
        return proofLine
    }

    private var proofLine: String {
        let verifier = humanReadable(summary.verifierMessage)
        switch summary.verificationStatus {
        case .passed:
            if summary.primaryArtifactPaths.count > 1 {
                return "\(summary.primaryArtifactPaths.count) files saved · \(verifier)"
            }
            if let primaryArtifact {
                return "\(primaryArtifact.lastPathComponent) · \(verifier)"
            }
            return verifier
        case .cancelled:
            return verifier
        case .failed, .notRun:
            return summary.errorMessage.map(humanReadable) ?? verifier
        }
    }

    private var isOpenResult: Bool {
        guard summary.verificationStatus == .passed, summary.primaryArtifactPaths.isEmpty else {
            return false
        }
        let prompt = summary.prompt.lowercased()
        let result = (summary.resultMessage ?? "").lowercased()
        let asksToOpen = ["open", "show", "reveal", "launch", "visit"].contains { prompt.contains($0) }
        let didOpen = result.hasPrefix("opened ") || result.hasPrefix("revealed ") || result.hasPrefix("launched ")
        return asksToOpen && didOpen
    }

    private var canContinueWithResult: Bool {
        summary.succeeded
    }

    @ViewBuilder
    private var actionRow: some View {
        HStack(spacing: 8) {
            if canContinueWithResult {
                inlineFollowUpField
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.bottom, 14)
    }

    private var inlineFollowUpField: some View {
        HStack(spacing: 9) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.primaryLight)

            TextField("Ask follow-up...", text: $followUpDraft)
                .textFieldStyle(.plain)
                .font(DesignTokens.Typography.body(12.5, weight: .medium))
                .foregroundStyle(DesignTokens.Colors.n900)
                .tint(DesignTokens.Colors.primaryLight)
                .focused($isFollowUpFocused)
                .onSubmit(submitFollowUp)

            Button(action: submitFollowUp) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 22, height: 22)
                    .foregroundStyle(DesignTokens.Colors.n900)
                    .background(DesignTokens.Colors.primary, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.48 : 1)
            .help("Run follow-up")
        }
        .padding(.leading, 12)
        .padding(.trailing, 7)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(.ultraThinMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .stroke(isFollowUpFocused ? DesignTokens.Colors.primary.opacity(0.42) : DesignTokens.Colors.primary.opacity(0.22), lineWidth: 0.5)
        )
    }

    private func submitFollowUp() {
        let draft = followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty else { return }
        onSubmitFollowUp(draft)
        followUpDraft = ""
    }

    private var statusColor: Color {
        switch summary.verificationStatus {
        case .passed:
            DesignTokens.Colors.success
        case .cancelled:
            DesignTokens.Colors.warning
        case .failed, .notRun:
            DesignTokens.Colors.warning
        }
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

    @ViewBuilder
    private var artifactRow: some View {
        HStack(spacing: 12) {
            if let url = primaryArtifact {
                VStack(alignment: .leading, spacing: 3) {
                    Text(url.lastPathComponent)
                        .font(DesignTokens.Typography.mono(11.5))
                        .foregroundStyle(DesignTokens.Colors.n700)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(url.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(DesignTokens.Typography.mono(10.5))
                        .foregroundStyle(DesignTokens.Colors.n500)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                revealButton(for: url)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.lg)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private func revealButton(for url: URL) -> some View {
        Button {
            onReveal(url)
        } label: {
            HStack(spacing: 8) {
                Text("Reveal")
                    .font(DesignTokens.Typography.body(12, weight: .medium))
                Text("open")
                    .font(DesignTokens.Typography.mono(10))
                    .foregroundStyle(DesignTokens.Colors.success.opacity(0.85))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        RoundedRectangle(cornerRadius: 3.5)
                            .fill(DesignTokens.Colors.success.opacity(0.10))
                    )
            }
            .foregroundStyle(Color(hex: "#34D399"))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .background(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .fill(DesignTokens.Colors.success.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.md)
                .stroke(DesignTokens.Colors.success.opacity(0.32), lineWidth: 0.5)
        )
    }

    private func animateIn() {
        // Check icon scale-pop
        withAnimation(.timingCurve(0.34, 1.6, 0.64, 1, duration: 0.52).delay(0.12)) {
            checkScale = 1
            checkOpacity = 1
        }
        // Check stroke-draw
        withAnimation(.timingCurve(0.65, 0, 0.35, 1, duration: 0.48).delay(0.32)) {
            checkProgress = 1
        }
        // Green-wash glow
        withAnimation(.easeOut(duration: 1.2).delay(0.1)) {
            glowOpacity = 0.6
        }
        withAnimation(.easeOut(duration: 0.8).delay(1.0)) {
            glowOpacity = 0.25
        }
    }

    private func humanReadable(_ text: String) -> String {
        text
            .replacingOccurrences(of: "PlanningClarification", with: "Needs review")
            .replacingOccurrences(of: "Intent + Plan", with: "Resolve request")
            .replacingOccurrences(of: "YOLO", with: "fast run")
            .replacingOccurrences(of: "tool_id", with: "tool")
            .replacingOccurrences(of: "toolID", with: "tool")
            .replacingOccurrences(of: "_", with: " ")
    }
}

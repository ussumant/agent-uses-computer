//
//  FloatingBarView.swift
//  AgentUsesComputer
//
//  Top-level switcher: renders the right child view based on BarStateMachine.state.
//

import AppKit
import SwiftUI

struct FloatingBarView: View {
    @ObservedObject var bar: BarStateMachine
    var onReveal: (URL) -> Void = { _ in }
    var onOpenPanel: () -> Void = {}
    var onContentSizeChange: (CGSize) -> Void = { _ in }

    var body: some View {
        ZStack {
            currentContent
                .id(transitionIdentity)
                .transition(barTransition)
        }
        .fixedSize()
        .animation(DesignTokens.AnimationToken.barMorph, value: transitionIdentity)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: FloatingBarContentSizeKey.self, value: proxy.size)
            }
        )
        .onPreferenceChange(FloatingBarContentSizeKey.self) { size in
            onContentSizeChange(size)
        }
        .background(
            EscapeKeyMonitor(
                isEnabled: handlesEscape,
                onEscape: { bar.hide() }
            )
            .frame(width: 0, height: 0)
        )
    }

    @ViewBuilder
    private var currentContent: some View {
        switch bar.state {
        case .minimised:
            minimisedPill
        case .idle:
            IdleBarView(
                prompt: $bar.prompt,
                preparedTask: nil,
                reviewReason: nil,
                clarificationOptions: [],
                activeContextItem: bar.activeContextItem,
                activeTaskThread: bar.activeTaskThread,
                isFollowUpMode: bar.isFollowUpMode,
                yoloModeEnabled: $bar.yoloModeEnabled,
                onSubmit: { bar.submit() },
                onSubmitFollowUp: { bar.submitFollowUp() },
                onDetachActiveContext: { bar.detachActiveContext() },
                onCloseTaskThread: { bar.closeTaskThread() },
                onRunAnyway: { bar.runAnyway() },
                onDismiss: { bar.hide() },
                onOpenPanel: onOpenPanel
            )
        case .understanding:
            RunningPillView(
                stage: 0,
                totalStages: 1,
                stageLabels: ["Understanding"],
                events: [],
                elapsedSeconds: bar.elapsedSeconds,
                onCancel: { bar.cancel() }
            )
        case .planned(let task):
            IdleBarView(
                prompt: $bar.prompt,
                preparedTask: task,
                reviewReason: nil,
                clarificationOptions: [],
                activeContextItem: bar.activeContextItem,
                activeTaskThread: bar.activeTaskThread,
                isFollowUpMode: bar.isFollowUpMode,
                yoloModeEnabled: $bar.yoloModeEnabled,
                onSubmit: { bar.submit() },
                onSubmitFollowUp: { bar.submitFollowUp() },
                onDetachActiveContext: { bar.detachActiveContext() },
                onCloseTaskThread: { bar.closeTaskThread() },
                onRunAnyway: { bar.runAnyway() },
                onDismiss: { bar.hide() },
                onOpenPanel: onOpenPanel
            )
        case .needsReview(let task, let reason):
            IdleBarView(
                prompt: $bar.prompt,
                preparedTask: task,
                reviewReason: reason,
                clarificationOptions: clarificationOptions(for: task),
                activeContextItem: bar.activeContextItem,
                activeTaskThread: bar.activeTaskThread,
                isFollowUpMode: bar.isFollowUpMode,
                yoloModeEnabled: $bar.yoloModeEnabled,
                onSubmit: { bar.submit() },
                onSubmitFollowUp: { bar.submitFollowUp() },
                onDetachActiveContext: { bar.detachActiveContext() },
                onCloseTaskThread: { bar.closeTaskThread() },
                onRunAnyway: { bar.runAnyway() },
                onDismiss: { bar.hide() },
                onOpenPanel: onOpenPanel,
                onClarify: { bar.applyClarification($0) }
            )
        case .permissionRequired(let task, let event):
            permissionRequiredPill(task: task, event: event)
        case .running(let stage, let total, let labels, let events):
            RunningPillView(
                stage: stage,
                totalStages: total,
                stageLabels: labels,
                events: events,
                elapsedSeconds: bar.elapsedSeconds,
                onCancel: { bar.cancel() },
                onOpenPanel: onOpenPanel
            )
        case .previewReady(let preview):
            previewReadyPill(preview: preview)
        case .done(let summary):
            DoneBarView(
                summary: summary,
                taskThread: bar.activeTaskThread,
                onReveal: onReveal,
                onSubmitFollowUp: { draft in
                    bar.askFollowUp(draft: draft)
                    bar.submitFollowUp()
                },
                onCloseTaskThread: { bar.closeTaskThread() },
                onDismiss: { bar.hide() }
            )
        case .refused(let prompt, let reason):
            RefusedBarView(
                prompt: prompt,
                reason: reason,
                suggestedPrompt: bar.suggestedPrompt(from: reason),
                savedTo: nil, // future: refused-tasks log location
                onEdit: { bar.edit(prompt: prompt) },
                onUseSuggestion: { bar.useSuggestion(from: reason, fallback: prompt) },
                onDismiss: { bar.hide() }
            )
        }
    }

    private var transitionIdentity: String {
        switch bar.state {
        case .minimised:
            return "minimised"
        case .idle:
            return "idle"
        case .understanding:
            return "understanding"
        case .planned(let task):
            return "planned-\(task.id)"
        case .needsReview(let task, let reason):
            return "needs-review-\(task.id)-\(reason)"
        case .permissionRequired(let task, let event):
            return "permission-\(task.id)-\(event.id)"
        case .running(let stage, let total, let labels, _):
            return "running-\(stage)-\(total)-\(labels.joined(separator: "|"))"
        case .previewReady(let preview):
            return "preview-\(preview.id)"
        case .done(let summary):
            return "done-\(summary.id)"
        case .refused(let prompt, let reason):
            return "refused-\(prompt)-\(reason)"
        }
    }

    private var barTransition: AnyTransition {
        .asymmetric(
            insertion: .scale(scale: 0.96, anchor: .center).combined(with: .opacity),
            removal: .scale(scale: 0.98, anchor: .center).combined(with: .opacity)
        )
    }

    private var handlesEscape: Bool {
        if case .minimised = bar.state { return false }
        return true
    }

    private func clarificationOptions(for task: PreparedTask) -> [ClarificationOption] {
        Array((task.clarificationRequest?.options ?? []).prefix(4))
    }

    @ViewBuilder
    private func permissionRequiredPill(task: PreparedTask, event: TaskEvent) -> some View {
        let recipient = event.metadata["local.recipient"] ?? "recipient"
        let app = event.metadata["local.targetApp"] ?? "Messages"
        let body = event.metadata["local.messageBody"] ?? event.message

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "checklist.unchecked")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.primaryLight)

                Text("Permission needed")
                    .font(DesignTokens.Typography.body(13, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.n700)

                Text(task.prompt)
                    .font(DesignTokens.Typography.body(13, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.n900)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                Button {
                    onOpenPanel()
                } label: {
                    Label("Open window", systemImage: "arrow.up.right.square")
                        .font(DesignTokens.Typography.body(11.5, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.n700)
                .background(DesignTokens.Colors.backgroundSurface.opacity(0.62), in: Capsule())
                .overlay(Capsule().stroke(DesignTokens.Colors.borderSubtle, lineWidth: 0.5))
                .help("Open the full auc window")

                Button {
                    bar.hide()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.n500)
            }

            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(DesignTokens.Colors.warning.opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(DesignTokens.Colors.warning)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Send via \(app) to \(recipient)?")
                        .font(DesignTokens.Typography.body(18, weight: .bold))
                        .foregroundStyle(DesignTokens.Colors.n900)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(body)
                        .font(DesignTokens.Typography.body(13))
                        .foregroundStyle(DesignTokens.Colors.n600)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .textSelection(.enabled)
                }

                Spacer(minLength: 0)

                Button {
                    bar.cancelPermission()
                } label: {
                    Text("Cancel")
                        .font(DesignTokens.Typography.body(12.5, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.n700)
                .background(DesignTokens.Colors.backgroundSurface.opacity(0.72), in: Capsule())
                .overlay(Capsule().stroke(DesignTokens.Colors.borderSubtle, lineWidth: 0.5))

                Button {
                    bar.confirmPermission()
                } label: {
                    Label("Send", systemImage: "checkmark")
                        .font(DesignTokens.Typography.body(12.5, weight: .bold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DesignTokens.Colors.backgroundVoid)
                .background(DesignTokens.Colors.success, in: Capsule())
                .shadow(color: DesignTokens.Colors.success.opacity(0.22), radius: 10)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(width: 612)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 28)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.82))
                RoundedRectangle(cornerRadius: 28)
                    .fill(.ultraThinMaterial)
                    .opacity(0.88)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28)
                .stroke(DesignTokens.Colors.warning.opacity(0.32), lineWidth: 0.8)
        )
    }

    @ViewBuilder
    private var minimisedPill: some View {
        Button {
            bar.show()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.primaryLight)

                Text("auc")
                    .font(DesignTokens.Typography.body(11.5, weight: .bold))
                    .foregroundStyle(DesignTokens.Colors.n900)

                Circle()
                    .fill(DesignTokens.Colors.success)
                    .frame(width: 5.5, height: 5.5)
            }
            .frame(width: 138, height: 22)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.55))
            )
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(.ultraThinMaterial)
                    .opacity(0.6)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func previewReadyPill(preview: ExtractionPreview) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "tablecells")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(DesignTokens.Colors.primaryLight)

            VStack(alignment: .leading, spacing: 2) {
                Text("CSV preview ready")
                    .font(DesignTokens.Typography.body(13, weight: .semibold))
                    .foregroundStyle(DesignTokens.Colors.n900)
                Text("\(preview.rows.count)/\(preview.requestedCount) rows extracted. Check details before saving.")
                    .font(DesignTokens.Typography.body(11))
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button("Details") {
                onOpenPanel()
            }
            .buttonStyle(.plain)
            .font(DesignTokens.Typography.body(11, weight: .semibold))
            .foregroundStyle(DesignTokens.Colors.primaryLight)
        }
        .padding(.horizontal, 18)
        .frame(width: 540, height: 64)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 24)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.78))
                RoundedRectangle(cornerRadius: 24)
                    .fill(.ultraThinMaterial)
                    .opacity(0.85)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24)
                .stroke(DesignTokens.Colors.borderMedium, lineWidth: 0.5)
        )
    }
}

private struct FloatingBarContentSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

private struct EscapeKeyMonitor: NSViewRepresentable {
    let isEnabled: Bool
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.update(isEnabled: isEnabled, onEscape: onEscape)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.update(isEnabled: isEnabled, onEscape: onEscape)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        private var monitor: Any?
        private var isEnabled = false
        private var onEscape: () -> Void = {}

        func update(isEnabled: Bool, onEscape: @escaping () -> Void) {
            self.isEnabled = isEnabled
            self.onEscape = onEscape

            if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self else { return event }
                    guard self.isEnabled, event.keyCode == 53 else { return event }
                    self.onEscape()
                    return nil
                }
            }
        }

        func stop() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            stop()
        }
    }
}

struct CommandReturnMonitor: NSViewRepresentable {
    let isEnabled: Bool
    let onCommandReturn: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.update(isEnabled: isEnabled, onCommandReturn: onCommandReturn)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.update(isEnabled: isEnabled, onCommandReturn: onCommandReturn)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class Coordinator {
        private var monitor: Any?
        private var isEnabled = false
        private var onCommandReturn: () -> Void = {}

        func update(isEnabled: Bool, onCommandReturn: @escaping () -> Void) {
            self.isEnabled = isEnabled
            self.onCommandReturn = onCommandReturn

            if monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self else { return event }
                    let isReturn = event.keyCode == 36 || event.keyCode == 76
                    guard self.isEnabled, isReturn, event.modifierFlags.contains(.command) else { return event }
                    self.onCommandReturn()
                    return nil
                }
            }
        }

        func stop() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            stop()
        }
    }
}

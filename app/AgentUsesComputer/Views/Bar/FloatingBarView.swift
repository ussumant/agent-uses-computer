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
                onSubmit: { bar.submit() },
                onDismiss: { bar.hide() },
                onOpenPanel: onOpenPanel
            )
        case .understanding:
            RunningPillView(
                stage: 0,
                totalStages: 1,
                stageLabels: ["Understanding"],
                elapsedSeconds: bar.elapsedSeconds,
                onCancel: { bar.cancel() }
            )
        case .planned(let task):
            IdleBarView(
                prompt: $bar.prompt,
                preparedTask: task,
                reviewReason: nil,
                clarificationOptions: [],
                onSubmit: { bar.submit() },
                onDismiss: { bar.hide() },
                onOpenPanel: onOpenPanel
            )
        case .needsReview(let task, let reason):
            IdleBarView(
                prompt: $bar.prompt,
                preparedTask: task,
                reviewReason: reason,
                clarificationOptions: clarificationOptions(for: task),
                onSubmit: { bar.submit() },
                onDismiss: { bar.hide() },
                onOpenPanel: onOpenPanel,
                onClarify: { bar.applyClarification($0) }
            )
        case .running(let stage, let total, let labels):
            RunningPillView(
                stage: stage,
                totalStages: total,
                stageLabels: labels,
                elapsedSeconds: bar.elapsedSeconds,
                onCancel: { bar.cancel() }
            )
        case .previewReady(let preview):
            previewReadyPill(preview: preview)
        case .done(let summary):
            DoneBarView(
                summary: summary,
                onReveal: onReveal,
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
        case .running(let stage, let total, let labels):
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
        Array((task.clarificationRequest?.options ?? []).prefix(3))
    }

    @ViewBuilder
    private var minimisedPill: some View {
        Button {
            bar.show()
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(DesignTokens.Colors.primaryLight.opacity(0.6))
                    .frame(width: 5, height: 5)
            }
            .frame(width: 56, height: 18)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(DesignTokens.Colors.backgroundElevated.opacity(0.55))
            )
            .background(
                RoundedRectangle(cornerRadius: 9)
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
                Text("\(preview.rows.count)/\(preview.requestedCount) rows extracted. Review in the full panel before saving.")
                    .font(DesignTokens.Typography.body(11))
                    .foregroundStyle(DesignTokens.Colors.n600)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button("Open panel") {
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

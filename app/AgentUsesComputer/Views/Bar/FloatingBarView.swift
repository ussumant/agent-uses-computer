//
//  FloatingBarView.swift
//  AgentUsesComputer
//
//  Top-level switcher: renders the right child view based on BarStateMachine.state.
//

import SwiftUI

struct FloatingBarView: View {
    @ObservedObject var bar: BarStateMachine
    var onReveal: (URL) -> Void = { _ in }

    var body: some View {
        Group {
            switch bar.state {
            case .minimised:
                minimisedPill
            case .idle:
                IdleBarView(
                    prompt: $bar.prompt,
                    preparedTask: nil,
                    onSubmit: { bar.submit() },
                    onDismiss: { bar.hide() }
                )
            case .planned(let task):
                IdleBarView(
                    prompt: $bar.prompt,
                    preparedTask: task,
                    onSubmit: { bar.submit() },
                    onDismiss: { bar.hide() }
                )
            case .running(let stage, let total):
                RunningPillView(
                    stage: stage,
                    totalStages: total,
                    stageLabels: stageLabels(),
                    elapsedSeconds: bar.elapsedSeconds,
                    onCancel: { bar.cancel() }
                )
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
                    savedTo: nil // future: refused-tasks log location
                )
            }
        }
        .animation(DesignTokens.AnimationToken.spring, value: bar.state)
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

    private func stageLabels() -> [String] {
        // Pull from the prepared task on the underlying model — TODO: thread through bar state machine
        if case .running = bar.state {
            return ["Scanning files", "Creating zip", "Verifying"]
        }
        return []
    }
}

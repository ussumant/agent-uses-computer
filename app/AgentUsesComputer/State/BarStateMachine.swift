//
//  BarStateMachine.swift
//  AgentUsesComputer
//
//  Derives a clean enum-based state for the floating bar from AgentPanelModel's
//  granular @Published properties. The bar SwiftUI views switch on this enum
//  instead of inspecting a half-dozen optional properties on the model.
//

import Foundation
import Combine
import SwiftUI

enum BarState: Equatable {
    case minimised
    case idle
    case understanding(prompt: String)
    case planned(PreparedTask)
    case needsReview(PreparedTask, reason: String)
    case running(stage: Int, total: Int, labels: [String])
    case previewReady(ExtractionPreview)
    case done(TaskRunSummary)
    case refused(prompt: String, reason: String)

    static func == (lhs: BarState, rhs: BarState) -> Bool {
        switch (lhs, rhs) {
        case (.minimised, .minimised): return true
        case (.idle, .idle):           return true
        case let (.understanding(a), .understanding(b)):
            return a == b
        case let (.planned(a), .planned(b)):
            return a.id == b.id
        case let (.needsReview(a, reasonA), .needsReview(b, reasonB)):
            return a.id == b.id && reasonA == reasonB
        case let (.running(s1, t1, labels1), .running(s2, t2, labels2)):
            return s1 == s2 && t1 == t2 && labels1 == labels2
        case let (.previewReady(a), .previewReady(b)):
            return a.id == b.id
        case let (.done(a), .done(b)):
            return a.id == b.id
        case let (.refused(p1, r1), .refused(p2, r2)):
            return p1 == p2 && r1 == r2
        default: return false
        }
    }
}

@MainActor
final class BarStateMachine: ObservableObject {
    @Published private(set) var state: BarState = .minimised
    @Published private(set) var elapsedSeconds: Double = 0
    @Published var prompt: String = ""

    /// Set when running starts, drives the elapsed counter.
    private var runStartedAt: Date?
    private var elapsedTimer: Timer?

    private let model: AgentPanelModel
    private var cancellables: Set<AnyCancellable> = []

    /// Auto-dismiss back to minimised after Done state holds for this long.
    var autoDismissAfter: TimeInterval = 4.0
    private var autoDismissTask: Task<Void, Never>?

    init(model: AgentPanelModel) {
        self.model = model
        bind()
    }

    // MARK: - Public actions (called from views/hotkey)

    func show() {
        cancelAutoDismiss()
        if case .minimised = state { state = .idle }
    }

    func hide() {
        cancelAutoDismiss()
        state = .minimised
        prompt = ""
    }

    /// Submit the typed prompt through the same frictionless path as the full panel.
    func submit() {
        let draft = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !draft.isEmpty else { return }

        model.prompt = draft
        model.submitPrompt()
    }

    /// Cancel the current prepare/run/save operation.
    func cancel() {
        model.cancelCurrentRun()
    }

    func edit(prompt originalPrompt: String) {
        cancelAutoDismiss()
        prompt = originalPrompt
        model.reset()
        state = .idle
    }

    func useSuggestion(from reason: String, fallback originalPrompt: String) {
        let suggestedPrompt = suggestedPrompt(from: reason) ?? originalPrompt
        edit(prompt: suggestedPrompt)
    }

    func applyClarification(_ option: ClarificationOption) {
        model.applyClarification(option)
        prompt = model.prompt
    }

    func suggestedPrompt(from reason: String) -> String? {
        guard let range = reason.range(of: "Try:", options: [.caseInsensitive]) else {
            return nil
        }
        let suggestion = reason[range.upperBound...]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return suggestion.isEmpty ? nil : suggestion
    }

    // MARK: - Combine bindings

    private func bind() {
        // Recompute state from model's published properties
        Publishers.CombineLatest4(
            model.$preparedTask,
            model.$events,
            model.$runSummary,
            model.$errorMessage
        )
        .combineLatest(model.$isPreparing, model.$isRunning, model.$extractionPreview)
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            self?.recomputeState()
        }
        .store(in: &cancellables)
    }

    private func recomputeState() {
        // If we're explicitly minimised and nothing is running, stay minimised.
        if case .minimised = state,
           !model.isPreparing,
           !model.isRunning,
           model.preparedTask == nil,
           model.runSummary == nil,
           model.errorMessage == nil,
           model.extractionPreview == nil {
            return
        }

        if model.isPreparing {
            transition(to: .understanding(prompt: model.prompt))
            startElapsedTickerIfNeeded()
            return
        }

        if let err = model.errorMessage, model.preparedTask == nil {
            transition(to: .refused(prompt: model.prompt, reason: err))
            return
        }

        if let summary = model.runSummary {
            transition(to: .done(summary))
            scheduleAutoDismiss()
            return
        }

        if let preview = model.extractionPreview, !model.isRunning {
            transition(to: .previewReady(preview))
            return
        }

        if model.isRunning {
            let labels = runningStageLabels()
            let stages = max(labels.count, 1)
            let stage = currentStageIndex()
            transition(to: .running(stage: stage, total: stages, labels: labels))
            startElapsedTickerIfNeeded()
            return
        }

        if let task = model.preparedTask {
            if task.isExecutable && !task.needsClarification {
                transition(to: .planned(task))
            } else {
                transition(to: .needsReview(task, reason: reviewReason(for: task)))
            }
            return
        }

        if case .idle = state { return }
        if case .minimised = state { return }
        transition(to: .idle)
    }

    private func runningStageLabels() -> [String] {
        if let labels = model.preparedTask?.stageLabels, !labels.isEmpty {
            return labels
        }
        if model.isPreparing {
            return ["Understand request"]
        }
        return ["Working", "Verify"]
    }

    private func currentStageIndex() -> Int {
        guard let task = model.preparedTask else { return 0 }
        let labels = task.stageLabels.map { $0.lowercased() }
        // Find the most recent stageChanged event
        let lastStage = model.events
            .reversed()
            .first(where: { $0.kind == .stageChanged && $0.stage != nil })?
            .stage?.lowercased()
        guard let lastStage, let idx = labels.firstIndex(of: lastStage) else { return 0 }
        return idx
    }

    private func reviewReason(for task: PreparedTask) -> String {
        if let request = task.clarificationRequest {
            return request.title
        }
        if let analysis = task.intentAnalysis {
            if !analysis.missingSlots.isEmpty {
                return humanMissingSlotMessage(analysis.missingSlots)
            }
            if analysis.recommendedAction == .clarify {
                return "Needs clarification in the full panel."
            }
            if analysis.riskLevel == .high || analysis.riskLevel == .blocked {
                return "Blocked by the safety model."
            }
            if analysis.confidenceBand != .high {
                return "Needs review before running."
            }
        }
        return task.safetyWarnings.first ?? "Open the full panel to review this plan."
    }

    private func humanMissingSlotMessage(_ slots: [String]) -> String {
        let labels = slots.map(humanMissingSlotLabel)
        if labels.count == 1, let first = labels.first {
            return "Needs \(first)."
        }
        return "Needs \(labels.joined(separator: ", "))."
    }

    private func humanMissingSlotLabel(_ slot: String) -> String {
        switch slot {
        case "trackQuery":
            return "a song name"
        case "folderPath", "folder", "path":
            return "a folder path"
        case "count":
            return "how many items"
        case "app":
            return "an app name"
        default:
            return splitCamelCase(slot).lowercased()
        }
    }

    private func splitCamelCase(_ value: String) -> String {
        value.replacingOccurrences(
            of: "([a-z0-9])([A-Z])",
            with: "$1 $2",
            options: .regularExpression
        )
    }

    private func transition(to new: BarState) {
        guard new != state else { return }
        state = new
        if case .running = new {
            // ensure elapsed ticker running
        } else {
            stopElapsedTicker()
        }
    }

    // MARK: - Elapsed ticker

    private func startElapsedTickerIfNeeded() {
        if runStartedAt == nil { runStartedAt = Date() }
        if elapsedTimer == nil {
            elapsedTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let start = self.runStartedAt else { return }
                    self.elapsedSeconds = Date().timeIntervalSince(start)
                }
            }
        }
    }

    private func stopElapsedTicker() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        runStartedAt = nil
        elapsedSeconds = 0
    }

    // MARK: - Auto-dismiss after Done

    private func scheduleAutoDismiss() {
        cancelAutoDismiss()
        autoDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((self?.autoDismissAfter ?? 4.0) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if case .done = self.state { self.hide() }
        }
    }

    private func cancelAutoDismiss() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
    }
}

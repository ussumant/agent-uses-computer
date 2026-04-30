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
    case minimised                                // tiny pill, no chrome
    case idle                                     // input only (Spotlight-style)
    case planned(PreparedTask)                    // input + inline preview row
    case running(stage: Int, total: Int)          // peripheral pill with progress ring
    case done(TaskRunSummary)                     // celebration with check + Reveal
    case refused(prompt: String, reason: String)  // amber, with Saved-to path

    static func == (lhs: BarState, rhs: BarState) -> Bool {
        switch (lhs, rhs) {
        case (.minimised, .minimised): return true
        case (.idle, .idle):           return true
        case let (.planned(a), .planned(b)):
            return a.id == b.id
        case let (.running(s1, t1), .running(s2, t2)):
            return s1 == s2 && t1 == t2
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
    var autoDismissAfter: TimeInterval = 2.5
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

    /// Submit the typed prompt — model.prepare() then model.runPreparedTask() if matched.
    func submit() {
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // If we're already in planned state and the user pressed ⌘↩, run.
        // Otherwise prepare first.
        if case .planned = state, model.canRun {
            model.runPreparedTask()
            return
        }

        model.prompt = prompt
        model.prepare()
    }

    /// Cancel a running task (best-effort: clears local state; engine cancellation TBD).
    func cancel() {
        // V1 engine doesn't expose run cancellation; we just minimise.
        // M2 will plumb cancellation through AgentRunner.
        hide()
    }

    // MARK: - Combine bindings

    private func bind() {
        // Two-way bind prompt
        model.$prompt
            .receive(on: DispatchQueue.main)
            .sink { [weak self] new in
                guard let self else { return }
                if self.prompt != new { self.prompt = new }
            }
            .store(in: &cancellables)

        $prompt
            .receive(on: DispatchQueue.main)
            .sink { [weak self] new in
                guard let self else { return }
                if self.model.prompt != new { self.model.prompt = new }
            }
            .store(in: &cancellables)

        // Recompute state from model's published properties
        Publishers.CombineLatest4(
            model.$preparedTask,
            model.$events,
            model.$runSummary,
            model.$errorMessage
        )
        .combineLatest(model.$isRunning)
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in
            self?.recomputeState()
        }
        .store(in: &cancellables)
    }

    private func recomputeState() {
        // If we're explicitly minimised and nothing is running, stay minimised.
        if case .minimised = state, !model.isRunning, model.preparedTask == nil, model.runSummary == nil, model.errorMessage == nil {
            return
        }

        // 1. Refusal — error message present, no prepared task
        if let err = model.errorMessage, model.preparedTask == nil {
            transition(to: .refused(prompt: model.prompt, reason: err))
            return
        }

        // 2. Done — runSummary present
        if let summary = model.runSummary {
            transition(to: .done(summary))
            scheduleAutoDismiss()
            return
        }

        // 3. Running — currently running OR has events without final summary
        if model.isRunning {
            let stages = model.preparedTask?.stageLabels.count ?? 3
            let stage = currentStageIndex()
            transition(to: .running(stage: stage, total: stages))
            startElapsedTickerIfNeeded()
            return
        }

        // 4. Planned — preparedTask present, not running yet
        if let task = model.preparedTask {
            transition(to: .planned(task))
            return
        }

        // 5. Otherwise idle (visible Spotlight)
        if case .idle = state { return }
        if case .minimised = state { return }
        transition(to: .idle)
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
            try? await Task.sleep(nanoseconds: UInt64((self?.autoDismissAfter ?? 2.5) * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            if case .done = self.state { self.hide() }
        }
    }

    private func cancelAutoDismiss() {
        autoDismissTask?.cancel()
        autoDismissTask = nil
    }
}

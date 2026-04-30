import Foundation

public enum TaskStageStatus: String, Codable, Equatable {
    case pending
    case running
    case passed
    case failed
}

public struct TaskStageState: Identifiable, Codable, Equatable {
    public let id: String
    public let label: String
    public let status: TaskStageStatus

    public init(label: String, status: TaskStageStatus) {
        self.id = label
        self.label = label
        self.status = status
    }

    public static func states(labels: [String], events: [TaskEvent]) -> [TaskStageState] {
        guard !labels.isEmpty else { return [] }

        var statuses = Array(repeating: TaskStageStatus.pending, count: labels.count)

        func index(for stage: String?) -> Int? {
            guard let stage else { return nil }
            return labels.firstIndex { $0.caseInsensitiveCompare(stage) == .orderedSame }
        }

        func markPreviousRunningAsPassed(before index: Int) {
            for previous in 0..<index where statuses[previous] == .running {
                statuses[previous] = .passed
            }
        }

        for event in events {
            switch event.kind {
            case .stageChanged, .progress, .log:
                guard let current = index(for: event.stage) else { continue }
                markPreviousRunningAsPassed(before: current)
                if statuses[current] == .pending {
                    statuses[current] = .running
                }
            case .verificationPassed:
                if let current = index(for: event.stage) {
                    for position in 0...current where statuses[position] != .failed {
                        statuses[position] = .passed
                    }
                } else {
                    for position in statuses.indices where statuses[position] != .failed {
                        statuses[position] = .passed
                    }
                }
            case .verificationFailed:
                if let current = index(for: event.stage) {
                    statuses[current] = .failed
                } else if let running = statuses.firstIndex(of: .running) {
                    statuses[running] = .failed
                }
            case .cancelled:
                let indexToFail = statuses.firstIndex(of: .running)
                    ?? statuses.firstIndex(of: .pending)
                    ?? statuses.indices.last
                if let indexToFail {
                    statuses[indexToFail] = .failed
                }
            case .completed:
                if event.stage == "complete" {
                    for position in statuses.indices where statuses[position] != .failed {
                        statuses[position] = .passed
                    }
                } else if event.stage == "failed", !statuses.contains(.failed) {
                    let indexToFail = statuses.firstIndex(of: .running)
                        ?? statuses.firstIndex(of: .pending)
                        ?? statuses.indices.last
                    if let indexToFail {
                        statuses[indexToFail] = .failed
                    }
                }
            case .started:
                continue
            }
        }

        return zip(labels, statuses).map { label, status in
            TaskStageState(label: label, status: status)
        }
    }
}

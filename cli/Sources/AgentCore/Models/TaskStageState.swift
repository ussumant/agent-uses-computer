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
            let normalizedStage = normalize(stage)
            return labels.firstIndex {
                $0.caseInsensitiveCompare(stage) == .orderedSame
                    || normalize($0) == normalizedStage
            }
        }

        func markPreviousRunningAsPassed(before index: Int) {
            for previous in 0..<index where statuses[previous] == .running {
                statuses[previous] = .passed
            }
        }

        for event in events {
            switch event.kind {
            case .stageChanged, .progress, .log, .answer, .confirmationRequired, .contextUpdated:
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

    private static func normalize(_ stage: String) -> String {
        let mapped: String
        switch stage {
        case "context.resolveReference", "context_resolveReference":
            mapped = "Use current context"
        case "document.verifyPdf", "document_verifyPdf":
            mapped = "Check PDF"
        case "document.extractText", "document.extractPdfText", "document_extractText", "file.readText", "file_readText":
            mapped = "Read document"
        case "document.summarize", "document_summarize":
            mapped = "Write answer"
        case "document.queryPdfText", "document.queryText", "document_queryText":
            mapped = "Answer from evidence"
        case "answer.respond", "answer_respond":
            mapped = "Show answer"
        case "file.findLatest", "file_findLatest":
            mapped = "Find latest file"
        case "file.importLocal", "file_importLocal":
            mapped = "Import file"
        case "file.open", "file_open":
            mapped = "Open file"
        case "file.search", "file_search":
            mapped = "Find matching file"
        case "file.count", "file_count":
            mapped = "Count files"
        case "file.stat", "file_stat":
            mapped = "Check file"
        case "folder.list", "folder_list":
            mapped = "List folder"
        case "artifact.writeCsv", "artifact_writeCsv":
            mapped = "Save CSV"
        case "browser.search", "browser_search":
            mapped = "Search web"
        case "browser.extractLinks", "browser_extractLinks":
            mapped = "Find links"
        case "browser.open", "browser_open":
            mapped = "Open webpage"
        case "browser.download", "browser_download", "web.download", "web_download":
            mapped = "Download file"
        case "app.open", "app_open":
            mapped = "Open app"
        case "message.prepareSend", "message_prepareSend":
            mapped = "Prepare message"
        case "mail.prepareSend", "mail_prepareSend":
            mapped = "Prepare email"
        case "contact.search", "contact_search":
            mapped = "Find contact"
        case "document.convert", "document_convert":
            mapped = "Convert document"
        case "archive.zip", "archive_zip":
            mapped = "Create zip"
        case "verify_count":
            mapped = "Verify count"
        case "verify_open":
            mapped = "Verify opened"
        case "verify_result", "agent_verify":
            mapped = "Verify result"
        case "agent_plan":
            mapped = "Plan route"
        case "agent_execute":
            mapped = "Run action"
        case "confirm_send":
            mapped = "Confirm send"
        case "file.verifyExists", "file.verifyNonEmpty", "file_verifyExists", "file_verifyNonEmpty":
            mapped = "Check saved file"
        default:
            mapped = stage
        }
        return mapped
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }
}

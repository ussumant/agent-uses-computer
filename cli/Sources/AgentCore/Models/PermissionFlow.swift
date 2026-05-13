import Foundation

public enum PermissionKind: String, CaseIterable, Codable, Equatable, Identifiable {
    case accessibility
    case screenRecording
    case automation
    case contacts
    case managedFolders

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .accessibility:
            "Computer Use"
        case .screenRecording:
            "Screen Recording"
        case .automation:
            "Automation"
        case .contacts:
            "Contacts"
        case .managedFolders:
            "Files and Outputs"
        }
    }

    public var systemImage: String {
        switch self {
        case .accessibility:
            "cursorarrow.click"
        case .screenRecording:
            "rectangle.on.rectangle"
        case .automation:
            "applescript"
        case .contacts:
            "person.crop.circle.badge.magnifyingglass"
        case .managedFolders:
            "folder.badge.gearshape"
        }
    }
}

public enum PermissionFlowState: String, Codable, Equatable {
    case checking
    case ready
    case requesting
    case waiting
    case nudging
    case granted
    case failed
    case optionalSkipped
}

public enum PermissionFlowEvent: Equatable {
    case checkStarted
    case checkFinished(granted: Bool, message: String)
    case requestStarted(message: String)
    case waiting(message: String)
    case pollFinished(granted: Bool, attempt: Int, maxAttempts: Int, waitingMessage: String)
    case failed(message: String)
    case skipped(message: String)
}

public struct PermissionFlowItem: Identifiable, Codable, Equatable {
    public var id: PermissionKind { kind }
    public let kind: PermissionKind
    public let title: String
    public let systemImage: String
    public let isOptional: Bool
    public var state: PermissionFlowState
    public var detail: String
    public var lastCheckedAt: Date?

    public init(
        kind: PermissionKind,
        title: String? = nil,
        systemImage: String? = nil,
        isOptional: Bool,
        state: PermissionFlowState = .checking,
        detail: String,
        lastCheckedAt: Date? = nil
    ) {
        self.kind = kind
        self.title = title ?? kind.title
        self.systemImage = systemImage ?? kind.systemImage
        self.isOptional = isOptional
        self.state = state
        self.detail = detail
        self.lastCheckedAt = lastCheckedAt
    }

    public static func defaults(now: Date? = nil) -> [PermissionKind: PermissionFlowItem] {
        Dictionary(uniqueKeysWithValues: [
            PermissionFlowItem(
                kind: .managedFolders,
                isOptional: false,
                detail: "Required for local file tasks: read selected folders and write verified artifacts under managed outputs or approved user folders.",
                lastCheckedAt: now
            ),
            PermissionFlowItem(
                kind: .automation,
                isOptional: true,
                detail: "Needed when AUC controls Messages, Mail, Finder, or other apps after your explicit confirmation.",
                lastCheckedAt: now
            ),
            PermissionFlowItem(
                kind: .accessibility,
                isOptional: true,
                detail: "Needed for Computer Use actions such as clicking, typing, and controlling app UI.",
                lastCheckedAt: now
            ),
            PermissionFlowItem(
                kind: .screenRecording,
                isOptional: true,
                detail: "Needed when AUC observes the screen for UI understanding, screenshots, and OCR.",
                lastCheckedAt: now
            ),
            PermissionFlowItem(
                kind: .contacts,
                isOptional: true,
                detail: "Needed to resolve names to phone numbers or emails before Messages and Mail sends.",
                lastCheckedAt: now
            )
        ].map { ($0.kind, $0) })
    }

    public func applying(_ event: PermissionFlowEvent, now: Date) -> PermissionFlowItem {
        var next = self
        next.lastCheckedAt = now

        switch event {
        case .checkStarted:
            next.state = .checking

        case .checkFinished(let granted, let message):
            next.state = granted ? .granted : .ready
            next.detail = message

        case .requestStarted(let message):
            next.state = .requesting
            next.detail = message

        case .waiting(let message):
            next.state = .waiting
            next.detail = message

        case .pollFinished(let granted, let attempt, let maxAttempts, let waitingMessage):
            if granted {
                next.state = .granted
                next.detail = "Permission is granted and verified."
            } else if attempt >= maxAttempts - 1 {
                next.state = .nudging
                next.detail = waitingMessage
            } else {
                next.state = .waiting
                next.detail = waitingMessage
            }

        case .failed(let message):
            next.state = .failed
            next.detail = message

        case .skipped(let message):
            next.state = .optionalSkipped
            next.detail = message
        }

        return next
    }
}

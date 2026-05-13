import Foundation

public struct AgentEvidence: Codable, Equatable {
    public let kind: String
    public let summary: String
    public let sourceTool: String?
    public let data: [String: JSONValue]
    public let createdAt: Date

    public init(
        kind: String,
        summary: String,
        sourceTool: String? = nil,
        data: [String: JSONValue] = [:],
        createdAt: Date = Date()
    ) {
        self.kind = kind
        self.summary = summary
        self.sourceTool = sourceTool
        self.data = data
        self.createdAt = createdAt
    }
}

public struct AgentPendingApproval: Codable, Equatable {
    public let route: String
    public let title: String
    public let payload: [String: String]
    public let requestedAt: Date

    public init(route: String, title: String, payload: [String: String], requestedAt: Date = Date()) {
        self.route = route
        self.title = title
        self.payload = payload
        self.requestedAt = requestedAt
    }
}

public struct AgentEffect: Codable, Equatable {
    public let kind: String
    public let path: String?
    public let url: String?
    public let app: String?
    public let folder: String?
    public let recipient: String?
    public let body: String?
    public let count: Int?
    public let artifactKind: String?
    public let sourcePath: String?
    public let textRef: String?
    public let summary: String?
    public let topic: String?
    public let metadata: [String: JSONValue]

    public init(
        kind: String,
        path: String? = nil,
        url: String? = nil,
        app: String? = nil,
        folder: String? = nil,
        recipient: String? = nil,
        body: String? = nil,
        count: Int? = nil,
        artifactKind: String? = nil,
        sourcePath: String? = nil,
        textRef: String? = nil,
        summary: String? = nil,
        topic: String? = nil,
        metadata: [String: JSONValue] = [:]
    ) {
        self.kind = kind
        self.path = path
        self.url = url
        self.app = app
        self.folder = folder
        self.recipient = recipient
        self.body = body
        self.count = count
        self.artifactKind = artifactKind
        self.sourcePath = sourcePath
        self.textRef = textRef
        self.summary = summary
        self.topic = topic
        self.metadata = metadata
    }

    public static func openedFile(_ path: String) -> AgentEffect {
        AgentEffect(kind: "openedFile", path: path)
    }

    public static func openedApp(_ app: String) -> AgentEffect {
        AgentEffect(kind: "openedApp", app: app)
    }

    public static func openedURL(_ url: String) -> AgentEffect {
        AgentEffect(kind: "openedURL", url: url)
    }

    public static func readWebPage(url: String, textRef: String? = nil, title: String? = nil) -> AgentEffect {
        AgentEffect(kind: "readWebPage", url: url, textRef: textRef, summary: title)
    }

    public static func selectedFile(_ path: String) -> AgentEffect {
        AgentEffect(kind: "selectedFile", path: path)
    }

    public static func selectedFolder(_ path: String) -> AgentEffect {
        AgentEffect(kind: "selectedFolder", path: path, folder: path)
    }

    public static func createdArtifact(_ path: String, kind: String? = nil) -> AgentEffect {
        AgentEffect(kind: "createdArtifact", path: path, artifactKind: kind ?? URL(fileURLWithPath: path).pathExtension.lowercased())
    }

    public static func downloadedFile(url: String, path: String) -> AgentEffect {
        AgentEffect(kind: "downloadedFile", path: path, url: url, artifactKind: URL(fileURLWithPath: path).pathExtension.lowercased())
    }

    public static func countedFiles(folder: String, count: Int) -> AgentEffect {
        AgentEffect(kind: "countedFiles", path: folder, folder: folder, count: count)
    }

    public static func extractedText(sourcePath: String, textRef: String) -> AgentEffect {
        AgentEffect(kind: "extractedText", path: textRef, sourcePath: sourcePath, textRef: textRef)
    }

    public static func summarizedText(sourcePath: String?, summary: String) -> AgentEffect {
        AgentEffect(kind: "summarizedText", path: sourcePath, sourcePath: sourcePath, summary: summary)
    }

    public static func resolvedRecipient(_ recipient: String) -> AgentEffect {
        AgentEffect(kind: "resolvedRecipient", recipient: recipient)
    }

    public static func preparedSend(recipient: String, body: String) -> AgentEffect {
        AgentEffect(kind: "preparedSend", recipient: recipient, body: body)
    }

    public static func sentMessage(recipient: String, body: String) -> AgentEffect {
        AgentEffect(kind: "sentMessage", recipient: recipient, body: body)
    }
}

public struct AgentBlackboard: Codable, Equatable {
    public var activeFile: String?
    public var activeFolder: String?
    public var activeArtifact: String?
    public var activeURL: String?
    public var activeWebPage: String?
    public var activeRecipient: String?
    public var activeSummary: String?
    public var activeTopic: String?

    public init(contextItems: [RecentContextItem] = []) {
        for item in contextItems {
            apply(contextItem: item)
        }
    }

    public mutating func apply(effect: AgentEffect) {
        switch effect.kind {
        case "openedFile", "selectedFile":
            activeFile = effect.path
        case "selectedFolder", "countedFiles":
            activeFolder = effect.folder ?? effect.path
        case "createdArtifact", "downloadedFile":
            activeArtifact = effect.path
            if let path = effect.path {
                activeFile = path
            }
        case "openedURL":
            activeURL = effect.url
        case "readWebPage":
            activeURL = effect.url ?? activeURL
            activeWebPage = effect.textRef ?? effect.url ?? activeWebPage
        case "resolvedRecipient", "preparedSend", "sentMessage":
            activeRecipient = effect.recipient
        case "extractedText":
            activeFile = effect.sourcePath ?? activeFile
        case "summarizedText":
            activeSummary = effect.summary
            activeFile = effect.sourcePath ?? activeFile
        case "activeTopic":
            activeTopic = effect.topic ?? effect.summary
        default:
            break
        }
    }

    public mutating func apply(contextItem: RecentContextItem) {
        guard contextItem.isActive || contextItem.kind.canBecomeActiveContext else { return }
        switch contextItem.kind {
        case .file:
            activeFile = contextItem.path ?? contextItem.value
        case .folder:
            activeFolder = contextItem.path ?? contextItem.value
        case .artifact:
            activeArtifact = contextItem.path ?? contextItem.value
            activeFile = contextItem.path ?? contextItem.value
        case .recipient:
            activeRecipient = contextItem.value
        case .browserObservation:
            activeURL = contextItem.value
            if contextItem.supportedActions.contains(where: { $0.lowercased().contains("read") || $0.lowercased().contains("summarize") }) {
                activeWebPage = contextItem.value
            }
        case .extractedText, .queryResult, .records:
            break
        }
    }

    public var promptSummary: String {
        [
            activeFile.map { "activeFile=\($0)" },
            activeFolder.map { "activeFolder=\($0)" },
            activeArtifact.map { "activeArtifact=\($0)" },
            activeURL.map { "activeURL=\($0)" },
            activeWebPage.map { "activeWebPage=\($0)" },
            activeRecipient.map { "activeRecipient=\($0)" },
            activeSummary.map { "activeSummary=\(String($0.prefix(600)))" },
            activeTopic.map { "activeTopic=\($0)" }
        ].compactMap { $0 }.joined(separator: "\n")
    }

    public var contextItems: [RecentContextItem] {
        var items: [RecentContextItem] = []
        if let activeArtifact {
            let url = URL(fileURLWithPath: activeArtifact)
            items.append(RecentContextItem(
                id: "artifact:\(activeArtifact)",
                kind: .artifact,
                label: url.lastPathComponent,
                value: activeArtifact,
                path: activeArtifact,
                source: "agent blackboard",
                confidence: 0.98,
                supportedActions: ["open", "reveal", "summarize", "query", "send"],
                isActive: true
            ))
        }
        if let activeFile, activeFile != activeArtifact {
            let url = URL(fileURLWithPath: activeFile)
            items.append(RecentContextItem(
                id: "file:\(activeFile)",
                kind: .file,
                label: url.lastPathComponent,
                value: activeFile,
                path: activeFile,
                source: "agent blackboard",
                confidence: 0.96,
                supportedActions: ["open", "summarize", "query", "send"],
                isActive: items.isEmpty
            ))
        }
        if let activeFolder {
            let url = URL(fileURLWithPath: activeFolder)
            items.append(RecentContextItem(
                id: "folder:\(activeFolder)",
                kind: .folder,
                label: url.lastPathComponent,
                value: activeFolder,
                path: activeFolder,
                source: "agent blackboard",
                confidence: 0.94,
                supportedActions: ["list", "count", "search"],
                isActive: items.isEmpty
            ))
        }
        if let activeRecipient {
            items.append(RecentContextItem(
                id: "recipient:\(activeRecipient)",
                kind: .recipient,
                label: activeRecipient,
                value: activeRecipient,
                source: "agent blackboard",
                confidence: 0.94,
                supportedActions: ["send"],
                isActive: items.isEmpty
            ))
        }
        if let activeURL {
            items.append(RecentContextItem(
                id: "url:\(activeURL)",
                kind: .browserObservation,
                label: activeURL,
                value: activeURL,
                source: "agent blackboard",
                confidence: 0.90,
                supportedActions: ["open", "download", "extractLinks", "read", "summarize"],
                isActive: items.isEmpty
            ))
        }
        return items
    }
}

public struct AgentSessionEvent: Codable, Equatable {
    public let kind: String
    public let message: String
    public let toolName: String?
    public let createdAt: Date

    public init(kind: String, message: String, toolName: String? = nil, createdAt: Date = Date()) {
        self.kind = kind
        self.message = message
        self.toolName = toolName
        self.createdAt = createdAt
    }
}

public final class AgentSessionState: Codable, Equatable {
    public struct ToolCallRecord: Codable, Equatable {
        public let toolName: String
        public let arguments: String
        public let result: String
        public let effects: [AgentEffect]
        public let evidence: [AgentEvidence]
        public let createdAt: Date

        public init(
            toolName: String,
            arguments: String,
            result: String,
            effects: [AgentEffect] = [],
            evidence: [AgentEvidence] = [],
            createdAt: Date = Date()
        ) {
            self.toolName = toolName
            self.arguments = arguments
            self.result = result
            self.effects = effects
            self.evidence = evidence
            self.createdAt = createdAt
        }
    }

    public let taskID: UUID
    public let threadID: UUID
    public let originalPrompt: String
    public var turns: [String]
    public var events: [AgentSessionEvent]
    public var activeContext: [RecentContextItem]
    public var activeSlots: AgentBlackboard
    public var toolCalls: [ToolCallRecord]
    public var effects: [AgentEffect]
    public var evidence: [AgentEvidence]
    public var pendingApproval: AgentPendingApproval?
    public var pendingConfirmationPayload: [String: String]?
    public var finalAnswer: String?
    public var lastVerifiedOutcome: AgentFinalStatus?

    public init(
        taskID: UUID,
        threadID: UUID? = nil,
        originalPrompt: String,
        activeContext: [RecentContextItem] = [],
        toolCalls: [ToolCallRecord] = [],
        pendingConfirmationPayload: [String: String]? = nil,
        finalAnswer: String? = nil
    ) {
        self.taskID = taskID
        self.threadID = threadID ?? taskID
        self.originalPrompt = originalPrompt
        self.turns = [originalPrompt]
        self.events = []
        self.activeContext = activeContext
        self.activeSlots = AgentBlackboard(contextItems: activeContext)
        self.toolCalls = toolCalls
        self.effects = []
        self.evidence = []
        self.pendingApproval = nil
        self.pendingConfirmationPayload = pendingConfirmationPayload
        self.finalAnswer = finalAnswer
        self.lastVerifiedOutcome = nil
    }

    public func contextItemsForTools(fallback: [RecentContextItem]) -> [RecentContextItem] {
        let slotItems = activeSlots.contextItems
        guard !slotItems.isEmpty else { return fallback }
        return Array(Self.mergeContext(existing: slotItems, incoming: fallback).prefix(16))
    }

    public func appendToolCall(toolName: String, arguments: String, result: ToolResult) {
        let normalizedEffects = result.normalizedEffects(for: toolName)
        effects.append(contentsOf: normalizedEffects)
        evidence.append(contentsOf: result.normalizedEvidence(for: toolName))
        for effect in normalizedEffects {
            activeSlots.apply(effect: effect)
        }
        for item in result.contextItems {
            activeSlots.apply(contextItem: item)
        }
        if !result.contextItems.isEmpty {
            activeContext = Self.mergeContext(existing: activeSlots.contextItems + activeContext, incoming: result.contextItems)
        } else {
            activeContext = Self.mergeContext(existing: activeSlots.contextItems, incoming: activeContext)
        }
        toolCalls.append(ToolCallRecord(
            toolName: toolName,
            arguments: arguments,
            result: result.displayMessage,
            effects: normalizedEffects,
            evidence: result.normalizedEvidence(for: toolName)
        ))
        events.append(AgentSessionEvent(kind: "tool.completed", message: result.displayMessage, toolName: toolName))
    }

    public static func == (lhs: AgentSessionState, rhs: AgentSessionState) -> Bool {
        lhs.taskID == rhs.taskID
            && lhs.threadID == rhs.threadID
            && lhs.originalPrompt == rhs.originalPrompt
            && lhs.turns == rhs.turns
            && lhs.events == rhs.events
            && lhs.activeContext == rhs.activeContext
            && lhs.activeSlots == rhs.activeSlots
            && lhs.toolCalls == rhs.toolCalls
            && lhs.effects == rhs.effects
            && lhs.evidence == rhs.evidence
            && lhs.pendingApproval == rhs.pendingApproval
            && lhs.pendingConfirmationPayload == rhs.pendingConfirmationPayload
            && lhs.finalAnswer == rhs.finalAnswer
            && lhs.lastVerifiedOutcome == rhs.lastVerifiedOutcome
    }

    private static func mergeContext(existing: [RecentContextItem], incoming: [RecentContextItem]) -> [RecentContextItem] {
        var merged = existing
        var seen = Set(merged.map { "\($0.kind.rawValue):\($0.path ?? $0.value)" })
        for item in incoming {
            let identity = "\(item.kind.rawValue):\(item.path ?? item.value)"
            if let index = merged.firstIndex(where: { "\($0.kind.rawValue):\($0.path ?? $0.value)" == identity }) {
                merged[index] = item
            } else if !seen.contains(identity) {
                merged.append(item)
                seen.insert(identity)
            }
        }
        return Array(merged.prefix(16))
    }
}

public typealias AgentLoopState = AgentSessionState

public extension AgentEffect {
    var jsonValue: JSONValue {
        .object([
            "kind": .string(kind),
            "path": path.map(JSONValue.string) ?? .null,
            "url": url.map(JSONValue.string) ?? .null,
            "app": app.map(JSONValue.string) ?? .null,
            "folder": folder.map(JSONValue.string) ?? .null,
            "recipient": recipient.map(JSONValue.string) ?? .null,
            "body": body.map(JSONValue.string) ?? .null,
            "count": count.map { .number(Double($0)) } ?? .null,
            "artifactKind": artifactKind.map(JSONValue.string) ?? .null,
            "sourcePath": sourcePath.map(JSONValue.string) ?? .null,
            "textRef": textRef.map(JSONValue.string) ?? .null,
            "summary": summary.map(JSONValue.string) ?? .null,
            "topic": topic.map(JSONValue.string) ?? .null,
            "metadata": .object(metadata)
        ].removingNullValues)
    }
}

public extension AgentEvidence {
    var jsonValue: JSONValue {
        .object([
            "kind": .string(kind),
            "summary": .string(summary),
            "sourceTool": sourceTool.map(JSONValue.string) ?? .null,
            "data": .object(data)
        ].removingNullValues)
    }
}

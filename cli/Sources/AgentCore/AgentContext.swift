import Foundation

public struct AgentContext {
    public let workspaceRoot: URL
    public let outputRoot: URL
    public let pathPolicy: PathPolicy
    public let docConverter: any DocConverter
    public let hackerNewsClient: any HackerNewsClient
    public let urlPresenter: any URLPresenter
    public let dateProvider: () -> Date

    public init(
        workspaceRoot: URL,
        outputRoot: URL,
        docConverter: any DocConverter,
        hackerNewsClient: any HackerNewsClient,
        urlPresenter: any URLPresenter,
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.workspaceRoot = workspaceRoot.standardizedFileURL
        self.outputRoot = outputRoot.standardizedFileURL
        self.pathPolicy = PathPolicy(
            workspaceRoot: self.workspaceRoot,
            outputRoot: self.outputRoot
        )
        self.docConverter = docConverter
        self.hackerNewsClient = hackerNewsClient
        self.urlPresenter = urlPresenter
        self.dateProvider = dateProvider
    }

    public static func live() -> AgentContext {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let root = home.appendingPathComponent("AgentUsesComputer", isDirectory: true)
        let mockDocuments = ProcessInfo.processInfo.environment["AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION"] == "1"
            || ProcessInfo.processInfo.arguments.contains("--demo-mode")

        return AgentContext(
            workspaceRoot: root.appendingPathComponent("workspace", isDirectory: true),
            outputRoot: root.appendingPathComponent("Outputs", isDirectory: true),
            docConverter: mockDocuments ? MockDocConverter() : LibreOfficeDocConverter(),
            hackerNewsClient: LiveHackerNewsClient(),
            urlPresenter: LiveURLPresenter()
        )
    }

    public func ensureManagedDirectories() throws {
        try FileManager.default.createDirectory(
            at: workspaceRoot,
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: outputRoot,
            withIntermediateDirectories: true
        )
    }

    public func workspace(for task: PreparedTask) -> URL {
        workspaceRoot.appendingPathComponent(task.id.uuidString, isDirectory: true)
    }
}

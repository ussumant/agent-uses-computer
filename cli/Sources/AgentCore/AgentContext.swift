import Foundation

public struct AgentContext {
    public let workspaceRoot: URL
    public let outputRoot: URL
    public let pathPolicy: PathPolicy
    public let docConverter: any DocConverter
    public let hackerNewsClient: any HackerNewsClient
    public let urlPresenter: any URLPresenter
    public let spotifyCatalogResolver: any SpotifyCatalogResolver
    public let spotifyAppClient: any SpotifyAppClient
    public let spotifyLibraryClient: any SpotifyLibraryClient
    public let windowLocator: any WindowLocator
    public let screenCaptureClient: any ScreenCaptureClient
    public let ocrClient: any OCRClient
    public let understandingConnector: any UnderstandingConnector
    public let permissionChecker: any MacPermissionChecker
    public let screenCapturePermissionProbe: any ScreenCapturePermissionProbe
    public let allowedReadRoots: [URL]
    public let csvWriter: CSVWriter
    public let dateProvider: () -> Date

    public init(
        workspaceRoot: URL,
        outputRoot: URL,
        docConverter: any DocConverter,
        hackerNewsClient: any HackerNewsClient,
        urlPresenter: any URLPresenter,
        spotifyCatalogResolver: any SpotifyCatalogResolver = LiveSpotifyCatalogResolver(),
        spotifyAppClient: any SpotifyAppClient = LiveSpotifyAppClient(),
        spotifyLibraryClient: any SpotifyLibraryClient = LiveSpotifyLibraryClient(),
        windowLocator: any WindowLocator = LiveWindowLocator(),
        screenCaptureClient: any ScreenCaptureClient = LiveScreenCaptureClient(),
        ocrClient: any OCRClient = VisionOCRClient(),
        understandingConnector: any UnderstandingConnector = VisionOnlyUnderstandingConnector(),
        permissionChecker: any MacPermissionChecker = LiveMacPermissionChecker(),
        screenCapturePermissionProbe: any ScreenCapturePermissionProbe = StaticScreenCapturePermissionProbe(),
        allowedReadRoots: [URL] = [],
        csvWriter: CSVWriter = CSVWriter(),
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.workspaceRoot = workspaceRoot.standardizedFileURL
        self.outputRoot = outputRoot.standardizedFileURL
        self.allowedReadRoots = allowedReadRoots.map(\.standardizedFileURL)
        self.pathPolicy = PathPolicy(
            workspaceRoot: self.workspaceRoot,
            outputRoot: self.outputRoot,
            readableRoots: self.allowedReadRoots
        )
        self.docConverter = docConverter
        self.hackerNewsClient = hackerNewsClient
        self.urlPresenter = urlPresenter
        self.spotifyCatalogResolver = spotifyCatalogResolver
        self.spotifyAppClient = spotifyAppClient
        self.spotifyLibraryClient = spotifyLibraryClient
        self.windowLocator = windowLocator
        self.screenCaptureClient = screenCaptureClient
        self.ocrClient = ocrClient
        self.understandingConnector = understandingConnector
        self.permissionChecker = permissionChecker
        self.screenCapturePermissionProbe = screenCapturePermissionProbe
        self.csvWriter = csvWriter
        self.dateProvider = dateProvider
    }

    public static func live() -> AgentContext {
        live(stateRoot: Self.applicationSupportRoot())
    }

    public static func live(stateRoot root: URL) -> AgentContext {
        let outputRoot = root.appendingPathComponent("Outputs", isDirectory: true)
        let mockDocuments = ProcessInfo.processInfo.environment["AGENT_USES_COMPUTER_MOCK_DOC_CONVERSION"] == "1"
            || ProcessInfo.processInfo.arguments.contains("--demo-mode")
        let libreOfficeConverter = LibreOfficeDocConverter()
        let docConverter: any DocConverter = mockDocuments || !libreOfficeConverter.isAvailable
            ? MockDocConverter()
            : libreOfficeConverter

        return AgentContext(
            workspaceRoot: root.appendingPathComponent("workspace", isDirectory: true),
            outputRoot: outputRoot,
            docConverter: docConverter,
            hackerNewsClient: LiveHackerNewsClient(),
            urlPresenter: LiveURLPresenter(),
            spotifyCatalogResolver: LiveSpotifyCatalogResolver(),
            spotifyAppClient: LiveSpotifyAppClient(),
            spotifyLibraryClient: LiveSpotifyLibraryClient(),
            windowLocator: LiveWindowLocator(),
            screenCaptureClient: LiveScreenCaptureClient(),
            ocrClient: VisionOCRClient(),
            understandingConnector: LocalCLIUnderstandingConnector.defaultOrFallback(),
            permissionChecker: LiveMacPermissionChecker(),
            screenCapturePermissionProbe: LiveScreenCapturePermissionProbe(),
            allowedReadRoots: SafetySettingsStore.allowedReadRoots(outputRoot: outputRoot),
            csvWriter: CSVWriter()
        )
    }

    public static func applicationSupportRoot(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("com.sumant.AgentUsesComputer", isDirectory: true)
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

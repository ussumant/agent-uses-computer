import Foundation

public protocol URLPresenter {
    func open(_ url: URL) throws
}

public struct LiveURLPresenter: URLPresenter {
    public init() {}

    public func open(_ url: URL) throws {
        let target = url.isFileURL ? url.path : url.absoluteString
        let result = try ProcessRunner.run("/usr/bin/open", arguments: [target])
        guard result.terminationStatus == 0 else {
            throw AgentError.executionFailed("Could not open \(target): \(result.standardError)")
        }
    }
}

public struct NoopURLPresenter: URLPresenter {
    public init() {}

    public func open(_ url: URL) throws {}
}

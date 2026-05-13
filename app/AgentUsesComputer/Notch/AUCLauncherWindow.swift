import AppKit

@MainActor
protocol AUCLauncherWindow: AnyObject {
    var isVisible: Bool { get }
    func showWithoutActivating()
    func dismiss()
    func refitToContentSoon()
    func refreshPlacement()
    func closeHost()
    func focusForInput()
}

extension AUCLauncherWindow {
    func focusForInput() {}
}

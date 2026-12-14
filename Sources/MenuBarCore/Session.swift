/// Width requested from AppKit. This says nothing about other apps' visibility.
public enum Divider: Sendable {
    case normal, wide

    public mutating func toggle() {
        self = self == .normal ? .wide : .normal
    }
}

/// One transient session, shared by the menu, the hot key and the settings window.
public struct Session: Sendable {
    public enum Page: Sendable {
        case arrange, trial, settings, recovery
    }

    public private(set) var divider = Divider.normal
    public private(set) var page: Page?

    public init() {}

    public func initialPage(hasSeenSetup: Bool, hasShortcut: Bool, bundled: Bool) -> Page? {
        if !hasSeenSetup { return .arrange }
        if !hasShortcut || !bundled { return .settings }
        return nil
    }

    public mutating func show(_ destination: Page) {
        page = destination
        divider = destination == .trial ? .wide : .normal
    }

    public mutating func toggle() {
        divider.toggle()
        // Trying the actual button or key counts as trying from the guide.
        if page == .arrange { page = .trial }
    }

    public mutating func restore() {
        divider = .normal
    }

    public mutating func interruptTrial() {
        if page == .trial { restore() }
    }

    public mutating func close() {
        interruptTrial()
        page = nil
    }
}

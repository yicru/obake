/// Width requested from AppKit. This says nothing about other apps' visibility.
public enum Divider: Equatable, Hashable, Sendable {
    case normal, wide

    @inlinable
    public mutating func toggle() {
        self = self == .normal ? .wide : .normal
    }
}

/// One transient session, shared by the menu, the hot key and the settings window.
public struct Session: Equatable, Hashable, Sendable {
    public enum Page: Equatable, Hashable, Sendable {
        case arrange, trial, settings, recovery
    }

    @usableFromInline internal var _divider = Divider.normal
    @usableFromInline internal var _page: Page?

    @inlinable public var divider: Divider { _divider }
    @inlinable public var page: Page? { _page }

    @inlinable
    public init() {}

    @inlinable
    public func initialPage(hasSeenSetup: Bool, hasShortcut: Bool, bundled: Bool) -> Page? {
        if !hasSeenSetup { return .arrange }
        if !hasShortcut || !bundled { return .settings }
        return nil
    }

    @inlinable
    public mutating func show(_ destination: Page) {
        _page = destination
        _divider = destination == .trial ? .wide : .normal
    }

    @inlinable
    public mutating func toggle() {
        _divider.toggle()
        // Trying the actual button or key counts as trying from the guide.
        if _page == .arrange { _page = .trial }
    }

    @inlinable
    public mutating func restore() {
        _divider = .normal
    }

    @inlinable
    public mutating func interruptTrial() {
        if _page == .trial { restore() }
    }

    @inlinable
    public mutating func close() {
        interruptTrial()
        _page = nil
    }
}

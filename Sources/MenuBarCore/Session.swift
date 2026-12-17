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
    public enum Pane: String, CaseIterable, Sendable {
        case expansion, shortcut, permissions, arrange, general
    }

    public private(set) var divider = Divider.normal
    public private(set) var pane: Pane?

    public init() {}

    public func initialPane(hasSeenSetup: Bool, hasShortcut: Bool, bundled: Bool) -> Pane? {
        if !hasSeenSetup { return .arrange }
        if !hasShortcut { return .shortcut }
        return bundled ? nil : .general
    }

    /// Opening settings from outside is also a recovery action.
    public mutating func show(_ destination: Pane) {
        pane = destination
        restore()
    }

    /// Only crossing the arrangement boundary changes the real menu bar.
    public mutating func select(_ destination: Pane) {
        guard let pane, pane != destination else { return }
        if pane == .arrange || destination == .arrange { restore() }
        self.pane = destination
    }

    public mutating func toggle() {
        divider.toggle()
    }

    public mutating func restore() {
        divider = .normal
    }

    public mutating func interruptTrial() {
        if pane == .arrange { restore() }
    }

    public mutating func close() {
        interruptTrial()
        pane = nil
    }
}

public struct Shortcut: Hashable, Sendable {
    public enum Modifiers: String, CaseIterable, Sendable {
        // Keep the original picker order and UserDefaults format.
        case controlOptionCommand = "Ctrl+Alt+Cmd"
        case controlCommand = "Ctrl+Cmd"
        case optionCommand = "Alt+Cmd"
        case shiftCommand = "Shift+Cmd"
        case controlShift = "Ctrl+Shift"
        case controlOption = "Ctrl+Alt"

        public var label: String {
            switch self {
            case .controlOptionCommand: "⌃⌥⌘"
            case .controlCommand: "⌃⌘"
            case .optionCommand: "⌥⌘"
            case .shiftCommand: "⇧⌘"
            case .controlShift: "⌃⇧"
            case .controlOption: "⌃⌥"
            }
        }
    }

    public static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    public let modifiers: Modifiers
    public let letter: Character
    public var value: String { "\(modifiers.rawValue)+\(letter)" }
    public var label: String { "\(modifiers.label)\(letter)" }

    public init() {
        modifiers = .controlOptionCommand
        letter = "M"
    }

    public init?(_ modifiers: Modifiers, _ letter: Character) {
        guard Self.letters.contains(letter) else { return nil }
        self.modifiers = modifiers
        self.letter = letter
    }

    public init?(saved: String) {
        guard let split = saved.lastIndex(of: "+"),
              let modifiers = Modifiers(rawValue: String(saved[..<split])),
              saved[split...].count == 2, let letter = saved.last else { return nil }
        self.init(modifiers, letter)
    }

    /// Prefer the same three modifiers as the default, without probing other apps
    /// by registering keys. A suggestion is only a candidate for the pickers.
    public func alternative(active: Shortcut?, excluding unavailable: Set<Shortcut>) -> Shortcut? {
        for letter in "OBKM" + String(Self.letters) {
            guard let candidate = Shortcut(.controlOptionCommand, letter),
                  candidate != self, candidate != active,
                  !unavailable.contains(candidate) else { continue }
            return candidate
        }
        return nil
    }
}

public struct Shortcuts: Sendable {
    public private(set) var active: Shortcut?
    private var activeID: UInt32 = 0
    private var isPressed = false

    public init() {}

    /// Install before retiring the old binding. A failing install changes nothing.
    @discardableResult
    public mutating func change(
        to next: Shortcut, register: (Shortcut, UInt32) throws -> Void
    ) rethrows -> Shortcut? {
        guard active != next else { return nil }
        let nextID = activeID &+ 1
        try register(next, nextID)
        let previous = active
        active = next
        activeID = nextID
        isPressed = false
        return previous
    }

    /// Ignore retired registrations, key repeats and key-up events.
    public mutating func shouldToggle(id: UInt32, pressed: Bool) -> Bool {
        guard active != nil, id == activeID else { return false }
        defer { isPressed = pressed }
        return pressed && !isPressed
    }
}

public struct Shortcut: Hashable, Sendable {
    public enum Modifiers: String, CaseIterable, Sendable {
        // Keep the original picker order and UserDefaults format.
        case controlOptionCommand = "Ctrl+Alt+Cmd"
        case controlCommand = "Ctrl+Cmd"
        case optionCommand = "Alt+Cmd"
        case shiftCommand = "Shift+Cmd"
        case controlShift = "Ctrl+Shift"
        case controlOption = "Ctrl+Alt"

        @inlinable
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

        @usableFromInline
        internal var tableIndex: Int {
            switch self {
            case .controlOptionCommand: 0
            case .controlCommand: 1
            case .optionCommand: 2
            case .shiftCommand: 3
            case .controlShift: 4
            case .controlOption: 5
            }
        }
    }

    public static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    public static let letterLabels: [String] = [
        "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M",
        "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z"
    ]

    // Precomputed tables of all 156 inline small strings (<= 14 UTF-8 bytes each, zero heap allocs).
    @usableFromInline
    internal static let valueTable: [String] = {
        var result: [String] = []
        result.reserveCapacity(Modifiers.allCases.count * 26)
        for modifier in Modifiers.allCases {
            for label in letterLabels {
                result.append("\(modifier.rawValue)+\(label)")
            }
        }
        return result
    }()

    @usableFromInline
    internal static let labelTable: [String] = {
        var result: [String] = []
        result.reserveCapacity(Modifiers.allCases.count * 26)
        for modifier in Modifiers.allCases {
            for label in letterLabels {
                result.append("\(modifier.label)\(label)")
            }
        }
        return result
    }()

    // O(14), B(1), K(10), M(12), followed by A..Z without re-checking O, B, K, M.
    @usableFromInline
    internal static let preferredLetterOrder: [UInt8] = [
        14, 1, 10, 12,
        0, 2, 3, 4, 5, 6, 7, 8, 9, 11, 13, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25
    ]

    public let modifiers: Modifiers
    @usableFromInline internal let _letterIndex: UInt8

    @inlinable
    public var letterIndex: Int { Int(_letterIndex) }

    @inlinable
    public var letter: Character { Self.letters[Int(_letterIndex)] }

    @inlinable
    public var value: String {
        Self.valueTable[modifiers.tableIndex &* 26 &+ Int(_letterIndex)]
    }

    @inlinable
    public var label: String {
        Self.labelTable[modifiers.tableIndex &* 26 &+ Int(_letterIndex)]
    }

    @inlinable
    public init() {
        modifiers = .controlOptionCommand
        _letterIndex = 12 // 'M' - 'A'
    }

    @inlinable
    internal init(modifiers: Modifiers, uncheckedLetterIndex: UInt8) {
        self.modifiers = modifiers
        self._letterIndex = uncheckedLetterIndex
    }

    @inlinable
    public init?(_ modifiers: Modifiers, letterIndex: Int) {
        guard letterIndex >= 0, letterIndex < 26 else { return nil }
        self.modifiers = modifiers
        self._letterIndex = UInt8(letterIndex)
    }

    @inlinable
    public init?(_ modifiers: Modifiers, _ letter: Character) {
        guard let ascii = letter.asciiValue, ascii >= 65, ascii <= 90 else { return nil }
        self.modifiers = modifiers
        self._letterIndex = ascii &- 65
    }

    @usableFromInline
    internal static func parseSavedUTF8(_ buf: UnsafeBufferPointer<UInt8>) -> Shortcut? {
        let count = buf.count
        guard count >= 9, count <= 14 else { return nil }
        let keyByte = buf[count &- 1]
        guard keyByte >= 65, keyByte <= 90, buf[count &- 2] == 43 else { return nil } // '+'
        let base = buf.baseAddress!
        let modifiers: Modifiers
        switch count {
        case 9:
            // "Alt+Cmd"
            guard base[0] == 65, base[1] == 108, base[2] == 116, base[3] == 43,
                  base[4] == 67, base[5] == 109, base[6] == 100 else { return nil }
            modifiers = .optionCommand
        case 10:
            // "Ctrl+Cmd" or "Ctrl+Alt"
            guard base[0] == 67, base[1] == 116, base[2] == 114, base[3] == 108,
                  base[4] == 43 else { return nil }
            if base[5] == 67, base[6] == 109, base[7] == 100 {
                modifiers = .controlCommand
            } else if base[5] == 65, base[6] == 108, base[7] == 116 {
                modifiers = .controlOption
            } else {
                return nil
            }
        case 11:
            // "Shift+Cmd"
            guard base[0] == 83, base[1] == 104, base[2] == 105, base[3] == 102, base[4] == 116,
                  base[5] == 43, base[6] == 67, base[7] == 109, base[8] == 100 else { return nil }
            modifiers = .shiftCommand
        case 12:
            // "Ctrl+Shift"
            guard base[0] == 67, base[1] == 116, base[2] == 114, base[3] == 108, base[4] == 43,
                  base[5] == 83, base[6] == 104, base[7] == 105, base[8] == 102, base[9] == 116
            else { return nil }
            modifiers = .controlShift
        case 14:
            // "Ctrl+Alt+Cmd"
            guard base[0] == 67, base[1] == 116, base[2] == 114, base[3] == 108, base[4] == 43,
                  base[5] == 65, base[6] == 108, base[7] == 116, base[8] == 43,
                  base[9] == 67, base[10] == 109, base[11] == 100 else { return nil }
            modifiers = .controlOptionCommand
        default:
            return nil
        }
        return Shortcut(modifiers: modifiers, uncheckedLetterIndex: keyByte &- 65)
    }

    @inlinable
    public init?(saved: String) {
        var copy = saved
        guard let parsed = copy.withUTF8(Self.parseSavedUTF8) else { return nil }
        self = parsed
    }

    @inlinable
    public static func == (lhs: Shortcut, rhs: Shortcut) -> Bool {
        lhs._letterIndex == rhs._letterIndex && lhs.modifiers == rhs.modifiers
    }

    @inlinable
    public func hash(into hasher: inout Hasher) {
        hasher.combine((UInt16(modifiers.tableIndex) << 8) | UInt16(_letterIndex))
    }

    /// Prefer the same three modifiers as the default, without probing other apps
    /// by registering keys. A suggestion is only a candidate for the pickers.
    @inlinable
    public func alternative(active: Shortcut?, excluding unavailable: Set<Shortcut>) -> Shortcut? {
        alternative(active: active, excluding: unavailable, and: nil)
    }

    /// Zero-allocation overload combining two exclusion sets without constructing their union.
    @inlinable
    public func alternative(
        active: Shortcut?,
        excluding primary: Set<Shortcut>,
        and secondary: Set<Shortcut>?
    ) -> Shortcut? {
        for letterIndex in Self.preferredLetterOrder {
            let candidate = Shortcut(modifiers: .controlOptionCommand, uncheckedLetterIndex: letterIndex)
            if candidate == self || candidate == active { continue }
            if primary.contains(candidate) { continue }
            if let secondary, secondary.contains(candidate) { continue }
            return candidate
        }
        return nil
    }
}

public struct Shortcuts: Sendable {
    @usableFromInline internal var _active: Shortcut?
    @usableFromInline internal var activeID: UInt32 = 0
    @usableFromInline internal var isPressed = false

    @inlinable public var active: Shortcut? { _active }

    @inlinable
    public init() {}

    /// Install before retiring the old binding. A failing install changes nothing.
    @discardableResult
    @inlinable
    public mutating func change(
        to next: Shortcut, register: (Shortcut, UInt32) throws -> Void
    ) rethrows -> Shortcut? {
        guard _active != next else { return nil }
        let nextID = activeID &+ 1
        try register(next, nextID)
        let previous = _active
        _active = next
        activeID = nextID
        isPressed = false
        return previous
    }

    /// Ignore retired registrations, key repeats and key-up events.
    @inlinable
    public mutating func shouldToggle(id: UInt32, pressed: Bool) -> Bool {
        guard _active != nil, id == activeID else { return false }
        let trigger = pressed && !isPressed
        isPressed = pressed
        return trigger
    }
}

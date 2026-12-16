import Carbon.HIToolbox
import Foundation
import MenuBarCore

extension Shortcut.Modifiers {
    var carbonModifiers: UInt32 {
        let control = UInt32(controlKey), option = UInt32(optionKey)
        let command = UInt32(cmdKey), shift = UInt32(shiftKey)
        switch self {
        case .controlOptionCommand: return control | option | command
        case .controlCommand: return control | command
        case .optionCommand: return option | command
        case .shiftCommand: return shift | command
        case .controlShift: return control | shift
        case .controlOption: return control | option
        }
    }

    init?(carbonModifiers flags: UInt32) {
        let control = UInt32(controlKey), option = UInt32(optionKey)
        let command = UInt32(cmdKey), shift = UInt32(shiftKey)
        switch flags {
        case control | option | command: self = .controlOptionCommand
        case control | command: self = .controlCommand
        case option | command: self = .optionCommand
        case shift | command: self = .shiftCommand
        case control | shift: self = .controlShift
        case control | option: self = .controlOption
        default: return nil
        }
    }
}

extension Shortcut {
    // Register physical ANSI keys, as in the original global-hotkey bindings.
    private static let codes = [
        kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F,
        kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L,
        kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
        kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X,
        kVK_ANSI_Y, kVK_ANSI_Z
    ]

    // O(1) reverse map from ANSI key code to letter index (0..<26, or -1 if unmapped).
    private static let codeToLetterIndex: [Int8] = {
        let maxCode = codes.max() ?? 0
        var table = [Int8](repeating: -1, count: maxCode + 1)
        for (index, code) in codes.enumerated() where code >= 0 {
            table[code] = Int8(index)
        }
        return table
    }()

    static func letterIndex(forKeyCode code: Int) -> Int? {
        guard code >= 0, code < codeToLetterIndex.count else { return nil }
        let index = Int(codeToLetterIndex[code])
        return index >= 0 ? index : nil
    }

    var keyCode: UInt32 { UInt32(Self.codes[letterIndex]) }
    var carbonModifiers: UInt32 { modifiers.carbonModifiers }

    init?(symbolicHotKey entry: [String: Any]) {
        guard entry[kHISymbolicHotKeyEnabled] as? Bool == true,
              let code = entry[kHISymbolicHotKeyCode] as? Int,
              let index = Self.letterIndex(forKeyCode: code),
              let flags = entry[kHISymbolicHotKeyModifiers] as? UInt32,
              let modifiers = Modifiers(carbonModifiers: flags) else { return nil }
        self.init(modifiers, letterIndex: index)
    }
}

private let signature: OSType = 0x6f62616b // "obak"

private func handleHotKey(
    _ call: EventHandlerCallRef?, _ event: EventRef?, _ context: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let context else { return OSStatus(eventNotHandledErr) }
    var key = EventHotKeyID()
    let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &key
    )
    guard status == noErr, key.signature == signature else { return OSStatus(eventNotHandledErr) }
    // Installed on the application event target, delivered on the main loop.
    let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
    let id = key.id
    let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
    MainActor.assumeIsolated { owner.receive(id: id, pressed: pressed) }
    return noErr
}

@MainActor
final class HotKeys {
    private static let enabledKey = kHISymbolicHotKeyEnabled as CFString
    private static let codeKey = kHISymbolicHotKeyCode as CFString
    private static let modifiersKey = kHISymbolicHotKeyModifiers as CFString

    private var bindings = Shortcuts()
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private(set) var failedToRelease = false
    var toggle: (() -> Void)?
    var active: Shortcut? { bindings.active }

    struct Failure: Error {
        let status: OSStatus
        var alreadyRegistered: Bool { status == OSStatus(eventHotKeyExistsErr) }
    }

    /// Parse Carbon's symbolic hot key array directly via CoreFoundation to avoid
    /// bridging hundreds of dictionaries and strings into Swift on every refresh.
    static func parseSymbolicHotKeys(_ array: CFArray) -> Set<Shortcut> {
        let count = CFArrayGetCount(array)
        var shortcuts = Set<Shortcut>()
        let dictTypeID = CFDictionaryGetTypeID()
        let boolTypeID = CFBooleanGetTypeID()
        let numberTypeID = CFNumberGetTypeID()
        let enabledKeyPtr = Unmanaged.passUnretained(enabledKey).toOpaque()
        let codeKeyPtr = Unmanaged.passUnretained(codeKey).toOpaque()
        let modifiersKeyPtr = Unmanaged.passUnretained(modifiersKey).toOpaque()

        for i in 0..<count {
            guard let rawEntry = CFArrayGetValueAtIndex(array, i) else { continue }
            let entryRef = Unmanaged<AnyObject>.fromOpaque(rawEntry).takeUnretainedValue()
            guard CFGetTypeID(entryRef) == dictTypeID else { continue }
            let dict = unsafeBitCast(entryRef, to: CFDictionary.self)

            guard let enabledPtr = CFDictionaryGetValue(dict, enabledKeyPtr) else { continue }
            let enabledRef = Unmanaged<AnyObject>.fromOpaque(enabledPtr).takeUnretainedValue()
            let enabledType = CFGetTypeID(enabledRef)
            if enabledType == boolTypeID {
                guard CFBooleanGetValue(unsafeBitCast(enabledRef, to: CFBoolean.self)) else { continue }
            } else if enabledType == numberTypeID {
                var value: Int64 = 0
                guard CFNumberGetValue(unsafeBitCast(enabledRef, to: CFNumber.self), .sInt64Type, &value),
                      value != 0 else { continue }
            } else {
                continue
            }

            guard let codePtr = CFDictionaryGetValue(dict, codeKeyPtr) else { continue }
            let codeRef = Unmanaged<AnyObject>.fromOpaque(codePtr).takeUnretainedValue()
            guard CFGetTypeID(codeRef) == numberTypeID else { continue }
            var rawCode: Int64 = 0
            guard CFNumberGetValue(unsafeBitCast(codeRef, to: CFNumber.self), .sInt64Type, &rawCode),
                  let code = Int(exactly: rawCode),
                  let letterIndex = Shortcut.letterIndex(forKeyCode: code) else { continue }

            guard let modifiersPtr = CFDictionaryGetValue(dict, modifiersKeyPtr) else { continue }
            let modifiersRef = Unmanaged<AnyObject>.fromOpaque(modifiersPtr).takeUnretainedValue()
            guard CFGetTypeID(modifiersRef) == numberTypeID else { continue }
            var rawFlags: Int64 = 0
            guard CFNumberGetValue(unsafeBitCast(modifiersRef, to: CFNumber.self), .sInt64Type, &rawFlags),
                  let flags = UInt32(exactly: rawFlags),
                  let modifiers = Shortcut.Modifiers(carbonModifiers: flags),
                  let shortcut = Shortcut(modifiers, letterIndex: letterIndex) else { continue }
            shortcuts.insert(shortcut)
        }
        return shortcuts
    }

    /// Carbon returns system shortcuts only. nil means the lookup itself failed.
    static func systemShortcuts() -> Set<Shortcut>? {
        var result: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&result) == noErr,
              let array = result?.takeRetainedValue() else { return nil }
        return parseSymbolicHotKeys(array)
    }

    func apply(_ selection: Shortcut) throws {
        guard selection != active else { return }
        if handler == nil {
            var types = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
            ]
            let status = InstallEventHandler(
                GetApplicationEventTarget(), handleHotKey, 2, &types,
                Unmanaged.passUnretained(self).toOpaque(), &handler
            )
            guard status == noErr else { throw Failure(status: status) }
        }

        var next: EventHotKeyRef?
        try bindings.change(to: selection) { shortcut, id in
            let status = RegisterEventHotKey(
                shortcut.keyCode, shortcut.carbonModifiers,
                EventHotKeyID(signature: signature, id: id), GetApplicationEventTarget(),
                OptionBits(kEventHotKeyExclusive), &next
            )
            guard status == noErr else { throw Failure(status: status) }
        }
        let old = registration
        registration = next
        if let old, UnregisterEventHotKey(old) != noErr {
            failedToRelease = true
        }
    }

    fileprivate func receive(id: UInt32, pressed: Bool) {
        if bindings.shouldToggle(id: id, pressed: pressed) { toggle?() }
    }

    func stop() {
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        registration = nil
        handler = nil
    }
}

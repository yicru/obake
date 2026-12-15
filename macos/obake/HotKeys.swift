import Carbon.HIToolbox
import Foundation
import MenuBarCore

extension Shortcut {
    // Register physical ANSI keys, as in the original global-hotkey bindings.
    private static let codes = [
        kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F,
        kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L,
        kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
        kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X,
        kVK_ANSI_Y, kVK_ANSI_Z
    ]

    var keyCode: UInt32 { UInt32(Self.codes[Self.letters.firstIndex(of: letter)!]) }

    var carbonModifiers: UInt32 {
        let control = UInt32(controlKey), option = UInt32(optionKey)
        let command = UInt32(cmdKey), shift = UInt32(shiftKey)
        switch modifiers {
        case .controlOptionCommand: return control | option | command
        case .controlCommand: return control | command
        case .optionCommand: return option | command
        case .shiftCommand: return shift | command
        case .controlShift: return control | shift
        case .controlOption: return control | option
        }
    }

    init?(symbolicHotKey entry: [String: Any]) {
        guard entry[kHISymbolicHotKeyEnabled] as? Bool == true,
              let code = entry[kHISymbolicHotKeyCode] as? Int,
              let index = Self.codes.firstIndex(of: code),
              let flags = entry[kHISymbolicHotKeyModifiers] as? UInt32 else { return nil }
        for modifiers in Modifiers.allCases {
            if let key = Shortcut(modifiers, Self.letters[index]), key.carbonModifiers == flags {
                self = key
                return
            }
        }
        return nil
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

    /// Carbon returns system shortcuts only. nil means the lookup itself failed.
    static func systemShortcuts() -> Set<Shortcut>? {
        var result: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&result) == noErr,
              let entries = result?.takeRetainedValue() as? [[String: Any]] else { return nil }
        return Set(entries.compactMap(Shortcut.init(symbolicHotKey:)))
    }

    func apply(_ selection: Shortcut) throws {
        guard selection != active else { return }
        if handler == nil {
            var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
            }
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

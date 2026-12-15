import Carbon.HIToolbox
import Foundation
import MenuBarCore
import Testing
#if SWIFT_PACKAGE
@testable import obake
#endif

struct HotKeyTests {
    @Test func matchesOnlyEnabledPhysicalSystemShortcuts() {
        var entry: [String: Any] = [
            kHISymbolicHotKeyEnabled: true,
            kHISymbolicHotKeyCode: NSNumber(value: kVK_ANSI_M),
            kHISymbolicHotKeyModifiers: NSNumber(value: controlKey | optionKey | cmdKey)
        ]
        #expect(Shortcut(symbolicHotKey: entry) == Shortcut())
        entry[kHISymbolicHotKeyEnabled] = false
        #expect(Shortcut(symbolicHotKey: entry) == nil)
        entry[kHISymbolicHotKeyEnabled] = true
        entry[kHISymbolicHotKeyModifiers] = NSNumber(value: controlKey | optionKey)
        #expect(Shortcut(symbolicHotKey: entry) == Shortcut(.controlOption, "M"))
        entry[kHISymbolicHotKeyCode] = NSNumber(value: kVK_Space)
        #expect(Shortcut(symbolicHotKey: entry) == nil)
        #expect(Shortcut(symbolicHotKey: [:]) == nil)
    }

    @Test func onlyAnExplicitDuplicateErrorIndicatesAnotherRegistration() {
        #expect(HotKeys.Failure(status: OSStatus(eventHotKeyExistsErr)).alreadyRegistered)
        #expect(!HotKeys.Failure(status: OSStatus(eventHotKeyInvalidErr)).alreadyRegistered)
    }

    @Test func physicalKeyBindings() throws {
        #expect(Shortcut().keyCode == UInt32(kVK_ANSI_M))
        #expect(Shortcut().carbonModifiers == UInt32(controlKey | optionKey | cmdKey))
        var bindings = Set<UInt64>()
        for modifiers in Shortcut.Modifiers.allCases {
            for letter in Shortcut.letters {
                let key = try #require(Shortcut(modifiers, letter))
                #expect(key.carbonModifiers != 0)
                bindings.insert(UInt64(key.carbonModifiers) << 32 | UInt64(key.keyCode))
            }
        }
        #expect(bindings.count == 156)
    }
}

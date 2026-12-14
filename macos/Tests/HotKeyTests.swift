import Carbon.HIToolbox
import MenuBarCore
import Testing
#if SWIFT_PACKAGE
@testable import obake
#endif

struct HotKeyTests {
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

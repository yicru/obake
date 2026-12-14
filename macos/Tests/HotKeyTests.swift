import Carbon.HIToolbox
import MenuBarCore
import XCTest

final class HotKeyTests: XCTestCase {
    func testPhysicalKeyBindings() throws {
        XCTAssertEqual(Shortcut().keyCode, UInt32(kVK_ANSI_M))
        XCTAssertEqual(Shortcut().carbonModifiers, UInt32(controlKey | optionKey | cmdKey))
        var bindings = Set<UInt64>()
        for modifiers in Shortcut.Modifiers.allCases {
            for letter in Shortcut.letters {
                let key = try XCTUnwrap(Shortcut(modifiers, letter))
                XCTAssertNotEqual(key.carbonModifiers, 0)
                bindings.insert(UInt64(key.carbonModifiers) << 32 | UInt64(key.keyCode))
            }
        }
        XCTAssertEqual(bindings.count, 156)
    }
}

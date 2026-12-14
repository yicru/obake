import MenuBarCore
import XCTest

final class MenuBarCoreTests: XCTestCase {
    func testStartsNormalAndAlternatesWithoutATimer() {
        var session = Session()
        XCTAssertEqual(session.divider, .normal)
        session.toggle()
        XCTAssertEqual(session.divider, .wide)
        session.toggle()
        XCTAssertEqual(session.divider, .normal)
        session.restore()
        session.restore()
        XCTAssertEqual(session.divider, .normal)
    }

    func testEveryMenuChoiceRoundTrips() throws {
        XCTAssertEqual(Shortcut().value, "Ctrl+Alt+Cmd+M")
        XCTAssertEqual(Shortcut().label, "⌃⌥⌘M")
        let prefixes = ["Ctrl+Alt+Cmd", "Ctrl+Cmd", "Alt+Cmd", "Shift+Cmd", "Ctrl+Shift", "Ctrl+Alt"]
        XCTAssertEqual(Shortcut.Modifiers.allCases.map(\.rawValue), prefixes)
        XCTAssertEqual(String(Shortcut.letters), "ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        for modifier in Shortcut.Modifiers.allCases {
            for key in Shortcut.letters {
                let choice = try XCTUnwrap(Shortcut(modifier, key))
                XCTAssertEqual(Shortcut(saved: choice.value), choice)
            }
        }
    }

    func testRejectsUnmodifiedNonLetterAndCorruptPreferences() {
        for value in ["", "M", "Cmd+M", "Ctrl+Alt+MediaPlayPause", "Ctrl+Cmd+AA", "Ctrl+Cmd+1",
                      "Ctrl+Cmd+", "Ctrl+Alt+Cmd+m", "Ctrl+Alt+Cmd+Ｍ", "Ctrl+Cmd++K"] {
            XCTAssertNil(Shortcut(saved: value))
        }
        XCTAssertNil(Shortcut(.controlOption, "1"))
    }

    func testFailedRegistrationPreservesThePreviousBinding() throws {
        enum Failure: Error { case busy }
        var keys = Shortcuts()
        let first = Shortcut()
        let other = try XCTUnwrap(Shortcut(.controlCommand, "K"))
        XCTAssertThrowsError(try keys.change(to: first) { _, _ in throw Failure.busy })
        XCTAssertNil(keys.active)
        XCTAssertNil(keys.change(to: first) { _, _ in })
        XCTAssertThrowsError(try keys.change(to: other) { _, _ in throw Failure.busy })
        XCTAssertEqual(keys.active, first)
        XCTAssertNil(keys.change(to: first) { _, _ in XCTFail("duplicate") })
        XCTAssertEqual(keys.change(to: other) { _, _ in }, first)
        XCTAssertEqual(keys.active, other)
    }

    func testRepeatReleaseAndRetiredIDsNeverToggle() throws {
        var keys = Shortcuts()
        var first: UInt32 = 0
        keys.change(to: Shortcut()) { _, id in first = id }
        XCTAssertTrue(keys.shouldToggle(id: first, pressed: true))
        XCTAssertFalse(keys.shouldToggle(id: first, pressed: true))
        XCTAssertFalse(keys.shouldToggle(id: first, pressed: false))
        XCTAssertTrue(keys.shouldToggle(id: first, pressed: true))
        var next: UInt32 = 0
        keys.change(to: try XCTUnwrap(Shortcut(.controlCommand, "K"))) { _, id in next = id }
        XCTAssertFalse(keys.shouldToggle(id: first, pressed: true))
        XCTAssertTrue(keys.shouldToggle(id: next, pressed: true))
        XCTAssertFalse(keys.shouldToggle(id: first, pressed: false))
        XCTAssertFalse(keys.shouldToggle(id: next, pressed: true))
    }

    func testFirstRunAndReturningUsers() {
        let session = Session()
        XCTAssertEqual(session.initialPage(hasSeenSetup: false, hasShortcut: false, bundled: true), .arrange)
        XCTAssertEqual(session.initialPage(hasSeenSetup: true, hasShortcut: false, bundled: true), .settings)
        XCTAssertEqual(session.initialPage(hasSeenSetup: true, hasShortcut: true, bundled: false), .settings)
        XCTAssertNil(session.initialPage(hasSeenSetup: true, hasShortcut: true, bundled: true))
    }

    func testTrialCanBeRestoredWithTheRealControlOrInterrupted() {
        var session = Session()
        session.show(.arrange)
        session.toggle()
        XCTAssertEqual(session.page, .trial)
        XCTAssertEqual(session.divider, .wide)
        session.toggle()
        XCTAssertEqual(session.divider, .normal)
        session.toggle()
        session.interruptTrial()
        XCTAssertEqual(session.divider, .normal)
        session.show(.trial)
        session.close()
        XCTAssertNil(session.page)
        XCTAssertEqual(session.divider, .normal)
        for destination in [Session.Page.recovery, .settings, .arrange] {
            session.show(.trial)
            session.show(destination)
            XCTAssertEqual(session.divider, .normal)
        }
    }

    func testNormalUseHasNoTrialCleanup() {
        var session = Session()
        session.show(.settings)
        session.toggle()
        session.interruptTrial()
        session.close()
        XCTAssertEqual(session.divider, .wide)
        session.show(.settings)
        XCTAssertEqual(session.divider, .normal)
    }
}

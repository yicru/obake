#if SWIFT_PACKAGE
import AppKit
import Testing
@testable import obake

// Run only in a dedicated Mac session. A normal swift test must not take focus
// from the developer, install a shortcut or add status items to their menu bar.
struct WindowTests {
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TEST_APP_WINDOW"] == "1"))
    func accessoryWindow() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = AppController()
        app.delegate = controller
        defer {
            controller.close()
            controller.preferences.stop()
            app.delegate = nil
        }
        // The isolated SwiftPM runner has its own preferences domain.
        UserDefaults.standard.set(false, forKey: "HasSeenSetup")
        app.finishLaunching()

        @MainActor func frontWindow() async throws -> NSWindow {
            // Dispatch AppKit events until the activation request has settled.
            await Task.yield()
            let deadline = Date(timeIntervalSinceNow: 4)
            while (!app.isActive || app.keyWindow == nil) && Date() < deadline {
                if let event = app.nextEvent(matching: .any, until: Date(timeIntervalSinceNow: 0.02),
                                             inMode: .default, dequeue: true) {
                    app.sendEvent(event)
                }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(app.isActive)
            let window = try #require(app.windows.first { $0.delegate === controller })
            #expect(window.isVisible)
            #expect(window.isKeyWindow)
            return window
        }

        let window = try await frontWindow()
        #expect(window.title == String(localized: "window.welcome"))
        controller.beginTrial()
        #expect(window.title == String(localized: "window.welcome"))
        controller.openRecovery()
        #expect(window.title == String(localized: "window.recovery"))
        controller.openPreferences()
        #expect(window.title == String(localized: "window.settings"))
        controller.openGuide()
        #expect(window.title == String(localized: "window.welcome"))
        controller.close()
        _ = controller.applicationShouldHandleReopen(app, hasVisibleWindows: false)
        let reopened = try await frontWindow()
        #expect(reopened === window)
        #expect(reopened.title == String(localized: "window.settings"))
    }
}
#endif

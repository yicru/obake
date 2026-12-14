import AppKit

// Run the regular AppKit event loop, with Launch Services supplying the same
// foreground launch and reopen requests that a Finder double-click would send.
@main
@MainActor
enum WindowTests {
    static func main() {
        UserDefaults.standard.set(false, forKey: "HasSeenSetup")
        Task { @MainActor in
            guard let controller = NSApp.delegate as? AppController else { fail("Missing delegate") }
            let window = await frontWindow("window.welcome", controller)
            controller.beginTrial()
            checkTitle(window, "window.welcome")
            controller.openRecovery()
            checkTitle(window, "window.recovery")
            controller.openPreferences()
            checkTitle(window, "window.settings")
            controller.openGuide()
            checkTitle(window, "window.welcome")
            controller.close()

            let reopen = Process()
            reopen.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            reopen.arguments = [Bundle.main.bundlePath]
            do { try reopen.run() } catch { fail("Reopen failed \(error)") }
            let reopened = await frontWindow("window.settings", controller)
            guard window === reopened else { fail("Reopen created a second window") }
            print("Window tests passed")
            fflush(stdout)
            NSApp.terminate(nil)
        }
        Application.main()
    }

    static func frontWindow(_ title: String.LocalizationValue, _ controller: AppController) async -> NSWindow {
        let deadline = Date(timeIntervalSinceNow: 5)
        repeat {
            try? await Task.sleep(for: .milliseconds(25))
            if NSApp.isActive, let window = NSApp.keyWindow,
               window.isVisible, window.isKeyWindow, window.delegate === controller {
                checkTitle(window, title)
                return window
            }
        } while Date() < deadline
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        fail("Expected active key window. Active \(NSApp.isActive), frontmost \(front), key \(String(describing: NSApp.keyWindow))")
    }

    static func checkTitle(_ window: NSWindow, _ title: String.LocalizationValue) {
        let expected = String(localized: title)
        guard window.title == expected else { fail("Expected \(expected), got \(window.title)") }
    }

    static func fail(_ reason: String) -> Never {
        print(reason)
        exit(1)
    }
}

import AppKit
import Carbon.HIToolbox
import MenuBarCore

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
            guard NSApp.mainMenu != nil else { fail("Missing mainMenu at launch") }
            guard MenuMark.normal.representations.allSatisfy({ $0 is NSBitmapImageRep }),
                  MenuMark.folded.representations.allSatisfy({ $0 is NSBitmapImageRep })
            else { fail("MenuMark icons must be pre-rasterized NSBitmapImageReps") }
            guard let content = window.contentViewController as? SettingsViewController else {
                fail("Missing AppKit content")
            }
            controller.beginTrial()
            checkTitle(window, "window.welcome")
            guard content.trialTitle == String(localized: "trial.question") else {
                fail("Missing trial question")
            }
            controller.applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification))
            guard controller.session.divider == .normal,
                  content.trialTitle == String(localized: "trial.restored")
            else { fail("Trial question did not follow the divider") }
            controller.openRecovery()
            checkTitle(window, "window.recovery")
            controller.openPreferences()
            checkTitle(window, "window.settings")
            guard controller.preferences.updatesIfLoaded == nil else {
                fail("Sparkle updater was loaded when automatic checks are off")
            }
            checkApply(controller.preferences)
            checkSelectionWarnings()
            await checkLiveShortcutRefresh(controller, window)
            controller.openGuide()
            checkTitle(window, "window.welcome")
            controller.beginTrial()
            guard let escape = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
            ) else { fail("Cannot construct Escape event") }
            window.sendEvent(escape)
            guard !window.isVisible, controller.session.page == nil, controller.session.divider == .normal
            else { fail("Escape did not close and restore the trial") }

            let reopen = Process()
            reopen.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            reopen.arguments = [Bundle.main.bundlePath]
            do { try reopen.run() } catch { fail("Reopen failed \(error)") }
            let reopened = await frontWindow("window.settings", controller)
            guard window === reopened else { fail("Reopen created a second window") }
            guard reopened.contentViewController is SettingsViewController else {
                fail("Reopen did not reattach AppKit content")
            }
            print("Window tests passed")
            fflush(stdout)
            NSApp.terminate(nil)
        }
        Application.main()
    }

    static func checkSelectionWarnings() {
        // Simulate a startup collision without taking over another app's keys.
        let preferences = Preferences()
        preferences.resetSelection()
        let busy = HotKeys.Failure(status: OSStatus(eventHotKeyExistsErr))
        preferences.recordRegistrationFailure(busy, for: Shortcut())
        guard let suggestion = preferences.suggestion, preferences.active == nil,
              preferences.shortcutError == formatted("shortcut.busy", Shortcut().label)
        else { fail("Missing warning for the unregistered shortcut") }
        preferences.updateSystemShortcuts([suggestion])
        preferences.select(suggestion)
        guard preferences.active == nil, preferences.canApply, preferences.shortcutError == nil,
              preferences.systemConflict == suggestion
        else { fail("Selecting a suggestion did not switch warnings before Apply") }
        preferences.resetSelection()
        guard preferences.shortcutError != nil, preferences.systemConflict == nil
        else { fail("Reset did not restore the warning for the failed shortcut") }
        preferences.modifiers = .controlCommand
        guard preferences.shortcutError == nil else { fail("Old warning after editing modifiers") }
    }

    static func checkLiveShortcutRefresh(_ controller: AppController, _ window: NSWindow) async {
        let preferences = controller.preferences
        // Leave the real system settings untouched. Seed a stale snapshot twice
        // so one refresh on opening or activating the window cannot pass.
        for _ in 0..<2 {
            guard let actual = HotKeys.systemShortcuts(), let selection = preferences.selection else {
                fail("Cannot inspect system shortcuts")
            }
            var stale = actual
            stale.formSymmetricDifference([selection])
            preferences.updateSystemShortcuts(stale)
            let deadline = Date(timeIntervalSinceNow: 6)
            while preferences.systemShortcuts != actual, Date() < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard NSApp.isActive, window.isKeyWindow, controller.session.page == .settings,
                  preferences.systemShortcuts == actual,
                  (preferences.systemConflict != nil) == actual.contains(selection)
            else { fail("System warning did not refresh while Settings stayed in front") }
        }
    }

    static func checkApply(_ preferences: Preferences) {
        preferences.resetSelection()
        preferences.apply()
        guard preferences.active == Shortcut(), !preferences.canApply else { fail("Default still pending") }
        guard let system = preferences.systemShortcuts else { fail("Cannot read system shortcuts") }
        if let suggestion = preferences.suggestion {
            preferences.select(suggestion)
            guard preferences.active == Shortcut(), preferences.selection == suggestion,
                  preferences.canApply, !system.contains(suggestion)
            else { fail("Suggestion changed the registration or picked a system shortcut") }
        }
        preferences.letter = "K"
        guard preferences.canApply else { fail("Edited shortcut did not enable Apply") }
        preferences.apply()
        guard preferences.active?.letter == "K", !preferences.canApply else { fail("Edit still pending") }
        preferences.resetSelection()
        guard preferences.canApply else { fail("Reset did not enable Apply") }
        preferences.apply()
        guard preferences.active == Shortcut(), !preferences.canApply else { fail("Reset still pending") }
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
        let visible = NSApp.windows.filter { $0.isVisible && $0.delegate === controller }
        fail("Expected \(String(localized: title)). Visible \(visible.map(\.title)), active \(NSApp.isActive), frontmost \(front)")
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

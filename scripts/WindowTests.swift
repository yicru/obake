import AppKit
import Carbon.HIToolbox
import MenuBarCore
import SwiftUI

@MainActor private protocol HostingSurface {
    var sizingOptions: NSHostingSizingOptions { get }
}
extension NSHostingView: HostingSurface {}

// On a runner without an AX client SwiftUI need not materialize its virtual
// accessibility children. Measure real controls in their hosting windows and
// deliver local mouse events without requesting any system permissions.
struct ControlProbe: NSViewRepresentable {
    final class Marker: NSView {
        var controlName = ""
    }

    let name: String

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {
        view.controlName = name
    }

    static func rect(_ name: String, in window: NSWindow) -> NSRect? {
        // A grouped Form can retain and reuse offscreen row hosts.
        func locate(in view: NSView) -> NSRect? {
            guard !view.isHidden else { return nil }
            if let marker = view as? Marker, marker.controlName == name {
                return view.convert(view.bounds, to: nil)
            }
            for child in view.subviews {
                if let rect = locate(in: child) { return rect }
            }
            return nil
        }
        guard let root = window.contentView else { return nil }
        return locate(in: root)
    }
}

// Run the regular AppKit event loop, with Launch Services supplying the same
// foreground launch and reopen requests that a Finder double-click would send.
@main
@MainActor
enum WindowTests {
    static func main() {
        UserDefaults.standard.set(false, forKey: "HasSeenSetup")
        ExpansionPreferences().save(to: .standard)
        Task { @MainActor in
            guard let controller = NSApp.delegate as? AppController else { fail("Missing delegate") }
            let window = await frontWindow("window.welcome", controller)
            guard NSApp.mainMenu != nil else { fail("Missing mainMenu at launch") }
            guard MenuMark.normal.representations.allSatisfy({ $0 is NSBitmapImageRep }),
                  MenuMark.folded.representations.allSatisfy({ $0 is NSBitmapImageRep })
            else { fail("MenuMark icons must be pre-rasterized NSBitmapImageReps") }
            guard let content = window.contentViewController as? SettingsViewController else {
                fail("Missing SwiftUI content")
            }
            send(36, to: window, characters: "\r")
            try? await Task.sleep(for: .milliseconds(150))
            guard controller.session.page == .trial else { fail("Return did not start the trial") }
            checkTitle(window, "window.welcome")
            guard content.model.trialTitle == String(localized: "trial.question") else {
                fail("Missing trial question")
            }
            controller.applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification))
            guard controller.session.divider == .normal,
                  content.model.trialTitle == String(localized: "trial.restored")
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
            await checkLayouts(controller, content)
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

            try? await Task.sleep(for: .milliseconds(100))
            guard window.contentViewController == nil, controller.preferences.onChange == nil
            else { fail("Closed settings retained the view or its preference subscription") }
            let reopen = Process()
            reopen.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            reopen.arguments = [Bundle.main.bundlePath]
            do { try reopen.run() } catch { fail("Reopen failed \(error)") }
            let reopened = await frontWindow("window.settings", controller)
            guard window === reopened else { fail("Reopen created a second window") }
            guard reopened.contentViewController is SettingsViewController else {
                fail("Reopen did not reattach SwiftUI content")
            }
            print("Window tests passed")
            fflush(stdout)
            NSApp.terminate(nil)
        }
        Application.main()
    }

    static func checkGlass(_ panel: ExpansionPanel) {
        let capsule = panel.model.options.layout == .bar && !panel.model.items.isEmpty
        guard let host = panel.contentView, let surface = host as? HostingSurface,
              surface.sizingOptions.isEmpty, host.layer?.isOpaque == false,
              host.layer?.borderWidth == 0, host.layer?.backgroundColor?.alpha == 0,
              host.layer?.masksToBounds == true,
              host.layer?.cornerCurve == (capsule ? .circular : .continuous),
              host.layer?.cornerRadius == (capsule ? 22 : 20),
              host.bounds.size == panel.frame.size,
              !panel.isOpaque, panel.backgroundColor?.alphaComponent == 0, !panel.hasShadow,
              !panel.styleMask.contains(.titled), panel.styleMask.contains(.nonactivatingPanel),
              panel.styleMask.contains(.fullSizeContentView)
        else { fail("Expected transparent, unsized SwiftUI host without window chrome or shadow") }
        host.layoutSubtreeIfNeeded()
    }

    static func click(_ name: String, in window: NSWindow) async {
        guard let rect = ControlProbe.rect(name, in: window), !rect.isEmpty,
              NSRect(origin: .zero, size: window.frame.size).contains(rect)
        else { fail("Missing or clipped control \(name) in \(window.frame)") }
        let point = NSPoint(x: rect.midX, y: rect.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else { fail("No mouse event") }
            NSApp.postEvent(event, atStart: false)
        }
        try? await Task.sleep(for: .milliseconds(200))
    }

    static func send(_ code: UInt16, to window: NSWindow, characters: String = "") {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { fail("No key") }
        window.sendEvent(event)
    }

    static func checkPanelContent() async {
        guard PanelPreview(environment: [:]) == nil,
              PanelPreview(environment: ["OBAKE_PREVIEW_PANEL": "invalid"]) == nil
        else { fail("Preview must be opt-in") }
        let visible = NSScreen.screens[0].visibleFrame.insetBy(dx: 8, dy: 8)
        let anchor = CGPoint(x: visible.maxX - 20, y: visible.maxY - 10)
        for mode in PanelPreview.Mode.allCases {
            guard let preview = PanelPreview(environment: ["OBAKE_PREVIEW_PANEL": mode.rawValue])
            else { fail("No preview for \(mode)") }
            if let layout = mode.settingsLayout {
                var session = Session()
                session.show(.settings)
                let model = SettingsModel(app: nil, preferences: Preferences(), session: session, preview: layout)
                guard model.options.layout == layout, model.permissions.isEmpty == (layout == .inline)
                else { fail("Wrong settings preview") }
                continue
            }
            let sample = preview.makePanel(visible: visible, anchor: anchor)
            checkGlass(sample)
            guard sample.frame.size == sample.model.size, sample.frame.maxY == anchor.y
            else { fail("Preview must have no rectangular padding outside the glass") }
            if mode == .empty || mode == .permission {
                guard sample.model.items.isEmpty, sample.model.accessibility == (mode == .empty)
                else { fail("Wrong guidance preview") }
            } else {
                guard sample.model.items.count == 10, Set(sample.model.items.map(\.name)).count == 10,
                      sample.model.items.allSatisfy({ $0.icon.isValid }), sample.model.hasFilter == (mode == .filter)
                else { fail("Expected 10 sample apps in \(mode)") }
            }
            sample.close()
        }

        let items = (1...17).map { StatusWindow(id: UInt32($0), pid: getpid(), frame: .zero, onScreen: false) }
        var options = ExpansionPreferences()
        options.showFilter = true
        options.closeOnBlur = false
        for layout in [ExpansionLayout.bar, .list] {
            options.layout = layout
            let denied = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                        accessibility: false)
            denied.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(200))
            checkGlass(denied)
            guard denied.model.items.isEmpty, !denied.model.hasFilter,
                  denied.model.message == String(localized: "layout.axMissing"),
                  denied.model.settingsTitle == String(localized: "login.systemSettings"),
                  denied.frame.height <= 110, denied.frame.width <= 400
            else { fail("Missing compact guidance for denied \(layout)") }
            var openedSettings = false
            var restored = false
            denied.onSettings = { openedSettings = true }
            denied.onRestore = { restored = true }
            await click("panel.settings", in: denied)
            guard openedSettings && !restored else { fail("System Settings click did not request access") }
            await click("panel.restore", in: denied)
            guard restored else { fail("Show All click did not restore the divider") }
            denied.close()
        }
        options.layout = .bar
        let bar = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                 accessibility: true)
        checkGlass(bar)
        guard bar.frame.height == 44, bar.frame.width == 12 + 17 * 32 + 16 * 2,
              !bar.model.hasFilter, bar.model.items.count == 17, bar.model.options.showTooltips
        else { fail("Floating bar must fit every icon with equal end insets") }
        bar.close()

        options.layout = .list
        let filtered = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                      accessibility: true)
        checkGlass(filtered)
        let full = filtered.frame
        guard filtered.model.hasFilter, full.height == 354, full.maxY == anchor.y,
              PanelPlacement.innerRadius == 12, filtered.model.selection.matches.count == 17
        else { fail("Expected ten visible rows") }
        filtered.model.query = "NO MATCH"
        guard filtered.frame.height == 84, filtered.frame.maxY == full.maxY,
              filtered.model.selection.matches.isEmpty
        else { fail("Empty result did not shrink to one row at the same anchor") }
        filtered.model.query = ""
        guard filtered.frame == full else { fail("Clearing did not restore the full list") }
        filtered.close()
    }

    static func checkLayouts(_ controller: AppController, _ content: SettingsViewController) async {
        func checkForm(_ window: NSWindow) async {
            guard let bounds = window.screen?.visibleFrame else { fail("Missing settings display") }
            // Form can replace its row hosts asynchronously after collapsing
            // a section. Wait for the final row and the footer to settle.
            let deadline = Date(timeIntervalSinceNow: 2)
            let layout = content.model.options.layout
            var details = ""
            repeat {
                let updates = ControlProbe.rect("settings.updates", in: window)
                let footer = ControlProbe.rect("settings.footer", in: window)
                details = "\(layout) frame=\(window.frame) screen=\(bounds) updates=\(String(describing: updates)) footer=\(String(describing: footer))"
                let onScreen = window.frame.minY >= bounds.minY - 1 && window.frame.maxY <= bounds.maxY + 1
                if onScreen {
                    if window.frame.height >= bounds.height - 1 {
                        print("Display-limited settings: \(details)")
                        return
                    }
                    if let updates, let footer, updates.minY >= footer.maxY, updates.minY - footer.maxY < 80 {
                        print("Fitted settings: \(details)")
                        return
                    }
                }
                try? await Task.sleep(for: .milliseconds(50))
            } while Date() < deadline
            fail("Settings must fit the Updates row above the footer: \(details)")
        }
        func select(_ layout: ExpansionLayout) async {
            guard let window = content.view.window else { fail("Missing settings window") }
            window.makeKeyAndOrderFront(nil)
            await click("layout." + layout.rawValue, in: window)
            guard content.model.options.layout == layout,
                  content.model.permissions.isEmpty == (layout == .inline),
                  (ControlProbe.rect("settings.restoreHint", in: window) != nil) == (layout == .inline)
            else { fail("Incorrect controls for \(layout)") }
            await checkForm(window)
        }
        await checkPanelContent()
        guard content.model.inline, content.model.permissions.isEmpty,
              content.view.window?.titlebarAppearsTransparent == true
        else { fail("Expected Inline default and a transparent title bar") }
        await checkForm(content.view.window!)
        controller.toggle()
        guard controller.panel == nil, controller.session.divider == .wide else { fail("Inline regression") }
        controller.toggle()
        // A real NSStatusItem provides a macOS 26 fixture without screen or AX access.
        let existing = Set(StatusWindow.read().map(\.id))
        let fixture = NSStatusBar.system.statusItem(withLength: 24)
        fixture.button?.title = "T"
        try? await Task.sleep(for: .milliseconds(250))
        guard let window = fixture.button?.window else { fail("Missing status fixture") }
        func fixtureRect() -> CGRect {
            let frame = window.frame
            return CGRect(x: frame.minX, y: NSScreen.screens[0].frame.maxY - frame.maxY,
                          width: frame.width, height: frame.height)
        }
        guard let original = StatusWindow.read().first(where: {
            !existing.contains($0.id) && $0.matches(fixtureRect())
        }) else { fail("Cannot match the AppKit fixture to a Quartz status window") }
        if NSRunningApplication(processIdentifier: original.pid)?.bundleIdentifier?.lowercased() == "com.apple.controlcenter" {
            let unknown = PanelItem(window: original, position: 2)
            guard unknown.name == formatted("panel.unknown", 2), unknown.icon.isValid
            else { fail("Unidentified item was presented as Control Center") }
        }
        var resolved = original
        resolved.sourcePID = getpid()
        let owner = PanelItem(window: resolved, position: 2)
        guard owner.name == NSRunningApplication.current.localizedName, owner.icon.isValid
        else { fail("Missing resolved app name or icon before screen capture") }
        await select(.bar)
        try? await Task.sleep(for: .milliseconds(250))
        guard let folded = original.current, folded.matches(fixtureRect()), !folded.onScreen,
              StatusWindow.read().filter({ $0.id == original.id }).count == 1 else {
            fail("Lost the fixture after moving it off screen")
        }
        if original.pid != getpid(), !controller.hiddenWindows().contains(folded) {
            fail("The panel did not discover the folded replica")
        }
        print("Matched the status fixture before and after folding")
        // Frame coordinates are global, while the two help actions live in panel coordinates.
        let help = ExpansionPanel(options: controller.preferences.expansion, windows: [],
                                  visible: CGRect(x: 0, y: 0, width: 1400, height: 900),
                                  anchor: CGPoint(x: 1300, y: 850), accessibility: true)
        checkGlass(help)
        guard help.model.settingsTitle == String(localized: "menu.settings"),
              help.model.message == String(localized: "panel.empty")
        else { fail("Missing empty-state actions") }
        help.close()
        guard controller.preferences.expansion.layout == .bar,
              controller.session.divider == .wide else { fail("Floating bar did not fold") }
        controller.toggle()
        guard let panel = controller.panel, panel.isVisible, !panel.model.hasFilter
        else { fail("Missing floating bar") }
        checkGlass(panel)
        controller.toggle()
        guard controller.panel == nil, !panel.isVisible, panel.model.panel == nil,
              panel.contentView == nil, controller.session.divider == .wide
        else { fail("Panel toggle did not release content and preserve folded state") }
        await select(.list)
        guard controller.preferences.expansion.layout == .list, !controller.preferences.expansion.showFilter
        else { fail("Missing vertical list default") }
        var options = controller.preferences.expansion
        options.showFilter = true
        options.closeOnBlur = false
        let items = [1, 2].map { StatusWindow(id: UInt32($0), pid: getpid(), frame: .zero, onScreen: false) }
        let test = ExpansionPanel(options: options, windows: items, visible: NSScreen.screens[0].visibleFrame,
                                  anchor: window.frame.origin, accessibility: true)
        var choice: CGWindowID?
        test.onChoose = { choice = $0.id }
        test.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(300))
        guard test.model.hasFilter, let search = ControlProbe.rect("panel.filter", in: test),
              let symbol = ControlProbe.rect("panel.magnifier", in: test)
        else { fail("Missing magnifier or search control") }
        guard let editor = test.firstResponder as? NSTextView else {
            func describe(_ view: NSView) {
                print(type(of: view), view.frame, view.acceptsFirstResponder)
                view.subviews.forEach(describe)
            }
            describe(test.contentView!)
            fail("Missing focused SwiftUI text field (\(String(describing: test.firstResponder)), key \(test.isKeyWindow))")
        }
        send(125, to: test)
        send(36, to: test)
        guard choice == 2 else { fail("Down/Return chose wrong item") }
        send(126, to: test)
        send(36, to: test)
        guard choice == 1 else { fail("Up/Return chose wrong item") }
        let top = test.frame.maxY
        let searchTop = test.frame.minY + search.maxY
        guard search.minX >= symbol.maxX + 5, search.width > 120,
              ControlProbe.rect("panel.clear", in: test) == nil
        else { fail("Search text must start after the magnifier, with no clear button yet") }
        let insertion = NSRange(location: NSNotFound, length: 0)
        editor.insertText("NO MATCH", replacementRange: insertion)
        editor.setMarkedText("あ", selectedRange: NSRange(location: 1, length: 0), replacementRange: insertion)
        let deadline = Date(timeIntervalSinceNow: 2)
        while test.frame.height != 84, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard test.frame.height == 84, test.frame.maxY == top,
              let after = ControlProbe.rect("panel.filter", in: test),
              abs(test.frame.minY + after.maxY - searchTop) <= 1
        else { fail("Typing did not resize below the search field (\(test.frame), \(search), \(test.model.query))") }
        guard editor.hasMarkedText(), test.firstResponder === editor
        else { fail("Filtering lost the field editor or its marked text") }
        send(53, to: test, characters: "\u{1b}")
        guard test.isVisible else { fail("Escape closed the panel during composition") }
        editor.unmarkText()
        choice = nil
        send(36, to: test)
        guard choice == nil else { fail("Empty filter activated an item") }
        await click("panel.clear", in: test)
        guard test.model.query.isEmpty, test.frame.height == 114, test.frame.maxY == top
        else { fail("Clear did not restore the filtered panel") }
        send(53, to: test)
        guard !test.isVisible else { fail("Escape failed to close panel") }
        await select(.inline)
        guard controller.preferences.expansion.layout == .inline, controller.session.divider == .normal
        else { fail("Did not restore Inline") }
        NSStatusBar.system.removeStatusItem(fixture)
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

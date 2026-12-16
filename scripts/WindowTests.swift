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
        ExpansionPreferences().save(to: .standard)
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

    static func glassContent(_ panel: ExpansionPanel, radius: CGFloat = 20) -> NSView {
        guard let glass = panel.contentView as? NSGlassEffectView,
              let content = glass.contentView, glass.style == .regular,
              glass.cornerRadius == radius, glass.layer?.borderWidth == 0,
              !panel.isOpaque, panel.backgroundColor?.alphaComponent == 0, panel.hasShadow,
              panel.styleMask.contains(.nonactivatingPanel)
        else { fail("Expected transparent, shadowed panel with native glass and radius \(radius)") }
        glass.layoutSubtreeIfNeeded()
        return content
    }

    static func checkMenuLabel(_ label: NSTextField) {
        guard let color = label.textColor, color == .labelColor, !label.allowsVibrancy,
              label.font?.pointSize == 13, label.isEnabled, label.alphaValue == 1
        else { fail("Menu labels must retain their full system color in a non-key window") }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            guard let appearance = NSAppearance(named: name) else { fail("Missing \(name)") }
            appearance.performAsCurrentDrawingAppearance {
                guard let gray = color.usingColorSpace(.genericGray), gray.alphaComponent >= 0.8,
                      name == .aqua ? gray.whiteComponent < 0.25 : gray.whiteComponent > 0.75
                else { fail("Insufficient label contrast in \(name)") }
            }
        }
    }

    static func checkPanelContent() -> [String] {
        var issues = [String]()
        let visible = CGRect(x: 0, y: 0, width: 1400, height: 900)
        let anchor = CGPoint(x: 1300, y: 850)
        // The same host can supply all 17 windows on macOS 26.
        let items = (1...17).map { StatusWindow(id: UInt32($0), pid: getpid(), frame: .zero, onScreen: false) }
        var options = ExpansionPreferences()
        options.showFilter = true
        options.closeOnBlur = false
        for layout in [ExpansionLayout.bar, .list] {
            options.layout = layout
            let denied = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                        accessibility: false)
            let surface = glassContent(denied)
            let actions = surface.subviews.compactMap { $0 as? NSButton }
            let labels = surface.subviews.compactMap { $0 as? NSTextField }
            if surface.subviews.contains(where: { $0 is NSScrollView }) || denied.search != nil ||
                denied.frame.height > 110 || denied.frame.width > 400 {
                issues.append("\(layout) exposed item content without Accessibility (\(denied.frame.size))")
            }
            if let label = labels.first { checkMenuLabel(label) }
            if labels.count != 1 || labels.first?.stringValue != String(localized: "layout.axMissing") ||
                Set(actions.map(\.title)) != [String(localized: "login.systemSettings"), String(localized: "menu.restore")] ||
                !actions.allSatisfy({ surface.bounds.contains($0.frame) && !$0.isHidden && $0.bezelStyle == .glass }) {
                issues.append("\(layout) needs a direct System Settings action and Show All")
            }
            var openedSettings = false
            var restored = false
            denied.onSettings = { openedSettings = true }
            denied.onRestore = { restored = true }
            actions.first { $0.title == String(localized: "login.systemSettings") }?.performClick(nil)
            if !openedSettings || restored { issues.append("System Settings button did not request access") }
            actions.first { $0.title == String(localized: "menu.restore") }?.performClick(nil)
            if !restored { issues.append("Show All button did not restore the divider") }
            denied.close()
        }
        options.layout = .bar
        let bar = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                 accessibility: true)
        let strip = glassContent(bar, radius: bar.frame.height / 2)
        guard bar.frame.height == 44, bar.search == nil,
              let viewport = strip.subviews.compactMap({ $0 as? NSScrollView }).first,
              let icons = viewport.documentView?.subviews.compactMap({ $0 as? PanelButton }),
              icons.count == items.count, let first = icons.first, let last = icons.last,
              first.nameLabel == nil, first.toolTip == NSRunningApplication.current.localizedName,
              first.frame.size == NSSize(width: 32, height: 32), first.highlightRadius == 16,
              first.highlightRadius + viewport.frame.minX == bar.frame.height / 2,
              last.frame.maxX == viewport.frame.width,
              first.icon.frame.size == NSSize(width: 18, height: 18),
              first.icon.frame.midX == first.bounds.midX, first.icon.frame.midY == first.bounds.midY
        else { fail("Floating bar must have concentric icon targets, tooltips and equal end insets") }
        bar.close()

        options.layout = .list
        let filtered = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                      accessibility: true)
        let content = glassContent(filtered)
        guard let field = filtered.search, let cell = field.cell as? NSSearchFieldCell,
              let scroll = content.subviews.compactMap({ $0 as? NSScrollView }).first,
              let buttons = scroll.documentView?.subviews.compactMap({ $0 as? PanelButton }),
              let selected = buttons.first, let label = selected.nameLabel,
              let ordinary = buttons.last?.nameLabel
        else { fail("Missing filterable list") }
        checkMenuLabel(label)
        checkMenuLabel(ordinary)
        guard field.focusRingType == .none, !field.isBezeled, !field.drawsBackground,
              field.font?.pointSize == 13, field.textColor == .labelColor,
              cell.searchButtonCell?.image != nil, cell.cancelButtonCell != nil,
              field.frame.height == 2 * field.cornerRadius, field.frame.minX + field.cornerRadius == 20,
              content.bounds.maxY - field.frame.maxY == field.frame.minX,
              scroll.frame.minX == field.frame.minX, scroll.frame.minY == field.frame.minX,
              selected.highlightRadius == field.cornerRadius, selected.frame.width == field.frame.width,
              selected.frame.height == 30, selected.icon.frame.size == NSSize(width: 18, height: 18),
              selected.icon.frame.midY == selected.bounds.midY, selected.icon.frame.maxX < label.frame.minX,
              selected.highlightedRow, let tint = selected.highlightColor, tint.alphaComponent < 0.3,
              buttons.last?.highlightColor == nil
        else { fail("Check the filter, row insets, icon alignment and selection tint") }
        let full = filtered.frame
        let searchY = field.frame.maxY
        if scroll.frame.height != 300 || !scroll.hasVerticalScroller { issues.append("Expected ten visible rows") }
        field.stringValue = "NO MATCH"
        filtered.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        if filtered.frame.height != full.height - 9 * 30 || filtered.frame.maxY != full.maxY ||
            scroll.frame.height != 30 || scroll.hasVerticalScroller || field.frame.maxY + 9 * 30 != searchY {
            issues.append("Empty result did not shrink to one row at the same anchor (\(filtered.frame.height) pt)")
        }
        field.stringValue = ""
        filtered.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        if filtered.frame != full || field.frame.maxY != searchY ||
            scroll.frame.height != 300 || !scroll.hasVerticalScroller {
            issues.append("Clearing the filter did not restore the full list")
        }
        filtered.close()
        return issues
    }

    static func checkLayouts(_ controller: AppController, _ content: SettingsViewController) async {
        func card(_ layout: String, in view: NSView) -> NSButton? {
            if view.identifier?.rawValue == "layout." + layout { return view as? NSButton }
            for child in view.subviews {
                if let button = card(layout, in: child) { return button }
            }
            return nil
        }
        func showsRestoreHint(_ view: NSView) -> Bool {
            if view.isHidden { return false }
            if let label = view as? NSTextField,
               label.stringValue == String(localized: "settings.restoreHint") { return true }
            return view.subviews.contains { showsRestoreHint($0) }
        }
        var issues = checkPanelContent()
        if !showsRestoreHint(content.view) { issues.append("Missing inline restore hint") }
        guard let bar = card("bar", in: content.view), let list = card("list", in: content.view),
              let inline = card("inline", in: content.view), inline.state == .on,
              content.layoutDetails?.isHidden == true else { fail("Missing Inline default or cards") }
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
        bar.performClick(nil)
        if showsRestoreHint(content.view) { issues.append("Floating bar shows inline restore hint") }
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
        let surface = glassContent(help)
        let actions = surface.subviews.compactMap { $0 as? NSButton }
        guard Set(actions.map(\.title)) == [String(localized: "menu.settings"), String(localized: "menu.restore")],
              actions.allSatisfy({ surface.bounds.contains($0.frame) && !$0.isHidden && $0.bezelStyle == .glass })
        else { fail("The Settings and Show All actions must fit inside the panel") }
        help.close()
        guard controller.preferences.expansion.layout == .bar, content.layoutDetails?.isHidden == false,
              controller.session.divider == .wide else { fail("Floating bar did not fold") }
        controller.toggle()
        guard let panel = controller.panel, panel.isVisible, panel.contentView is NSGlassEffectView,
              panel.search == nil else { fail("Missing floating bar") }
        controller.toggle()
        guard controller.panel == nil, !panel.isVisible, controller.session.divider == .wide
        else { fail("Panel toggle did not preserve folded state") }
        list.performClick(nil)
        if showsRestoreHint(content.view) { issues.append("Vertical list shows inline restore hint") }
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
        guard let search = test.search else { fail("Missing filter") }
        test.makeFirstResponder(search)
        func send(_ code: UInt16) {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: test.windowNumber, context: nil, characters: "",
                charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) else { fail("No key") }
            test.sendEvent(event)
        }
        send(125)
        send(36)
        guard choice == 2 else { fail("Down/Return chose wrong item") }
        send(126)
        send(36)
        guard choice == 1 else { fail("Up/Return chose wrong item") }
        guard let editor = search.currentEditor() as? NSTextView else { fail("Missing field editor") }
        let top = test.frame.maxY
        let searchTop = test.frame.minY + search.frame.maxY
        // Committed input drives the filter. Start composing the next word
        // while the panel is shrinking. Marked text alone need not notify
        // the field delegate until the input method commits the composition.
        let insertion = NSRange(location: NSNotFound, length: 0)
        editor.insertText("NO MATCH", replacementRange: insertion)
        editor.setMarkedText("あ", selectedRange: NSRange(location: 1, length: 0), replacementRange: insertion)
        let deadline = Date(timeIntervalSinceNow: 2)
        while test.frame.height != 76, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard test.frame.height == 76, test.frame.maxY == top,
              test.frame.minY + search.frame.maxY == searchTop
        else { fail("Typing did not resize below the search field (\(test.frame), \(search.frame))") }
        guard editor.hasMarkedText(), search.currentEditor() === editor
        else { fail("Filtering lost the field editor or its marked text") }
        send(53)
        guard test.isVisible else { fail("Escape closed the panel during composition") }
        editor.unmarkText()
        search.stringValue = "NO MATCH"
        test.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: search))
        choice = nil
        send(36)
        guard choice == nil else { fail("Empty filter activated an item") }
        send(53)
        guard !test.isVisible else { fail("Escape failed to close panel") }
        inline.performClick(nil)
        guard controller.preferences.expansion.layout == .inline, controller.session.divider == .normal,
              content.layoutDetails?.isHidden == true else { fail("Did not restore Inline") }
        if !showsRestoreHint(content.view) { issues.append("Inline hint did not return") }
        NSStatusBar.system.removeStatusItem(fixture)
        if !issues.isEmpty { fail(issues.joined(separator: "\n")) }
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

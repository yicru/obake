import AppKit
import Combine
import MenuBarCore
import Sparkle
import SwiftUI

/// AppKit resolves the same name from compiled assets or loose PNG/@2x pairs.
@MainActor
enum MenuMark {
    static func image(folded: Bool) -> NSImage {
        let name = folded ? "menubar-folded" : "menubar-normal"
        let image = Bundle.main.image(forResource: NSImage.Name(name))
            ?? NSImage(named: NSImage.Name(name))
            ?? NSImage(size: NSSize(width: 18, height: 18))
        image.isTemplate = true
        return image
    }
}

#if !WINDOW_TEST
@main
#endif
@MainActor
enum Application {
    static func main() {
        if Bundle.main.bundleURL.pathExtension == "app" {
            LegacyPreferences.migrate()
        }
        let app = NSApplication.shared
        let controller = AppController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

// The guide has no text field or other control guaranteed to own focus.
// Handle a plain Escape within this window even when its scroll view has focus.
private final class AppWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.charactersIgnoringModifiers == "\u{1b}",
           event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
           attachedSheet == nil, let controller = delegate as? AppController,
           controller.session.page == .arrange || controller.session.page == .trial {
            performClose(nil)
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private(set) var session = Session() {
        didSet {
            updateItems()
            // Supply the committed divider value to both the mark and the guide
            // even when AppKit has just deactivated the hosting window.
            if session.page != nil,
               let host = settings?.window?.contentViewController as? NSHostingController<SettingsView> {
                host.rootView = content
                host.view.layoutSubtreeIfNeeded()
            }
        }
    }
    let preferences = Preferences()

    private var content: SettingsView {
        SettingsView(app: self, session: session, preferences: preferences)
    }

    private let control = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let separator = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var settings: NSWindowController?
    private var shortcutRefresh: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
        control.autosaveName = "ManagerControl"
        separator.autosaveName = "ManagerDivider"
        separator.button?.title = "|"
        separator.button?.setAccessibilityLabel(String(localized: "status.divider"))
        control.button?.target = self
        control.button?.action = #selector(click(_:))
        control.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateItems()
        buildMenu()
        preferences.start { [weak self] in self?.toggle() }
        let defaults = UserDefaults.standard
        if let page = session.initialPage(
            hasSeenSetup: defaults.bool(forKey: "HasSeenSetup"),
            hasShortcut: preferences.active != nil,
            bundled: preferences.bundled
        ) {
            show(page)
            defaults.set(true, forKey: "HasSeenSetup")
        }
    }

    private func buildMenu() {
        // Accessory apps have no visible application menu. Supply only the local
        // key equivalents for the frontmost window, without monitoring events.
        let main = NSMenu()
        let commands = NSMenu(title: "obake")
        main.addItem(withTitle: "obake", action: nil, keyEquivalent: "").submenu = commands
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
            if !key.isEmpty {
                commands.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
            }
        }
        add(String(localized: "menu.restore"), #selector(restore))
        menu.addItem(.separator())
        add(String(localized: "menu.settings"), #selector(openPreferences), ",")
        add(String(localized: "menu.arrange"), #selector(openGuide))
        add(String(localized: "menu.recovery"), #selector(openRecovery))
        menu.addItem(.separator())
        if let updates = preferences.updates {
            // Sparkle validates the item and disables it during an update.
            menu.addItem(withTitle: String(localized: "menu.updates"),
                         action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                         keyEquivalent: "").target = updates
        }
        add(String(localized: "menu.quit"), #selector(quit), "q")
        commands.addItem(withTitle: String(localized: "menu.close"),
                         action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
    }

    @objc private func click(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            NSMenu.popUpContextMenu(menu, with: event, for: sender)
            return
        }
        toggle()
    }

    private func toggle() { session.toggle() }

    private func updateItems() {
        let folded = session.divider == .wide
        separator.length = folded ? 5_000 : NSStatusItem.variableLength
        control.button?.image = MenuMark.image(folded: folded)
        control.button?.setAccessibilityLabel(folded
            ? String(localized: "status.button.folded")
            : String(localized: "status.button.normal"))
        control.button?.toolTip = folded
            ? String(localized: "status.tip.folded")
            : String(localized: "status.tip.normal")
    }

    @objc func restore() { session.restore() }
    @objc func openPreferences() { show(.settings) }
    @objc func openGuide() { show(.arrange) }
    @objc func openRecovery() { show(.recovery) }
    @objc func quit() { NSApp.terminate(nil) }

    func beginTrial() { session.show(.trial) }
    func close() { settings?.close() }

    // A status-only launch has no SwiftUI environment for openSettings.
    // All entry points share this one window, including a Finder reopen.
    private func show(_ page: Session.Page) {
        session.show(page)
        preferences.refreshLogin()
        if settings == nil {
            let window = AppWindow(contentViewController: NSHostingController(rootView: content))
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.delegate = self
            window.center()
            settings = NSWindowController(window: window)
        }
        guard let window = settings?.window else { return }
        switch page {
        case .arrange, .trial: window.title = String(localized: "window.welcome")
        case .settings: window.title = String(localized: "window.settings")
        case .recovery: window.title = String(localized: "window.recovery")
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        settings?.showWindow(nil)
        updateShortcutRefresh()
        NSApp.activate()

        // On macOS 26 a cooperative request from an accessory app can leave
        // Finder active. Retry only for this presentation, after launch/menu
        // tracking, and never for a dismissed or minimized window.
        DispatchQueue.main.async { [weak window] in
            guard let window, window.isVisible, !window.isMiniaturized else { return }
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
            window.makeKeyAndOrderFront(nil)
            if !NSApp.isActive { window.orderFrontRegardless() }
        }
    }

    // System shortcuts can change without an activation event. The controller
    // keeps the hosting view after closing, so use actual window visibility.
    private func updateShortcutRefresh() {
        guard session.page == .settings, let window = settings?.window,
              window.occlusionState.contains(.visible) else {
            shortcutRefresh = nil
            return
        }
        guard shortcutRefresh == nil else { return }
        preferences.updateSystemShortcuts(HotKeys.systemShortcuts())
        shortcutRefresh = Timer.publish(every: 2, tolerance: 0.25, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.preferences.updateSystemShortcuts(HotKeys.systemShortcuts())
            }
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { updateShortcutRefresh() }
    func windowWillClose(_ notification: Notification) {
        shortcutRefresh = nil
        session.close()
    }
    func windowDidMiniaturize(_ notification: Notification) { session.interruptTrial() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPreferences()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        preferences.refreshLogin()
        if shortcutRefresh != nil { preferences.updateSystemShortcuts(HotKeys.systemShortcuts()) }
    }
    func applicationDidResignActive(_ notification: Notification) { session.interruptTrial() }
    func applicationDidChangeScreenParameters(_ notification: Notification) { restore() }

    func applicationWillTerminate(_ notification: Notification) {
        restore()
        preferences.stop()
    }
}

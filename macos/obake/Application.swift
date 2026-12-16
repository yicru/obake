import AppKit
import MenuBarCore
import Observation
import Sparkle
import SwiftUI

/// AppKit resolves the same name from compiled assets or loose PNG/@2x pairs.
/// Cache both template images once so toggles and SwiftUI updates do zero I/O.
@MainActor
enum MenuMark {
    static let normal: NSImage = load("menubar-normal")
    static let folded: NSImage = load("menubar-folded")

    static func image(folded: Bool) -> NSImage {
        folded ? Self.folded : Self.normal
    }

    private static func load(_ name: String) -> NSImage {
        let image = Bundle.main.image(forResource: NSImage.Name(name))
            ?? NSImage(named: NSImage.Name(name))
            ?? NSImage(size: NSSize(width: 18, height: 18))
        image.isTemplate = true
        return image
    }
}

@MainActor
@Observable
final class SessionStore {
    var session = Session()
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
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private static let normalAccessibilityLabel = String(localized: "status.button.normal")
    private static let foldedAccessibilityLabel = String(localized: "status.button.folded")
    private static let normalToolTip = String(localized: "status.tip.normal")
    private static let foldedToolTip = String(localized: "status.tip.folded")

    let sessionStore = SessionStore()
    private(set) var session: Session {
        get { sessionStore.session }
        set {
            let oldValue = sessionStore.session
            guard newValue != oldValue else { return }
            sessionStore.session = newValue
            if newValue.divider != oldValue.divider {
                updateItems()
            }
            // Supply the committed divider value to the guide even when AppKit
            // has just deactivated the hosting window during a trial.
            if newValue.page == .trial, newValue.divider != oldValue.divider,
               let host = settings?.window?.contentViewController as? NSHostingController<SettingsView> {
                host.view.layoutSubtreeIfNeeded()
            }
        }
    }
    let preferences = Preferences()

    private var content: SettingsView {
        SettingsView(app: self, sessionStore: sessionStore, preferences: preferences)
    }

    private let control = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let separator = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var contextMenu: NSMenu?
    private var didInstallMainMenu = false
    private var appliedFolded: Bool?
    private var settings: NSWindowController?
    private var savedWindowOrigin: NSPoint?
    private var shortcutRefresh: Timer?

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
        preferences.start { [weak self] in self?.toggle() }
        if preferences.automaticUpdateChecksEnabled {
            DispatchQueue.main.async { [weak self] in
                self?.preferences.startUpdaterIfAutomaticChecksEnabled()
            }
        }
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

    private func ensureContextMenu() -> NSMenu {
        if let contextMenu { return contextMenu }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        add(String(localized: "menu.restore"), #selector(restore))
        menu.addItem(.separator())
        add(String(localized: "menu.settings"), #selector(openPreferences), ",")
        add(String(localized: "menu.arrange"), #selector(openGuide))
        add(String(localized: "menu.recovery"), #selector(openRecovery))
        menu.addItem(.separator())
        if preferences.bundled {
            // Defer Sparkle startup until requested; validateMenuItem disables it during an update.
            add(String(localized: "menu.updates"), #selector(checkForUpdates(_:)))
        }
        add(String(localized: "menu.quit"), #selector(quit), "q")
        contextMenu = menu
        return menu
    }

    private func ensureMainMenu() {
        guard !didInstallMainMenu else { return }
        didInstallMainMenu = true
        // Accessory apps have no visible application menu. Supply only the local
        // key equivalents for the frontmost window, without monitoring events.
        let main = NSMenu()
        let commands = NSMenu(title: "obake")
        main.addItem(withTitle: "obake", action: nil, keyEquivalent: "").submenu = commands
        commands.addItem(withTitle: String(localized: "menu.settings"),
                         action: #selector(openPreferences), keyEquivalent: ",").target = self
        commands.addItem(withTitle: String(localized: "menu.quit"),
                         action: #selector(quit), keyEquivalent: "q").target = self
        commands.addItem(withTitle: String(localized: "menu.close"),
                         action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkForUpdates(_:)) {
            guard let updates = preferences.updatesIfLoaded else { return preferences.bundled }
            return updates.updater.canCheckForUpdates
        }
        return true
    }

    @objc private func checkForUpdates(_ sender: Any?) {
        preferences.updates?.checkForUpdates(sender)
    }

    @objc private func click(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            NSMenu.popUpContextMenu(ensureContextMenu(), with: event, for: sender)
            return
        }
        toggle()
    }

    private func toggle() { session.toggle() }

    private func updateItems() {
        let folded = session.divider == .wide
        guard appliedFolded != folded else { return }
        appliedFolded = folded
        separator.length = folded ? 5_000 : NSStatusItem.variableLength
        control.button?.image = MenuMark.image(folded: folded)
        control.button?.setAccessibilityLabel(folded
            ? Self.foldedAccessibilityLabel
            : Self.normalAccessibilityLabel)
        control.button?.toolTip = folded
            ? Self.foldedToolTip
            : Self.normalToolTip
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
        if page == .settings {
            preferences.refreshLogin()
        }
        ensureMainMenu()
        if settings == nil {
            let window = AppWindow(contentViewController: NSHostingController(rootView: content))
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.delegate = self
            window.center()
            settings = NSWindowController(window: window)
        } else if let window = settings?.window, window.contentViewController == nil {
            window.contentViewController = NSHostingController(rootView: content)
            if let origin = savedWindowOrigin {
                window.setFrameOrigin(origin)
            } else {
                window.center()
            }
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

    private func stopShortcutRefresh() {
        shortcutRefresh?.invalidate()
        shortcutRefresh = nil
    }

    // System shortcuts can change without an activation event. Only poll while
    // the Settings window is actually visible and unoccluded.
    private func updateShortcutRefresh() {
        guard session.page == .settings, let window = settings?.window,
              window.isVisible, !window.isMiniaturized,
              window.occlusionState.contains(.visible) else {
            stopShortcutRefresh()
            return
        }
        guard shortcutRefresh == nil else { return }
        preferences.updateSystemShortcuts(HotKeys.systemShortcuts())
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.preferences.updateSystemShortcuts(HotKeys.systemShortcuts())
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        shortcutRefresh = timer
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { updateShortcutRefresh() }
    func windowWillClose(_ notification: Notification) {
        stopShortcutRefresh()
        if let window = settings?.window {
            savedWindowOrigin = window.frame.origin
            // Release the SwiftUI hosting graph after AppKit finishes closing,
            // while keeping the AppWindow instance for single-window reopens.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, !window.isVisible, self.session.page == nil else { return }
                window.contentViewController = nil
            }
        }
        session.close()
    }
    func windowDidMiniaturize(_ notification: Notification) {
        stopShortcutRefresh()
        session.interruptTrial()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPreferences()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if session.page == .settings {
            preferences.refreshLogin()
            if shortcutRefresh != nil {
                preferences.updateSystemShortcuts(HotKeys.systemShortcuts())
            }
        }
    }
    func applicationDidResignActive(_ notification: Notification) { session.interruptTrial() }
    func applicationDidChangeScreenParameters(_ notification: Notification) { restore() }

    func applicationWillTerminate(_ notification: Notification) {
        stopShortcutRefresh()
        restore()
        preferences.stop()
    }
}

import AppKit
import MenuBarCore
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
        let app = NSApplication.shared
        let controller = AppController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    @Published private(set) var session = Session() {
        didSet { updateItems() }
    }
    let preferences = Preferences()

    private let control = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let separator = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var settings: NSWindowController?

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
            let root = SettingsView(app: self, preferences: preferences)
            let window = NSWindow(contentViewController: NSHostingController(rootView: root))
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

        // An accessory app can still be launching or tracking the status menu.
        // Request activation once AppKit has ordered the window and returned to
        // the event loop. Never bring back a window the user just dismissed.
        DispatchQueue.main.async { [weak window] in
            guard let window, window.isVisible, !window.isMiniaturized else { return }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            if !NSApp.isActive { window.orderFrontRegardless() }
        }
    }

    func windowWillClose(_ notification: Notification) { session.close() }
    func windowDidMiniaturize(_ notification: Notification) { session.interruptTrial() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPreferences()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) { preferences.refreshLogin() }
    func applicationDidResignActive(_ notification: Notification) { session.interruptTrial() }
    func applicationDidChangeScreenParameters(_ notification: Notification) { restore() }

    func applicationWillTerminate(_ notification: Notification) {
        restore()
        preferences.stop()
    }
}

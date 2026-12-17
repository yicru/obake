import AppKit
import MenuBarCore

// This delegate runs instead of AppController. No status items, migration,
// global keys, AX discovery, ScreenCaptureKit or updater in screenshot mode.
@MainActor
final class PanelPreview: NSObject, NSApplicationDelegate, NSWindowDelegate {
    enum Mode: String, CaseIterable {
        case list, filter = "list-filter", bar, permission, empty, unavailable
        case inlineSettings = "settings-mode1", barSettings = "settings-mode2", listSettings = "settings-mode3"

        case permissions = "settings-permissions", arrange = "settings-arrange"
        case shortcut = "settings-shortcut", conflict = "settings-shortcut-conflict", general = "settings-general"

        var settingsPane: Session.Pane? {
            switch self {
            case .inlineSettings, .barSettings, .listSettings: .expansion
            case .permissions: .permissions
            case .arrange: .arrange
            case .shortcut, .conflict: .shortcut
            case .general: .general
            default: nil
            }
        }

        var settingsLayout: ExpansionLayout {
            switch self {
            case .barSettings: .bar
            case .listSettings, .permissions: .list
            default: .inline
            }
        }
    }

    let mode: Mode
    private let appearance: String?
    private var window: NSWindow?

    init?(environment: [String: String]) {
        guard let value = environment["OBAKE_PREVIEW_PANEL"], let mode = Mode(rawValue: value) else { return nil }
        self.mode = mode
        appearance = environment["OBAKE_PREVIEW_APPEARANCE"]
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        switch appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: break
        }
        if mode.settingsPane != nil {
            window = AppWindow.make(content: makeSettings())
        } else if let screen = NSScreen.screens.first {
            let visible = ExpansionPanel.available(on: screen)
            let anchor = ExpansionPanel.anchor(on: screen, x: visible.maxX - 96)
            window = makePanel(visible: visible, anchor: anchor)
        }
        guard let window else { NSApp.terminate(nil); return }
        window.appearance = NSApp.appearance
        window.delegate = self
        NSApp.activate(ignoringOtherApps: true)
        // Bypass present(), which would try to resolve and capture live items.
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    func makeSettings() -> SettingsViewController {
        var session = Session()
        session.show(mode.settingsPane ?? .expansion)
        let preferences = Preferences()
        preferences.resetSelection()
        preferences.updateSystemShortcuts(mode == .conflict ? [Shortcut()] : [])
        let content = SettingsViewController(app: nil, preferences: preferences, session: session,
                                             preview: mode.settingsLayout)
        preferences.onChange = { [weak content] in content?.model.objectWillChange.send() }
        return content
    }

    func makePanel(visible: CGRect, anchor: CGPoint) -> ExpansionPanel {
        var options = ExpansionPreferences()
        options.layout = mode == .bar ? .bar : .list
        options.showFilter = mode == .filter
        options.closeOnBlur = false
        let items = mode == .permission || mode == .empty || mode == .unavailable ? [] : Self.samples()
        return ExpansionPanel(options: options, items: items, visible: visible, anchor: anchor,
                              accessibility: mode != .permission, unavailable: mode == .unavailable)
    }

    static func samples() -> [PanelItem] {
        let applications = [
            ("Finder", "com.apple.finder"), ("Safari", "com.apple.Safari"),
            ("Mail", "com.apple.mail"), ("Messages", "com.apple.MobileSMS"),
            ("Calendar", "com.apple.iCal"), ("Music", "com.apple.Music"),
            ("Notes", "com.apple.Notes"), ("Photos", "com.apple.Photos"),
            ("Maps", "com.apple.Maps"), ("Terminal", "com.apple.Terminal")
        ]
        return applications.enumerated().map { index, sample in
            let window = StatusWindow(id: UInt32(index + 1), pid: getpid(), frame: .zero, onScreen: false)
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: sample.1)
            let icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSApp.applicationIconImage!
            return PanelItem(window: window, name: sample.0, icon: icon)
        }
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }
}

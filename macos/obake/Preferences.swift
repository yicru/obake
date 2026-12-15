import Combine
import Foundation
import MenuBarCore
import ServiceManagement
import Sparkle

func formatted(_ key: String.LocalizationValue, _ values: CVarArg...) -> String {
    String(format: String(localized: key), locale: .current, arguments: values)
}

@MainActor
final class Preferences: ObservableObject {
    private static let key = "ToggleShortcut"
    private let keys = HotKeys()
    @Published var modifiers: Shortcut.Modifiers
    @Published var letter: Character
    @Published private(set) var active: Shortcut?
    @Published private(set) var shortcutError: String?
    @Published private(set) var systemShortcuts: Set<Shortcut>?
    @Published private(set) var lastShortcutPress: Date?
    private var rejected = Set<Shortcut>()
    @Published private(set) var login: SMAppService.Status?
    @Published private(set) var loginError: String?

    // A bare SwiftPM executable has no feed, public key or app bundle to update.
    private(set) lazy var updates: SPUStandardUpdaterController? = bundled
        ? SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        : nil

    var bundled: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    var selection: Shortcut? { Shortcut(modifiers, letter) }
    var canApply: Bool { selection != nil && selection != active }
    var suggestion: Shortcut? {
        selection?.alternative(active: active, excluding: rejected.union(systemShortcuts ?? []))
    }

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.key) ?? ""
        let shortcut = Shortcut(saved: saved) ?? Shortcut()
        modifiers = shortcut.modifiers
        letter = shortcut.letter
    }

    func start(toggle: @escaping () -> Void) {
        keys.toggle = { [weak self] in
            self?.lastShortcutPress = Date()
            toggle()
        }
        apply()
    }

    func stop() { keys.stop() }

    func refreshSystemShortcuts() {
        systemShortcuts = HotKeys.systemShortcuts()
    }

    func select(_ shortcut: Shortcut) {
        modifiers = shortcut.modifiers
        letter = shortcut.letter
    }

    func resetSelection() { select(Shortcut()) }

    func apply() {
        guard canApply, let selection else { return }
        refreshSystemShortcuts()
        do {
            try keys.apply(selection)
            active = keys.active
            lastShortcutPress = nil
            rejected.remove(selection)
            UserDefaults.standard.set(selection.value, forKey: Self.key)
            shortcutError = keys.failedToRelease
                ? String(localized: "shortcut.releaseError")
                : nil
        } catch {
            rejected.insert(selection)
            let failure = error as? HotKeys.Failure
            if failure?.alreadyRegistered == true {
                shortcutError = formatted("shortcut.busy", selection.label)
            } else if active == nil {
                shortcutError = formatted("shortcut.startError", selection.label, failure?.status ?? -1)
            } else {
                shortcutError = formatted("shortcut.changeError", selection.label, failure?.status ?? -1)
            }
        }
    }

    func refreshLogin() {
        login = bundled ? SMAppService.mainApp.status : nil
    }

    func setLogin(_ enabled: Bool) {
        refreshLogin()
        loginError = nil
        defer { refreshLogin() }
        do {
            switch (login, enabled) {
            case (.notRegistered, true): try SMAppService.mainApp.register()
            case (.enabled, false), (.requiresApproval, false): try SMAppService.mainApp.unregister()
            default: break
            }
        } catch {
            loginError = formatted("login.error", error.localizedDescription)
        }
    }
}

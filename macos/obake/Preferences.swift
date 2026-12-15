import Combine
import Foundation
import MenuBarCore
import ServiceManagement
import Sparkle

func formatted(_ key: String.LocalizationValue, _ value: CVarArg) -> String {
    String.localizedStringWithFormat(String(localized: key), value)
}

@MainActor
final class Preferences: ObservableObject {
    private static let key = "ToggleShortcut"
    private let keys = HotKeys()
    @Published var modifiers: Shortcut.Modifiers
    @Published var letter: Character
    @Published private(set) var active: Shortcut?
    @Published private(set) var shortcutError: String?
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

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.key) ?? ""
        let shortcut = Shortcut(saved: saved) ?? Shortcut()
        modifiers = shortcut.modifiers
        letter = shortcut.letter
    }

    func start(toggle: @escaping () -> Void) {
        keys.toggle = toggle
        apply()
    }

    func stop() { keys.stop() }

    func resetSelection() {
        modifiers = Shortcut().modifiers
        letter = Shortcut().letter
    }

    func apply() {
        guard canApply, let selection else { return }
        do {
            try keys.apply(selection)
            active = keys.active
            UserDefaults.standard.set(selection.value, forKey: Self.key)
            shortcutError = keys.failedToRelease
                ? String(localized: "shortcut.releaseError")
                : nil
        } catch {
            let code = (error as? HotKeys.Failure)?.status ?? -1
            shortcutError = active == nil
                ? formatted("shortcut.startError", code)
                : formatted("shortcut.changeError", code)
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

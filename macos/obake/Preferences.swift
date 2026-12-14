import Combine
import Foundation
import MenuBarCore
import ServiceManagement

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

    var bundled: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    var selection: Shortcut? { Shortcut(modifiers, letter) }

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
        guard let selection else { return }
        do {
            try keys.apply(selection)
            active = keys.active
            UserDefaults.standard.set(selection.value, forKey: Self.key)
            shortcutError = keys.failedToRelease
                ? String(localized: "以前のキーを解放できません。obake を再起動してください。")
                : nil
        } catch {
            let code = (error as? HotKeys.Failure)?.status ?? -1
            shortcutError = active == nil
                ? String(localized: "キーを登録できませんでした（\(code)）。印をクリックするか、設定で別のキーを選んでください。")
                : String(localized: "新しいキーを登録できませんでした（\(code)）。前のキーを引き続き使えます。別の組み合わせを選んでください。")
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
            loginError = String(localized: "ログイン項目を変更できませんでした。\(error.localizedDescription)")
        }
    }
}

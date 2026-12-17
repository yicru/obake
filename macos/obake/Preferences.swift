import Foundation
import MenuBarCore
import ServiceManagement
import Sparkle

func formatted(_ key: String.LocalizationValue, _ values: CVarArg...) -> String {
    String(format: String(localized: key), locale: .current, arguments: values)
}

@MainActor
protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginService {}

@MainActor
final class Preferences {
    private static let key = "ToggleShortcut"
    private static let automaticChecksKey = "SUEnableAutomaticChecks"

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .medium
        return formatter
    }()

    private let keys = HotKeys()
    var onChange: (() -> Void)?

    var expansion = ExpansionPreferences(defaults: .standard) {
        didSet {
            guard expansion != oldValue else { return }
            expansion.save(to: .standard)
            notifyChange()
        }
    }

    var modifiers: Shortcut.Modifiers {
        didSet { if modifiers != oldValue { notifyChange() } }
    }
    var letter: Character {
        didSet { if letter != oldValue { notifyChange() } }
    }
    private(set) var active: Shortcut? {
        didSet { if active != oldValue { notifyChange() } }
    }
    private var registrationFailure: (shortcut: Shortcut, message: String)? {
        didSet { notifyChange() }
    }
    private(set) var systemShortcuts: Set<Shortcut>? {
        didSet { if systemShortcuts != oldValue { notifyChange() } }
    }
    private(set) var lastShortcutPress: Date? {
        didSet { if lastShortcutPress != oldValue { notifyChange() } }
    }
    private var rejected = Set<Shortcut>()
    private let loginService: (any LoginService)?
    private(set) var login: SMAppService.Status? {
        didSet { if login != oldValue { notifyChange() } }
    }
    private(set) var loginError: String? {
        didSet { if loginError != oldValue { notifyChange() } }
    }

    // Defer Sparkle controller creation until the user clicks Check for Updates
    // or enables automatic checks, keeping launch and idle overhead at zero.
    private var _updates: SPUStandardUpdaterController?
    let bundled: Bool

    var updatesIfLoaded: SPUStandardUpdaterController? { _updates }

    // A bare SwiftPM executable has no feed, public key or app bundle to update.
    var updates: SPUStandardUpdaterController? {
        guard bundled else { return nil }
        if _updates == nil {
            _updates = SPUStandardUpdaterController(
                startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
            )
        }
        return _updates
    }

    func checkForUpdates(_ sender: Any? = nil) {
        guard let updates, updates.updater.canCheckForUpdates else { return }
        updates.checkForUpdates(sender)
    }

    var automaticUpdateChecksEnabled: Bool {
        get {
            guard bundled else { return false }
            if let updater = _updates?.updater {
                return updater.automaticallyChecksForUpdates
            }
            return UserDefaults.standard.bool(forKey: Self.automaticChecksKey)
        }
        set {
            guard bundled else { return }
            if newValue {
                updates?.updater.automaticallyChecksForUpdates = true
            } else if let updater = _updates?.updater {
                updater.automaticallyChecksForUpdates = false
            } else {
                UserDefaults.standard.set(false, forKey: Self.automaticChecksKey)
            }
            notifyChange()
        }
    }

    var selection: Shortcut? { Shortcut(modifiers, letter) }
    var canApply: Bool { selection != nil && selection != active }
    var shortcutError: String? {
        if let registrationFailure, registrationFailure.shortcut == selection {
            return registrationFailure.message
        }
        // Failure to release the previous binding is independent of the pickers.
        return keys.failedToRelease ? String(localized: "shortcut.releaseError") : nil
    }
    var systemConflict: Shortcut? {
        guard let selection, systemShortcuts?.contains(selection) == true else { return nil }
        return selection
    }
    var suggestion: Shortcut? {
        selection?.alternative(active: active, excluding: rejected, and: systemShortcuts)
    }

    var formattedLastShortcutPress: String? {
        guard let lastShortcutPress else { return nil }
        return Self.timeFormatter.string(from: lastShortcutPress)
    }

    init(loginService: (any LoginService)? = nil) {
        let isApp = Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
        bundled = isApp
        self.loginService = loginService ?? (isApp ? SMAppService.mainApp : nil)

        let saved = UserDefaults.standard.string(forKey: Self.key) ?? ""
        let shortcut = Shortcut(saved: saved) ?? Shortcut()
        modifiers = shortcut.modifiers
        letter = shortcut.letter
    }

    private func notifyChange() {
        onChange?()
    }

    func start(toggle: @escaping () -> Void) {
        keys.toggle = { [weak self] in
            self?.lastShortcutPress = Date()
            toggle()
        }
        apply(refreshSystemShortcuts: false)
    }

    func startUpdaterIfAutomaticChecksEnabled() {
        guard automaticUpdateChecksEnabled else { return }
        _ = updates
    }

    func stop() { keys.stop() }

    func updateSystemShortcuts(_ shortcuts: Set<Shortcut>?) {
        if systemShortcuts != shortcuts { systemShortcuts = shortcuts }
    }

    func select(_ shortcut: Shortcut) {
        let changed = modifiers != shortcut.modifiers || letter != shortcut.letter
        guard changed else { return }
        // Avoid firing onChange twice when both pickers change together.
        let handler = onChange
        onChange = nil
        modifiers = shortcut.modifiers
        letter = shortcut.letter
        onChange = handler
        notifyChange()
    }

    func resetSelection() { select(Shortcut()) }

    func useSuggestion(_ shortcut: Shortcut) {
        // A system shortcut may have become enabled since the last refresh.
        updateSystemShortcuts(HotKeys.systemShortcuts())
        guard shortcut == suggestion else { return }
        select(shortcut)
        apply(refreshSystemShortcuts: false)
    }

    func apply() {
        apply(refreshSystemShortcuts: true)
    }

    private func apply(refreshSystemShortcuts: Bool) {
        guard canApply, let selection else { return }
        if refreshSystemShortcuts {
            updateSystemShortcuts(HotKeys.systemShortcuts())
        }
        do {
            try keys.apply(selection)
            active = keys.active
            lastShortcutPress = nil
            rejected.remove(selection)
            UserDefaults.standard.set(selection.value, forKey: Self.key)
            registrationFailure = nil
        } catch {
            recordRegistrationFailure(error, for: selection)
        }
    }

    func recordRegistrationFailure(_ error: Error, for shortcut: Shortcut) {
        rejected.insert(shortcut)
        let failure = error as? HotKeys.Failure
        let message: String
        if failure?.alreadyRegistered == true {
            message = formatted("shortcut.busy", shortcut.label)
        } else if active == nil {
            message = formatted("shortcut.startError", shortcut.label, failure?.status ?? -1)
        } else {
            message = formatted("shortcut.changeError", shortcut.label, failure?.status ?? -1)
        }
        registrationFailure = (shortcut, message)
    }

    func refreshLogin() {
        // The main app can have no login item yet. Both the switch and its
        // action must treat that state as off and allow a first registration.
        let status = loginService?.status
        let normalized = status == .notFound ? .notRegistered : status
        if login != normalized { login = normalized }
    }

    func setLogin(_ enabled: Bool) {
        guard let loginService else { return }
        refreshLogin()
        if loginError != nil { loginError = nil }
        defer { refreshLogin() }
        do {
            switch (login, enabled) {
            case (.notRegistered, true): try loginService.register()
            case (.enabled, false), (.requiresApproval, false): try loginService.unregister()
            default: break
            }
        } catch {
            loginError = formatted("login.error", error.localizedDescription)
        }
    }
}

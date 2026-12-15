import AppKit
import MenuBarCore
import ServiceManagement
import Sparkle
import SwiftUI

struct SettingsView: View {
    let app: AppController
    let session: Session
    @ObservedObject var preferences: Preferences

    private var folded: Bool { session.divider == .wide }
    var trialTitle: LocalizedStringKey { folded ? "trial.question" : "trial.restored" }

    var body: some View {
        VStack(spacing: 0) {
            switch session.page {
            case .arrange, .trial:
                guide
            case .recovery:
                recovery
            case .settings, nil:
                settings
            }
        }
        .frame(minWidth: 540, idealWidth: 580, minHeight: 420, idealHeight: 490)
        .onExitCommand(perform: app.close)
    }

    private var status: some View {
        HStack {
            Image(nsImage: MenuMark.image(folded: folded))
                .renderingMode(.template).accessibilityHidden(true)
            if folded {
                Text("status.folded")
            } else {
                Text("status.normal")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var settings: some View {
        VStack(spacing: 0) {
            HStack {
                status
                Spacer()
                Button("settings.arrange", action: app.openGuide)
                Button("settings.recovery", action: app.openRecovery)
            }
            .padding()
            Form {
                Section {
                    HStack {
                        Text("shortcut.title").bold()
                        Spacer()
                        if let active = preferences.active {
                            Text(verbatim: formatted("shortcut.active", active.label))
                        } else {
                            Text("shortcut.inactive")
                        }
                    }
                    HStack {
                        Picker("shortcut.modifiers", selection: $preferences.modifiers) {
                            ForEach(Shortcut.Modifiers.allCases, id: \.self) { modifier in
                                Text(verbatim: modifier.label).tag(modifier)
                            }
                        }
                        .labelsHidden().frame(width: 110)
                        Picker("shortcut.letter", selection: $preferences.letter) {
                            ForEach(Shortcut.letters, id: \.self) { letter in
                                Text(verbatim: String(letter)).tag(letter)
                            }
                        }
                        .labelsHidden().frame(width: 70)
                        Button("shortcut.apply", action: preferences.apply)
                            .buttonStyle(.borderedProminent)
                            .tint(preferences.canApply ? Color.accentColor : Color.gray)
                            .disabled(!preferences.canApply)
                        Spacer()
                        Button("shortcut.reset", action: preferences.resetSelection)
                            .buttonStyle(.link)
                    }
                    shortcutHelp
                }
                .onAppear(perform: preferences.refreshSystemShortcuts)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    preferences.refreshSystemShortcuts()
                }
                Section {
                    login
                    if let error = preferences.loginError { warning(error) }
                    if let updater = preferences.updates?.updater {
                        UpdateToggle(updater: updater)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Button("menu.restore", action: app.restore)
                Text("settings.restoreHint")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                quitButton
            }
            .padding()
        }
    }

    @ViewBuilder private var shortcutHelp: some View {
        if let error = preferences.shortcutError { warning(error) }
        if let shortcuts = preferences.systemShortcuts {
            if let choice = preferences.selection, shortcuts.contains(choice) {
                warning(formatted("shortcut.systemConflict", choice.label))
            }
        } else {
            warning(String(localized: "shortcut.systemUnavailable"))
        }
        if let active = preferences.active {
            HStack {
                Text(verbatim: formatted("shortcut.test", active.label))
                Spacer()
                if let press = preferences.lastShortcutPress {
                    let time = press.formatted(date: .omitted, time: .standard)
                    Text(verbatim: formatted("shortcut.received", time)).monospacedDigit()
                } else {
                    Text("shortcut.waiting").foregroundStyle(.secondary)
                }
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("shortcut.conflicts")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let suggestion = preferences.suggestion {
                Button(formatted("shortcut.suggest", suggestion.label)) {
                    preferences.select(suggestion)
                }
                .buttonStyle(.link)
            }
        }
    }

    @ViewBuilder private var login: some View {
        switch preferences.login {
        case .notRegistered, .enabled:
            Toggle("login.title", isOn: Binding(
                get: { preferences.login == .enabled },
                set: preferences.setLogin
            ))
            .toggleStyle(.switch)
        case .requiresApproval:
            Text("login.approval")
            HStack {
                Button("login.systemSettings") { SMAppService.openSystemSettingsLoginItems() }
                Button("login.remove") { preferences.setLogin(false) }
            }
        case nil:
            Text("login.unbundled")
        default:
            Text("login.unavailable")
        }
    }

    private func warning(_ message: String) -> some View {
        Label {
            Text(verbatim: message)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var guide: some View {
        let tried = session.page == .trial
        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 58, height: 58)
                        .accessibilityHidden(true)
                    if tried {
                        Text(trialTitle).font(.title2.bold())
                        if folded {
                            Text("trial.check")
                        } else {
                            Text("trial.next")
                        }
                        status
                    } else {
                        Text("guide.title").font(.title2.bold())
                        arrangement
                        Text("guide.drag")
                        Text("guide.privacy")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let active = preferences.active {
                        Text(verbatim: formatted("guide.toggle", active.label))
                        if active == Shortcut() && !tried {
                            Text("guide.defaultKeys")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    if let error = preferences.shortcutError {
                        warning(error)
                    }
                    Button("guide.setShortcut", action: app.openPreferences)
                    Button("menu.recovery", action: app.openRecovery)
                        .buttonStyle(.link)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 32).padding(.vertical, 20)
            }
            SwiftUI.Divider()
            HStack {
                if tried {
                    Button("trial.retry", action: app.openGuide)
                    Spacer()
                    if folded {
                        Button("trial.finish", action: app.close)
                            .keyboardShortcut(.defaultAction)
                    } else {
                        Button("trial.done", action: app.close).keyboardShortcut(.defaultAction)
                    }
                } else {
                    Button("guide.later", action: app.close)
                    Spacer()
                    Button("guide.try", action: app.beginTrial)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding()
        }
    }

    private var arrangement: some View {
        HStack(spacing: 14) {
            Label("guide.hide", systemImage: "cloud")
            SwiftUI.Divider().frame(height: 22).overlay(.primary)
            Label("guide.keep", systemImage: "bell")
            Image(nsImage: MenuMark.image(folded: false)).renderingMode(.template)
        }
        .padding(.horizontal, 24).padding(.vertical, 10)
        .background(.quaternary, in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("guide.order")
    }

    private var recovery: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    status
                    Text("recovery.reopen")
                    if let active = preferences.active {
                        Text(verbatim: formatted("recovery.shortcut", active.label))
                    }
                } header: { Text("recovery.resetTitle") }
                Section {
                    Text("recovery.space")
                } header: { Text("recovery.spaceTitle") }
                Section {
                    Text("recovery.move")
                } header: { Text("recovery.moveTitle") }
            }
            .formStyle(.grouped)
            HStack {
                quitButton
                Spacer()
                Button("recovery.back", action: app.openPreferences)
                Button("menu.restore", action: app.restore).keyboardShortcut(.defaultAction)
            }
            .padding()
        }
    }

    private var quitButton: some View {
        Button("menu.quit", action: app.quit)
    }
}

private struct UpdateToggle: View {
    let updater: SPUUpdater
    @State private var enabled: Bool

    init(updater: SPUUpdater) {
        self.updater = updater
        _enabled = State(initialValue: updater.automaticallyChecksForUpdates)
    }

    var body: some View {
        Toggle("settings.updates", isOn: $enabled)
            .toggleStyle(.switch)
            .onChange(of: enabled) { updater.automaticallyChecksForUpdates = enabled }
    }
}

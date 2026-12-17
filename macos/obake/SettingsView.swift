import AppKit
import MenuBarCore
import ServiceManagement
import SwiftUI

private extension Session.Pane {
    var title: String {
        switch self {
        case .expansion: String(localized: "pane.expansion")
        case .shortcut: String(localized: "pane.shortcut")
        case .permissions: String(localized: "pane.permissions")
        case .arrange: String(localized: "pane.arrange")
        case .general: String(localized: "pane.general")
        }
    }

    var symbol: String {
        switch self {
        case .expansion: "menubar.rectangle"
        case .shortcut: "keyboard"
        case .permissions: "hand.raised"
        case .arrange: "arrow.left.and.right"
        case .general: "gearshape"
        }
    }
}

// Observe only while the window has content. Preferences and the status items
// don't need a SwiftUI object graph for normal menu-bar use.
@MainActor
final class SettingsModel: ObservableObject {
    weak var app: AppController?
    let preferences: Preferences
    @Published var session: Session
    @Published private var previewOptions: ExpansionPreferences?
    @Published private(set) var permissions = [PanelPermission: Bool]()

    init(app: AppController?, preferences: Preferences, session: Session, preview: ExpansionLayout? = nil) {
        self.app = app
        self.preferences = preferences
        self.session = session
        if let preview {
            var options = ExpansionPreferences()
            options.layout = preview
            previewOptions = options
        }
        refreshPermissions()
    }

    var previewing: Bool { previewOptions != nil }
    var options: ExpansionPreferences { previewOptions ?? preferences.expansion }
    var inline: Bool { options.layout == .inline }
    var folded: Bool { session.divider == .wide }
    var active: Shortcut? { previewing ? Shortcut() : preferences.active }
    var pane: Session.Pane { session.pane ?? .expansion }
    var needsAccess: Bool { !inline && permissions[.accessibility] == false }

    func select(_ pane: Session.Pane) {
        if previewing {
            session.select(pane)
            refreshPermissions()
        } else {
            app?.selectPane(pane)
        }
    }

    func change(_ options: ExpansionPreferences) {
        let previous = self.options.layout
        if previewing { previewOptions = options }
        else { app?.changeExpansion(options) }
        if previous != options.layout { refreshPermissions() }
    }

    func option(_ key: WritableKeyPath<ExpansionPreferences, Bool>) -> Binding<Bool> {
        Binding(get: { self.options[keyPath: key] }, set: { value in
            var options = self.options
            options[keyPath: key] = value
            self.change(options)
        })
    }

    func refreshPermissions() {
        // Inline never probes TCC unless the user explicitly inspects Permissions.
        let current: [PanelPermission: Bool]
        if inline && pane != .permissions {
            current = [:]
        } else if previewing {
            current = [.accessibility: pane != .permissions, .recording: false]
        } else {
            current = [.accessibility: PanelPermission.accessibility.granted,
                       .recording: PanelPermission.recording.granted]
        }
        if permissions != current { permissions = current }
    }
}

@MainActor
final class SettingsViewController: NSHostingController<SettingsView> {
    var model: SettingsModel { rootView.model }

    init(app: AppController?, preferences: Preferences, session: Session, preview: ExpansionLayout? = nil) {
        let model = SettingsModel(app: app, preferences: preferences, session: session, preview: preview)
        super.init(rootView: SettingsView(model: model))
        sizingOptions = []
        sceneBridgingOptions = [.title, .toolbars]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(session: Session) {
        let changed = session.pane != model.session.pane
        model.session = session
        if changed { model.refreshPermissions() }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @Environment(\.appearsActive) private var appearsActive
    private var preferences: Preferences { model.preferences }
    private var app: AppController? { model.app }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<Session.Pane?>(
                get: { model.pane },
                set: { if let pane = $0 { model.select(pane) } }
            )) {
                ForEach(Session.Pane.allCases, id: \.self) { pane in
                    HStack {
                        Label {
                            Text(pane.title)
                                .fixedSize()
                                .controlIdentifier("sidebar.title." + pane.rawValue)
                        } icon: {
                            Image(systemName: pane.symbol)
                        }
                        if pane == .permissions && model.needsAccess {
                            Spacer()
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(model.pane == pane && appearsActive ? Color.white : Color.orange)
                                .accessibilityLabel(Text("permissions.required"))
                                .controlIdentifier("sidebar.warning")
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .controlIdentifier("sidebar." + pane.rawValue)
                    .tag(pane)
                }
            }
            .listStyle(.sidebar)
            .controlIdentifier("settings.sidebar")
            .frame(minWidth: 212)
            .toolbar(removing: .sidebarToggle)
            .navigationSplitViewColumnWidth(min: 212, ideal: 216, max: 224)
        } detail: {
            Form {
                switch model.pane {
                case .expansion: expansion
                case .shortcut: shortcut
                case .permissions: permissions
                case .arrange: arrange
                case .general: general
                }
            }
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .id(model.pane)
            .navigationTitle(model.pane.title)
            // An empty toolbar moves the Tahoe sidebar below the window buttons.
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("layout.try", systemImage: "play.fill") { app?.toggle() }
                        .help(tryHelp)
                }
            }
        }
    }

    private var tryHelp: LocalizedStringKey {
        if model.pane == .arrange {
            return model.folded ? "settings.restore" : "guide.try"
        }
        return "layout.tryHelp"
    }

    @ViewBuilder private var expansion: some View {
        Section("layout.title") {
            ForEach(ExpansionLayout.allCases, id: \.self) { layout in
                LayoutChoice(layout: layout, selected: model.options.layout == layout) {
                    var options = model.options
                    options.layout = layout
                    model.change(options)
                }
            }
        }
        if !model.inline {
            Section {
                Toggle(isOn: model.option(\.closeOnBlur)) {
                    Text("layout.close")
                    Text("layout.closeDetail")
                }
                .controlIdentifier("layout.close")
                if model.options.layout == .bar {
                    Toggle("layout.tooltips", isOn: model.option(\.showTooltips))
                        .controlIdentifier("layout.tooltips")
                } else {
                    Toggle("layout.filter", isOn: model.option(\.showFilter))
                        .controlIdentifier("layout.filter")
                }
            }
            Section {
                Button {
                    model.select(.permissions)
                } label: {
                    HStack {
                        Image(systemName: model.needsAccess ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(model.needsAccess ? Color.orange : Color.green)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading) {
                            Text(String(localized: model.needsAccess ? "permissions.required" : "permissions.allowed"))
                            Text(String(localized: model.permissions[.recording] == true ? "permissions.recordingOn" : "permissions.recordingOff"))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("pane.permissions")
                        Image(systemName: "chevron.forward").foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .controlIdentifier("layout.permissions")
            }
        }
    }

    @ViewBuilder private var shortcut: some View {
        Section("shortcut.title") {
            Picker("shortcut.modifiers", selection: Binding(
                get: { preferences.modifiers }, set: { preferences.modifiers = $0 }
            )) {
                ForEach(Shortcut.Modifiers.allCases, id: \.self) { modifier in
                    Text(modifier.label).tag(modifier)
                }
            }
            Picker("shortcut.letter", selection: Binding(
                get: { preferences.letter }, set: { preferences.letter = $0 }
            )) {
                ForEach(Shortcut.letters, id: \.self) { letter in
                    Text(String(letter)).tag(letter)
                }
            }
            HStack {
                Button("shortcut.reset") { preferences.resetSelection() }
                Spacer()
                Button("shortcut.apply") { if !model.previewing { preferences.apply() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.previewing || !preferences.canApply)
                    .controlIdentifier("shortcut.apply")
            }
        }
        .pickerStyle(.menu)
        if let error = preferences.shortcutError ?? preferences.systemConflict.map({ formatted("shortcut.systemConflict", $0.label) }) {
            Section {
                warning(error)
                HStack {
                    if let suggestion = preferences.suggestion {
                        Button(formatted("shortcut.suggest", suggestion.label)) {
                            if !model.previewing { preferences.useSuggestion(suggestion) }
                        }
                        .controlIdentifier("shortcut.suggestion")
                    }
                    Spacer()
                    Button("shortcut.keyboardSettings") {
                        if !model.previewing,
                           let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlIdentifier("shortcut.keyboardSettings")
                }
            }
        }
        Section {
            if let active = model.active {
                LabeledContent {
                    if let time = preferences.formattedLastShortcutPress {
                        Text(formatted("shortcut.received", time)).monospacedDigit()
                    } else {
                        Text("shortcut.waiting").foregroundStyle(.secondary)
                    }
                } label: {
                    Text(formatted("shortcut.test", active.label))
                }
                .controlIdentifier("shortcut.test")
            } else {
                Text("shortcut.inactive")
            }
        }
    }

    @ViewBuilder private var permissions: some View {
        Section("permissions.accessibility") {
            permissionDetail("permissions.forPanels", "permissions.axDetail", symbol: "accessibility")
            permissionRow(.accessibility)
        }
        Section("permissions.recording") {
            permissionDetail("permissions.optional", "permissions.recordingDetail", symbol: "display")
            permissionRow(.recording)
        }
    }

    private func permissionDetail(_ title: LocalizedStringKey, _ detail: LocalizedStringKey, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } icon: {
            Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func permissionRow(_ permission: PanelPermission) -> some View {
        let granted = model.permissions[permission] == true
        let required = permission == .accessibility && model.needsAccess
        let name = String(localized: permission == .accessibility ? "permissions.accessibility" : "permissions.recording")
        return HStack {
            Label {
                Text(String(localized: granted ? "permissions.granted" : "permissions.off"))
            } icon: {
                Image(systemName: granted ? "checkmark.circle.fill" : required ? "exclamationmark.triangle.fill" : "circle.dashed")
                    .foregroundStyle(granted ? Color.green : required ? Color.orange : Color.secondary)
            }
            Spacer()
            Button("login.systemSettings") {
                if !model.previewing { permission.openSettings() }
            }
            .accessibilityLabel(name + ", " + String(localized: "login.systemSettings"))
            .controlIdentifier(permission == .accessibility ? "permissions.accessibility" : "permissions.recording")
        }
    }

    @ViewBuilder private var arrange: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("guide.hide")
                    Image(systemName: "arrow.left")
                    Image(systemName: "cloud")
                    Image(systemName: "bell")
                    Spacer()
                    Capsule().fill(.tint).frame(width: 2, height: 20)
                    Text("guide.divider").foregroundStyle(Color.accentColor)
                    Spacer()
                    Image(systemName: "wifi")
                    Image(nsImage: MenuMark.normal)
                    Image(systemName: "arrow.right")
                    Text("guide.keep")
                }
                .font(.headline)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("guide.order"))
                Text("guide.drag").fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            HStack {
                Button("settings.restore") { app?.restore() }
                    .controlIdentifier("guide.restore")
                Spacer()
                Button("guide.try") { app?.toggle() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.folded)
                    .controlIdentifier("guide.try")
            }
        } footer: {
            if model.folded {
                Text("guide.trial")
            } else if let active = model.active {
                Text(formatted("guide.toggle", active.label))
            }
        }
        Section("recovery.title") {
            recoveryStep("recovery.resetTitle", "recovery.reopen")
            recoveryStep("recovery.spaceTitle", "recovery.space")
            recoveryStep("recovery.moveTitle", "recovery.move")
        }
    }

    private func recoveryStep(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var general: some View {
        Section {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(verbatim: "obake").font(.headline)
                    if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                        Text(formatted("general.version", version)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if preferences.bundled {
                    Button("menu.updates") { if !model.previewing { preferences.checkForUpdates() } }
                        .controlIdentifier("settings.check")
                }
            }
        }
        Section {
            switch model.previewing ? SMAppService.Status.notRegistered : preferences.login {
            case .notRegistered, .enabled:
                Toggle("login.title", isOn: Binding(
                    get: { preferences.login == .enabled },
                    set: { if !model.previewing { preferences.setLogin($0) } }
                ))
            case .requiresApproval:
                Text("login.approval")
                HStack {
                    Button("login.systemSettings") { SMAppService.openSystemSettingsLoginItems() }
                    Button("login.remove") { preferences.setLogin(false) }
                }
            case nil: Text("login.unbundled")
            default: Text("login.unavailable")
            }
            if let error = preferences.loginError { warning(error) }
            if preferences.bundled {
                Toggle("settings.updates", isOn: Binding(
                    get: { !model.previewing && preferences.automaticUpdateChecksEnabled },
                    set: { if !model.previewing { preferences.automaticUpdateChecksEnabled = $0 } }
                ))
                .controlIdentifier("settings.updates")
            }
        }
        Section {
            LabeledContent {
                Button("settings.restore") { app?.restore() }
                    .controlIdentifier("general.restore")
            } label: {
                Text(String(localized: model.folded ? "status.folded" : "status.normal"))
            }
        }
        Section {
            LabeledContent("general.menuBarApp") {
                Button("menu.quit") { app?.quit() }
                    .controlIdentifier("general.quit")
            }
        }
    }

    private func warning(_ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}

private struct LayoutChoice: View {
    let layout: ExpansionLayout
    let selected: Bool
    let select: () -> Void

    private var labels: (String, String) {
        switch layout {
        case .inline: (String(localized: "layout.inline"), String(localized: "layout.inlineDetail"))
        case .bar: (String(localized: "layout.bar"), String(localized: "layout.barDetail"))
        case .list: (String(localized: "layout.list"), String(localized: "layout.listDetail"))
        }
    }

    var body: some View {
        Button(action: select) {
            HStack(spacing: 12) {
                diagram
                VStack(alignment: .leading, spacing: 2) {
                    Text(labels.0).font(.headline)
                    Text(labels.1).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .controlIdentifier("layout." + layout.rawValue)
        .accessibilityLabel(labels.0)
        .accessibilityHint(labels.1)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // Three miniature menu bars. Only the position of the hidden items changes.
    private var diagram: some View {
        VStack(alignment: .trailing, spacing: 3) {
            // A 43 pt group leaves 2.5 pt between the centered notch and the cloud.
            HStack(spacing: 2) {
                Spacer()
                if layout == .inline { sampleIcons.controlIdentifier("diagram.inlineIcons") }
                menuSymbol("wifi", width: 9)
                menuSymbol("battery.75percent", width: 11)
            }
            .padding(.horizontal, 4)
            .frame(height: 14)
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(.black)
                    .frame(width: 17, height: 8)
                    .controlIdentifier("diagram.notch." + layout.rawValue)
                    .offset(y: -2)
            }
            if layout == .bar {
                sampleIcons.padding(4)
                    .background(Color(nsColor: .controlBackgroundColor), in: .capsule)
                    .padding(.trailing, 4)
            } else if layout == .list {
                VStack(alignment: .leading, spacing: 2) {
                    sampleItem("cloud", width: 28)
                    sampleItem("bell", width: 21)
                }
                .padding(4)
                .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 6))
                .padding(.trailing, 4)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 7, weight: .semibold))
        .frame(width: 116, height: 46)
        .background(Color.accentColor.opacity(0.12))
        .clipShape(.rect(cornerRadius: 7))
        .accessibilityHidden(true)
    }

    private var sampleIcons: some View {
        HStack(spacing: 3) {
            menuSymbol("cloud", width: 9)
            menuSymbol("bell", width: 7)
        }
        .foregroundStyle(Color.accentColor)
    }

    private func menuSymbol(_ symbol: String, width: CGFloat) -> some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .frame(width: width, height: 7)
    }

    private func sampleItem(_ symbol: String, width: CGFloat) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 10)
            Capsule().fill(.secondary).frame(width: width, height: 3)
        }
    }
}

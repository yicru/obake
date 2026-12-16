import AppKit
import MenuBarCore
import ServiceManagement
import SwiftUI

// Observe only while the window has content. Preferences and the status items
// don't need a SwiftUI object graph for normal menu-bar use.
@MainActor
final class SettingsModel: ObservableObject {
    weak var app: AppController?
    weak var window: AppWindow?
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
    var trialTitle: String { String(localized: folded ? "trial.question" : "trial.restored") }

    // Start close to the standard form's intrinsic height before SwiftUI
    // reports the actual laid-out rows, including wrapped text and warnings.
    var initialHeight: CGFloat {
        switch session.page {
        case .settings: inline ? 620 : 800
        case .arrange: 500
        case .trial: 420
        case .recovery, nil: 460
        }
    }

    func change(_ options: ExpansionPreferences) {
        let previous = self.options.layout
        if previewing { previewOptions = options }
        else { app?.changeExpansion(options) }
        if previous != options.layout {
            refreshPermissions()
            if previous == .inline || inline { window?.fit(contentHeight: initialHeight) }
        }
    }

    func option(_ key: WritableKeyPath<ExpansionPreferences, Bool>) -> Binding<Bool> {
        Binding(get: { self.options[keyPath: key] }, set: { value in
            var options = self.options
            options[keyPath: key] = value
            self.change(options)
        })
    }

    func refreshPermissions() {
        guard session.page == .settings, !inline else {
            permissions = [:]
            return
        }
        permissions = previewing
            ? [.accessibility: true, .recording: false]
            : [.accessibility: PanelPermission.accessibility.granted, .recording: PanelPermission.recording.granted]
    }

    func status(_ permission: PanelPermission) -> String {
        let granted = permissions[permission] == true
        let key: String.LocalizationValue
        switch permission {
        case .accessibility: key = granted ? "layout.axGranted" : "layout.axMissing"
        case .recording where permissions[.accessibility] != true:
            key = granted ? "layout.captureWaiting" : "layout.captureOptional"
        case .recording: key = granted ? "layout.captureGranted" : "layout.captureMissing"
        }
        return String(localized: key)
    }
}

@MainActor
final class SettingsViewController: NSHostingController<SettingsView> {
    var model: SettingsModel { rootView.model }

    init(app: AppController?, preferences: Preferences, session: Session, preview: ExpansionLayout? = nil) {
        let model = SettingsModel(app: app, preferences: preferences, session: session, preview: preview)
        super.init(rootView: SettingsView(model: model))
        sizingOptions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(session: Session) {
        let changed = session.page != model.session.page
        model.session = session
        if changed {
            if session.page == .settings { model.refreshPermissions() }
            model.window?.fit(contentHeight: model.initialHeight)
        }
    }
}

// A grouped Form has a scrollable viewport. Its ideal size alone can't
// distinguish a short list of settings from a clipped one.
private struct FitWindow: ViewModifier {
    let model: SettingsModel

    private struct Extent: Equatable {
        let content: CGFloat
        let viewport: CGFloat
    }

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: Extent.self) { geometry in
            Extent(content: geometry.contentSize.height + geometry.contentInsets.top + geometry.contentInsets.bottom,
                   viewport: geometry.containerSize.height)
        } action: { previous, next in
            // Ignore scrolling and user-initiated changes to viewport height.
            guard next.content > 0, next.viewport > 0,
                  next.content != previous.content || next == previous,
                  let window = model.window else { return }
            let height = window.contentRect(forFrameRect: window.frame).height + next.content - next.viewport
            let page = model.session.page
            DispatchQueue.main.async { [weak window, weak model] in
                guard let window, let model, model.session.page == page,
                      (window.contentViewController as? SettingsViewController)?.model === model else { return }
                window.fit(contentHeight: height)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    private var preferences: Preferences { model.preferences }
    private var app: AppController? { model.app }
    private var trial: Bool { model.session.page == .trial }
    private let detailFont = Font.system(size: 11.5)

    var body: some View {
        VStack(spacing: 0) {
            switch model.session.page {
            case .arrange, .trial: guide
            case .recovery: recovery
            case .settings: settings
            case nil: EmptyView()
            }
        }
        .font(.system(size: 13))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var status: some View {
        HStack(spacing: 5) {
            Image(nsImage: MenuMark.image(folded: model.folded))
                .accessibilityHidden(true)
            Text(String(localized: model.folded ? "status.folded" : "status.normal"))
        }
        .font(detailFont)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(.quaternary, in: .capsule)
        .accessibilityElement(children: .combine)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 40, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: "obake").font(.headline)
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text(verbatim: version).font(detailFont).foregroundStyle(.secondary)
                }
            }
            status
            Spacer()
            Button("settings.arrange") { app?.openGuide() }
            Button("settings.recovery") { app?.openRecovery() }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private var settings: some View {
        Group {
            header
            Form {
                layoutSection
                if !model.inline {
                    Section {
                        ForEach(PanelPermission.allCases, id: \.self) { permission in
                            permissionRow(permission)
                        }
                    }
                }
                shortcutSection
                generalSection
            }
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .modifier(FitWindow(model: model))
            // When the permission section disappears, start with a fresh
            // viewport instead of retaining the longer form's offscreen rows.
            .id(model.inline)
            SwiftUI.Divider()
            footer {
                Button("menu.restore") { app?.restore() }
                if model.inline {
                    Text("settings.restoreHint")
                        .controlIdentifier("settings.restoreHint")
                        .font(detailFont)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("menu.quit") { NSApp.terminate(nil) }
            }
            .controlIdentifier("settings.footer")
        }
    }

    private var layoutSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                ForEach(ExpansionLayout.allCases, id: \.self) { layout in
                    LayoutTile(layout: layout, selected: model.options.layout == layout) {
                        var options = model.options
                        options.layout = layout
                        model.change(options)
                    }
                }
            }
            .padding(.vertical, 4)
            if !model.inline {
                Toggle("layout.close", isOn: model.option(\.closeOnBlur))
                if model.options.layout == .bar {
                    Toggle("layout.tooltips", isOn: model.option(\.showTooltips))
                } else {
                    Toggle("layout.filter", isOn: model.option(\.showFilter))
                }
            }
        } header: {
            Text("layout.title")
        }
    }

    private func permissionRow(_ permission: PanelPermission) -> some View {
        let granted = model.permissions[permission] == true
        let text = model.status(permission)
        return HStack(spacing: 8) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(granted ? Color.green : Color.secondary)
                .accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if !granted {
                Button("login.systemSettings") {
                    if !model.previewing { permission.openSettings() }
                }
                .buttonStyle(.glass)
                .fixedSize()
                .accessibilityLabel(text + " " + String(localized: "login.systemSettings"))
            }
        }
    }

    private var shortcutSection: some View {
        Section {
            HStack(spacing: 8) {
                Picker("shortcut.modifiers", selection: Binding(
                    get: { preferences.modifiers }, set: { preferences.modifiers = $0 }
                )) {
                    ForEach(Shortcut.Modifiers.allCases, id: \.self) { modifier in
                        Text(modifier.label).tag(modifier)
                    }
                }
                .frame(width: 106)
                Picker("shortcut.letter", selection: Binding(
                    get: { preferences.letter }, set: { preferences.letter = $0 }
                )) {
                    ForEach(Shortcut.letters, id: \.self) { letter in
                        Text(String(letter)).tag(letter)
                    }
                }
                .frame(width: 68)
                Button("shortcut.apply") { if !model.previewing { preferences.apply() } }
                    .disabled(model.previewing || !preferences.canApply)
                Spacer()
                Button("shortcut.reset") { preferences.resetSelection() }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            if let error = preferences.shortcutError { warning(error) }
            if let conflict = preferences.systemConflict {
                warning(formatted("shortcut.systemConflict", conflict.label))
            } else if preferences.systemShortcuts == nil && !model.previewing {
                warning(String(localized: "shortcut.systemUnavailable"))
            }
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
            }
        } header: {
            HStack {
                Text("shortcut.title")
                Spacer()
                Text(model.active.map { formatted("shortcut.active", $0.label) }
                     ?? String(localized: "shortcut.inactive"))
                    .font(detailFont)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("shortcut.conflicts").fixedSize(horizontal: false, vertical: true)
                if let suggestion = preferences.suggestion {
                    Button(formatted("shortcut.suggest", suggestion.label)) { preferences.select(suggestion) }
                        .buttonStyle(.link)
                }
            }
            .font(detailFont)
        }
    }

    private var generalSection: some View {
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
    }

    private func warning(_ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }

    private var guide: some View {
        Group {
            ScrollView {
                VStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 72, height: 72)
                        .accessibilityHidden(true)
                    Text(trial ? model.trialTitle : String(localized: "guide.title"))
                        .font(.title2.bold())
                    if trial {
                        status
                        Text(String(localized: model.folded ? "trial.check" : "trial.next"))
                    } else {
                        HStack(spacing: 16) {
                            Label("guide.hide", systemImage: "cloud")
                            SwiftUI.Divider().frame(height: 20)
                            Label("guide.keep", systemImage: "bell")
                            Image(nsImage: MenuMark.normal)
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, 24)
                        .background(.quaternary, in: .capsule)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("guide.order"))
                        Text("guide.drag")
                        Text("guide.privacy").font(detailFont).foregroundStyle(.secondary)
                    }
                    if let active = model.active {
                        Text(formatted("guide.toggle", active.label))
                        if !trial && active == Shortcut() {
                            Text("guide.defaultKeys").font(detailFont).foregroundStyle(.secondary)
                        }
                    }
                    if let error = preferences.shortcutError { warning(error) }
                    Button("guide.setShortcut") { app?.openPreferences() }
                    Button("menu.recovery") { app?.openRecovery() }.buttonStyle(.link)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .modifier(FitWindow(model: model))
            footer {
                Button(String(localized: trial ? "trial.retry" : "guide.later")) {
                    if trial { app?.openGuide() } else { app?.close() }
                }
                Spacer()
                Button(trial ? String(localized: model.folded ? "trial.finish" : "trial.done")
                             : String(localized: "guide.try")) {
                    if trial { app?.close() } else { app?.beginTrial() }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var recovery: some View {
        Group {
            Form {
                Section("recovery.resetTitle") {
                    status
                    Text("recovery.reopen")
                    if let active = model.active { Text(formatted("recovery.shortcut", active.label)) }
                }
                Section("recovery.spaceTitle") { Text("recovery.space") }
                Section("recovery.moveTitle") { Text("recovery.move") }
            }
            .formStyle(.grouped)
            .modifier(FitWindow(model: model))
            footer {
                Button("menu.quit") { app?.quit() }
                Spacer()
                Button("recovery.back") { app?.openPreferences() }
                Button("menu.restore") { app?.restore() }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func footer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10, content: content)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
    }
}

private struct LayoutTile: View {
    let layout: ExpansionLayout
    let selected: Bool
    let select: () -> Void
    @State private var hovering = false
    @Environment(\.colorSchemeContrast) private var contrast

    private var labels: (String, String) {
        switch layout {
        case .inline: (String(localized: "layout.inline"), String(localized: "layout.inlineDetail"))
        case .bar: (String(localized: "layout.bar"), String(localized: "layout.barDetail"))
        case .list: (String(localized: "layout.list"), String(localized: "layout.listDetail"))
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let outline = selected ? Color.accentColor :
            (hovering || contrast == .increased ? Color.secondary : Color(nsColor: .separatorColor))
        Button(action: select) {
            VStack(spacing: 4) {
                diagram
                    .frame(height: 68)
                    .clipShape(.rect(cornerRadius: 9))
                    .padding(4)
                    .overlay { shape.strokeBorder(outline, lineWidth: selected ? 3 : 1) }
                    .padding(.bottom, 2)
                Text(labels.0).fontWeight(selected ? .semibold : .regular)
                Text(labels.1).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .controlIdentifier("layout." + layout.rawValue)
        .accessibilityLabel(labels.0)
        .accessibilityHint(labels.1)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var diagram: some View {
        Canvas { context, size in
            let canvas = CGRect(origin: .zero, size: size)
            let ink = Color.primary
            let accent = Color.accentColor
            let surface = Color(nsColor: .controlBackgroundColor)
            func draw(_ rect: CGRect, _ radius: CGFloat, _ color: Color) {
                context.fill(Path(roundedRect: rect, cornerRadius: radius, style: .continuous), with: .color(color))
            }
            func dot(_ x: CGFloat, _ y: CGFloat, active: Bool = false) {
                draw(CGRect(x: x, y: y, width: 5, height: 5), 2.5, active ? accent : ink)
            }

            // The notch and the two rightmost items stay put in every tile.
            draw(canvas, 0, Color(nsColor: .windowBackgroundColor))
            draw(canvas, 0, accent.opacity(contrast == .increased ? 0.2 : 0.09))
            draw(CGRect(x: 0, y: 0, width: size.width, height: 15), 0, surface)
            draw(CGRect(x: canvas.midX - 10, y: -3, width: 20, height: 11), 3, ink)
            let right = size.width - 10
            let spacing = min(9, (canvas.midX - 25) / 5)
            for i in 0..<(layout == .inline ? 6 : 2) {
                dot(right - 5 - CGFloat(i) * spacing, 5, active: i == 1)
            }
            switch layout {
            case .inline: break
            case .bar:
                draw(CGRect(x: right - 66, y: 20, width: 66, height: 18), 9, surface)
                for i in 0..<5 { dot(right - 60 + CGFloat(i) * 12, 26.5, active: i == 2) }
            case .list:
                draw(CGRect(x: right - 62, y: 20, width: 62, height: 42), 9, surface)
                for i in 0..<3 {
                    let y = CGFloat(26 + i * 12)
                    dot(right - 55, y, active: i == 1)
                    draw(CGRect(x: right - 45, y: y + 1, width: [28, 36, 22][i], height: 3), 1.5, .secondary)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

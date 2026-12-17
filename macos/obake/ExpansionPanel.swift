import AppKit
import MenuBarCore
import QuartzCore
import SwiftUI

extension View {
    func controlIdentifier(_ name: String) -> some View {
        accessibilityIdentifier(name)
            #if WINDOW_TEST
            .background { ControlProbe(name: name).allowsHitTesting(false) }
            #endif
    }
}

private enum PanelStyle {
    static let barInset: CGFloat = 6
    static let diameter: CGFloat = 32
    static let spacing: CGFloat = 2

    static func barWidth(_ count: Int) -> CGFloat {
        (diameter + spacing) * CGFloat(count) - spacing
    }

    static func barGlass(for scheme: ColorScheme) -> Glass {
        scheme == .dark ? .regular.tint(Color(nsColor: .windowBackgroundColor)) : .regular
    }
}

// Keep the window exactly as large as the glass. Its built-in shadow otherwise
// extends into transparent padding and stops abruptly at the window boundary.
@MainActor
class GlassPanel: NSPanel {
    init(surface: CGRect) {
        super.init(contentRect: surface,
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .popUpMenu
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
    }

    func host<Content: View>(_ view: Content, capsule: Bool) {
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.wantsLayer = true
        host.focusRingType = .none
        contentView = host
        // Clip the entire hosting layer, including the system backdrop and
        // specular effects outside the SwiftUI content. No window shadow.
        host.layer?.isOpaque = false
        host.layer?.backgroundColor = NSColor.clear.cgColor
        host.layer?.cornerCurve = capsule ? .circular : .continuous
        host.layer?.cornerRadius = capsule ? frame.height / 2 : PanelPlacement.radius
        host.layer?.masksToBounds = true
    }
}

@MainActor
final class PanelModel: ObservableObject {
    let options: ExpansionPreferences
    let accessibility: Bool
    let unavailable: Bool
    @Published var items: [PanelItem]
    @Published var snapshots: [CGWindowID: NSImage] = [:]
    @Published var selection: ItemSelection
    @Published var hover: Int?
    @Published var query = "" {
        didSet {
            guard query != oldValue else { return }
            hover = nil
            selection.filter(query)
            panel?.filterChanged()
        }
    }
    weak var panel: ExpansionPanel?

    var hasFilter: Bool { !items.isEmpty && options.layout == .list && options.showFilter }
    var message: String {
        guard accessibility else { return String(localized: "layout.axMissing") }
        return String(localized: unavailable ? "panel.unavailable" : "panel.empty")
    }
    var settingsTitle: String { String(localized: accessibility ? "menu.settings" : "login.systemSettings") }

    init(options: ExpansionPreferences, items: [PanelItem], accessibility: Bool, unavailable: Bool) {
        self.options = options
        self.accessibility = accessibility
        self.unavailable = unavailable
        let visibleItems = accessibility ? items : []
        self.items = visibleItems
        selection = ItemSelection(visibleItems.map(\.name))
    }

    var size: CGSize {
        if items.isEmpty { return CGSize(width: 352, height: 100) }
        if options.layout == .list {
            return PanelPlacement.listSize(matches: selection.matches.count, showFilter: hasFilter)
        }
        return CGSize(width: 2 * PanelStyle.barInset + PanelStyle.barWidth(items.count),
                      height: 2 * PanelStyle.barInset + PanelStyle.diameter)
    }

    func hover(_ index: Int, inside: Bool) {
        guard inside || hover == index else { return }
        hover = inside ? index : nil
        if options.layout == .bar && options.showTooltips { panel?.updateTooltip(hover) }
    }
}

private struct FilterField: View {
    @ObservedObject var model: PanelModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .controlIdentifier("panel.magnifier")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("panel.filter", text: $model.query)
                .textFieldStyle(.plain)
                .focusEffectDisabled()
                .focused($focused)
                .controlIdentifier("panel.filter")
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 24)
                }
                .buttonStyle(.plain)
                .controlIdentifier("panel.clear")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .frame(height: PanelPlacement.filterHeight - PanelPlacement.inset)
        // A recessed field in the menu's glass, without a second backdrop.
        .background(.quaternary, in: .rect(cornerRadius: PanelPlacement.innerRadius))
        .onAppear {
            // SwiftUI can mount the field before the nonactivating panel is
            // ordered in. Only ask for focus after AppKit's initial key pass.
            DispatchQueue.main.async {
                guard let panel = model.panel, panel.isVisible else { return }
                focused = true
                panel.focusFilter()
            }
        }
    }
}

private struct ExpansionMenu: View {
    @ObservedObject var model: PanelModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme
    @State private var appeared = false

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            if model.items.isEmpty {
                guidance
                    .glassEffect(.regular, in: .rect(cornerRadius: PanelPlacement.radius))
            } else if model.options.layout == .list {
                list
                    .glassEffect(.regular, in: .rect(cornerRadius: PanelPlacement.radius))
            } else {
                // Small icon-only glass can adapt to a bright backdrop even
                // in Dark Mode. Give it a neutral, appearance-aware tint.
                bar.glassEffect(PanelStyle.barGlass(for: colorScheme), in: .capsule)
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(.primary)
        .opacity(appeared || reduceMotion ? 1 : 0)
        .scaleEffect(appeared || reduceMotion ? 1 : 0.98, anchor: .top)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { appeared = true }
        }
    }

    private var guidance: some View {
        VStack(spacing: 10) {
            Text(model.message)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .controlIdentifier("panel.message")
            HStack(spacing: 8) {
                Button(model.settingsTitle) { model.panel?.onSettings?() }
                    .buttonStyle(.glass)
                    .controlIdentifier("panel.settings")
                if model.accessibility && !model.unavailable {
                    retryButton(primary: false)
                    restoreButton(primary: true)
                } else {
                    restoreButton(primary: false)
                    if model.accessibility { retryButton(primary: true) }
                }
            }
        }
        .padding(.horizontal, model.accessibility ? 18 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func restoreButton(primary: Bool) -> some View {
        guidanceButton("menu.restore", primary: primary) { model.panel?.onRestore?() }
            .controlIdentifier("panel.restore")
    }

    private func retryButton(primary: Bool) -> some View {
        guidanceButton("panel.retry", primary: primary) { model.panel?.onRetry?() }
            .controlIdentifier("panel.retry")
    }

    @ViewBuilder
    private func guidanceButton(_ title: LocalizedStringKey, primary: Bool, action: @escaping () -> Void) -> some View {
        if primary {
            // Prominent glass tints the label cyan on macOS 26. Use an opaque
            // blue with enough contrast for white text in both appearances.
            Button(action: action) {
                Text(title).foregroundStyle(.white)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(.sRGB, red: 0, green: 0.35, blue: 0.76))
            #if WINDOW_TEST
            .background { ControlProbe(name: "panel.primary").allowsHitTesting(false) }
            #endif
        } else {
            Button(title, action: action).buttonStyle(.glass)
        }
    }

    private var list: some View {
        VStack(spacing: PanelPlacement.inset) {
            if model.hasFilter { FilterField(model: model) }
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        if model.selection.matches.isEmpty {
                            Text("panel.noResults")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .frame(height: PanelPlacement.rowHeight)
                        }
                        ForEach(model.selection.matches, id: \.self) { index in
                            row(index).id(index)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: model.selection.selected) { _, index in
                    if let index { reader.scrollTo(index) }
                }
            }
        }
        .padding(PanelPlacement.inset)
    }

    private func icon(_ index: Int) -> some View {
        let item = model.items[index]
        return Image(nsImage: model.snapshots[item.window.id] ?? item.icon)
            .resizable()
            .scaledToFit()
            .frame(width: 18, height: 18)
            .clipShape(.rect(cornerRadius: 4))
            .accessibilityHidden(true)
    }

    private func row(_ index: Int) -> some View {
        let selected = (model.hover ?? model.selection.selected) == index
        let shape = RoundedRectangle(cornerRadius: PanelPlacement.innerRadius, style: .continuous)
        return Button {
            model.panel?.choose(index)
        } label: {
            HStack(spacing: 8) {
                icon(index)
                Text(model.items[index].name).lineLimit(1).foregroundStyle(.primary)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: PanelPlacement.rowHeight)
            .contentShape(shape)
            .background {
                if selected {
                    if contrast == .increased { shape.fill(.tertiary) }
                    else { shape.fill(.quaternary) }
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { model.hover(index, inside: $0) }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var bar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: PanelStyle.spacing) {
                ForEach(model.items.indices, id: \.self) { index in
                    Button {
                        model.panel?.choose(index)
                    } label: {
                        icon(index)
                            .frame(width: PanelStyle.diameter, height: PanelStyle.diameter)
                            .contentShape(.circle)
                            .glassEffect(model.hover == index ? .regular.interactive() : .identity, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .onHover { model.hover(index, inside: $0) }
                    .accessibilityLabel(model.items[index].name)
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .padding(PanelStyle.barInset)
    }
}

@MainActor
final class ExpansionPanel: GlassPanel {
    let model: PanelModel
    private let availableFrame: CGRect
    private let menuAnchor: CGPoint
    private var targetFrame: NSRect
    private var discovery: Task<Void, Never>?
    private var pendingChoice: Int?
    private var snapshots: Task<Void, Never>?
    private var tooltipDelay: Task<Void, Never>?
    private var tooltip: GlassPanel?
    private var closing = false
    var onClose: (() -> Void)?
    var onChoose: ((StatusWindow) -> Void)?
    var onSettings: (() -> Void)?
    var onRestore: (() -> Void)?
    var onRetry: (() -> Void)?

    override var canBecomeKey: Bool { true }

    static func available(on screen: NSScreen) -> CGRect {
        screen.visibleFrame.insetBy(dx: PanelPlacement.margin, dy: PanelPlacement.margin)
    }

    static func anchor(on screen: NSScreen, x: CGFloat) -> CGPoint {
        let bar = max(NSStatusBar.system.thickness, screen.safeAreaInsets.top)
        return CGPoint(x: x, y: screen.frame.maxY - bar - PanelPlacement.margin)
    }

    convenience init(options: ExpansionPreferences, windows: [StatusWindow], visible: CGRect, anchor: CGPoint,
                     accessibility: Bool, unavailable: Bool = false) {
        // Without AX, Window Server may identify every item as Control Center.
        let items = accessibility ? windows.enumerated().map {
            PanelItem(window: $0.element, position: $0.offset + 1)
        } : []
        self.init(options: options, items: items, visible: visible, anchor: anchor,
                  accessibility: accessibility, unavailable: unavailable)
    }

    init(options: ExpansionPreferences, items: [PanelItem], visible: CGRect, anchor: CGPoint,
         accessibility: Bool, unavailable: Bool = false) {
        availableFrame = visible
        menuAnchor = anchor
        model = PanelModel(options: options, items: items, accessibility: accessibility, unavailable: unavailable)
        targetFrame = PanelPlacement.frame(size: model.size, visible: visible, anchor: anchor)
        super.init(surface: targetFrame)
        title = String(localized: "layout.title")
        model.panel = self
        host(ExpansionMenu(model: model), capsule: options.layout == .bar && !model.items.isEmpty)
    }

    func present() {
        makeKeyAndOrderFront(nil)
        guard !model.items.isEmpty else { return }
        let targets = model.items.map(\.window)
        resolveOwners(targets)
        snapshots = Task { [weak self] in
            await StatusSnapshots.load(targets) { [weak self] id, image in
                guard let self, !closing else { return }
                let scale = 18 / CGFloat(max(image.width, image.height))
                let size = NSSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                model.snapshots[id] = NSImage(cgImage: image, size: size)
            }
        }
    }

    private func resolveOwners(_ targets: [StatusWindow]) {
        guard !targets.isEmpty, PanelPermission.accessibility.granted else { return }
        let applications = NSWorkspace.shared.runningApplications.compactMap { app -> pid_t? in
            guard app.activationPolicy != .prohibited, !app.isTerminated,
                  app.processIdentifier != getpid() else { return nil }
            return app.processIdentifier
        }
        discovery = Task { [weak self] in
            if targets.contains(where: { $0.onScreen }) { try? await Task.sleep(for: .milliseconds(100)) }
            let owners = await StatusWindow.resolve(targets, applications: applications)
            guard !Task.isCancelled, let self, !closing else { return }
            discovery = nil
            var resolved = model.items
            for index in resolved.indices {
                var window = resolved[index].window
                guard let pid = owners[window.id] else { continue }
                window.sourcePID = pid
                resolved[index] = PanelItem(window: window, position: index + 1)
            }
            model.items = resolved
            model.selection.updateNames(resolved.map(\.name), query: model.query)
            resizeList()
            if let pendingChoice { onChoose?(resolved[pendingChoice].window) }
        }
    }

    fileprivate func focusFilter() {
        // An accessory panel can be key while another app remains active.
        // If SwiftUI hasn't installed its editor, ask the one editable field
        // in this host to become first responder, without activating the app.
        guard !(firstResponder is NSTextView), let host = contentView else { return }
        func editableField(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            for child in view.subviews {
                if let field = editableField(in: child) { return field }
            }
            return nil
        }
        host.layoutSubtreeIfNeeded()
        if let field = editableField(in: host) {
            makeFirstResponder(field)
        } else {
            selectNextKeyView(nil)
        }
    }

    fileprivate func filterChanged() {
        pendingChoice = nil
        resizeList()
    }

    private func resizeList() {
        guard !closing, model.options.layout == .list else { return }
        let next = PanelPlacement.frame(size: model.size, visible: availableFrame, anchor: menuAnchor)
        // A keystroke can reverse the destination before the first animation frame.
        guard next != targetFrame else { return }
        targetFrame = next
        if isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.1
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                animator().setFrame(next, display: true)
            }
        } else {
            setFrame(next, display: true)
        }
    }

    fileprivate func updateTooltip(_ index: Int?) {
        tooltipDelay?.cancel()
        tooltip?.close()
        tooltip = nil
        guard let index, !closing else { return }
        tooltipDelay = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, let self, !closing, model.hover == index else { return }
            let name = model.items[index].name
            let font = NSFont.systemFont(ofSize: 11.5)
            let width = min(260, ceil((name as NSString).size(withAttributes: [.font: font]).width) + 24)
            let anchor = CGPoint(x: NSEvent.mouseLocation.x + width / 2, y: self.frame.minY - 6)
            let frame = PanelPlacement.frame(size: CGSize(width: width, height: 26),
                                             visible: availableFrame, anchor: anchor)
            let tip = GlassPanel(surface: frame)
            tip.ignoresMouseEvents = true
            tip.host(Text(name).font(.system(size: 11.5)).lineLimit(1)
                .padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity)
                .glassEffect(.regular, in: .capsule), capsule: true)
            tip.orderFrontRegardless()
            tooltip = tip
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            switch event.keyCode {
            case 53: close(); return
            case 125, 126:
                guard model.options.layout == .list else { break }
                model.hover = nil
                model.selection.move(up: event.keyCode == 126)
                return
            case 36, 76:
                guard model.options.layout == .list else { break }
                if !event.isARepeat, let index = model.hover ?? model.selection.selected { choose(index) }
                return
            default: break
            }
        }
        super.sendEvent(event)
    }

    fileprivate func choose(_ index: Int) {
        guard !closing, model.selection.matches.contains(index) else { return }
        if discovery != nil { pendingChoice = index }
        else { onChoose?(model.items[index].window) }
    }

    override func resignKey() {
        super.resignKey()
        if model.options.closeOnBlur { close() }
    }

    override func close() {
        guard !closing else { return }
        closing = true
        discovery?.cancel()
        discovery = nil
        snapshots?.cancel()
        snapshots = nil
        updateTooltip(nil)
        model.panel = nil
        super.close()
        contentView = nil
        onClose?()
        onClose = nil
        onChoose = nil
        onSettings = nil
        onRestore = nil
        onRetry = nil
    }
}

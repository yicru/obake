import AppKit
import MenuBarCore
import QuartzCore

private enum PanelStyle {
    static let radius: CGFloat = 20
    static let innerRadius = radius - PanelPlacement.inset
    static let barDiameter: CGFloat = 32
    static let barStride = barDiameter + 2

    static func barWidth(_ count: Int) -> CGFloat {
        barDiameter + CGFloat(count - 1) * barStride
    }
}

// Keep the system field editor, marked text and cancel button. Only the
// background and symbol change, without adding another layer of glass.
final class PanelFilter: NSSearchField {
    var cornerRadius: CGFloat { PanelStyle.innerRadius }

    override var searchButtonBounds: NSRect {
        NSRect(x: 9, y: bounds.midY - 8, width: 16, height: 16)
    }

    override var cancelButtonBounds: NSRect {
        NSRect(x: bounds.maxX - 25, y: bounds.midY - 8, width: 16, height: 16)
    }

    override var searchTextBounds: NSRect {
        let height = min(18, super.searchTextBounds.height)
        return NSRect(x: 30, y: floor((bounds.height - height) / 2), width: bounds.width - 60, height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.07).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
        super.draw(dirtyRect)
    }
}

private final class MenuLabel: NSTextField {
    override var allowsVibrancy: Bool { false }
}

final class PanelButton: NSButton {
    let icon = NSImageView()
    let nameLabel: NSTextField?
    var highlightRadius: CGFloat { nameLabel == nil ? bounds.height / 2 : PanelStyle.innerRadius }

    init(list: Bool) {
        nameLabel = list ? MenuLabel(labelWithString: "") : nil
        super.init(frame: .zero)
        title = ""
        isBordered = false
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        addSubview(icon)
        // The button cell dims its content in a non-key panel. Keep its
        // tracking and accessibility, but render the icon and name ourselves.
        if let nameLabel {
            nameLabel.font = .menuFont(ofSize: 13)
            nameLabel.textColor = .labelColor
            nameLabel.lineBreakMode = .byTruncatingTail
            nameLabel.setAccessibilityElement(false)
            addSubview(nameLabel)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    override func layout() {
        super.layout()
        let x = nameLabel == nil ? bounds.midX - 9 : 10
        icon.frame = NSRect(x: x, y: bounds.midY - 9, width: 18, height: 18)
        if let nameLabel {
            let left = icon.frame.maxX + 7
            let height = nameLabel.intrinsicContentSize.height
            nameLabel.frame = NSRect(x: left, y: floor((bounds.height - height) / 2),
                                     width: max(0, bounds.width - left - 12), height: height)
        }
    }

    var highlightedRow = false {
        didSet {
            setAccessibilitySelected(highlightedRow)
            needsDisplay = true
        }
    }
    private var hovering = false { didSet { needsDisplay = true } }
    var highlightColor: NSColor? {
        if isHighlighted { return .labelColor.withAlphaComponent(0.18) }
        if highlightedRow { return .controlAccentColor.withAlphaComponent(hovering ? 0.24 : 0.16) }
        return hovering ? .labelColor.withAlphaComponent(0.10) : nil
    }
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func draw(_ dirtyRect: NSRect) {
        guard let highlightColor else { return }
        highlightColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: highlightRadius, yRadius: highlightRadius).fill()
    }
}

private final class RowsView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class ExpansionPanel: NSPanel, NSSearchFieldDelegate {
    private let options: ExpansionPreferences
    private let availableFrame: CGRect
    private let menuAnchor: CGPoint
    private var items: [PanelItem]
    private var discovery: Task<Void, Never>?
    private var pendingChoice: Int?
    private var captured = Set<CGWindowID>()
    private var selection: ItemSelection
    private let scroll = NSScrollView()
    private let rows = RowsView()
    private let empty = MenuLabel(labelWithString: "")
    private var buttons = [PanelButton]()
    private var targetFrame: NSRect
    private(set) var search: PanelFilter?
    private var snapshots: Task<Void, Never>?
    private var closing = false
    var onClose: (() -> Void)?
    var onChoose: ((StatusWindow) -> Void)?
    var onSettings: (() -> Void)?
    var onRestore: (() -> Void)?

    override var canBecomeKey: Bool { true }

    init(options: ExpansionPreferences, windows: [StatusWindow], visible: CGRect, anchor: CGPoint,
         accessibility: Bool) {
        // Window Server can identify every item as Control Center. Without
        // Accessibility there is no trustworthy list to display or capture.
        let items = accessibility ? windows.enumerated().map {
            PanelItem(window: $0.element, position: $0.offset + 1)
        } : []
        availableFrame = visible
        menuAnchor = anchor
        self.options = options
        self.items = items
        selection = ItemSelection(items.map(\.name))
        let list = options.layout == .list
        let filter = list && options.showFilter && !items.isEmpty
        let help = items.isEmpty
        let inset = PanelPlacement.inset
        let size: CGSize
        if help {
            size = CGSize(width: 344, height: 90)
        } else if list {
            size = PanelPlacement.listSize(matches: items.count, showFilter: filter)
        } else {
            size = CGSize(width: 2 * inset + PanelStyle.barWidth(items.count),
                          height: 2 * inset + PanelStyle.barDiameter)
        }
        let frame = PanelPlacement.frame(size: size, visible: visible, anchor: anchor)
        targetFrame = frame
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .popUpMenu
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        title = String(localized: "layout.title")
        animationBehavior = .none
        let glass = NSGlassEffectView(frame: NSRect(origin: .zero, size: frame.size))
        glass.style = .regular
        glass.cornerRadius = list || help ? PanelStyle.radius : frame.height / 2
        glass.wantsLayer = true
        let surface = NSView(frame: glass.bounds)
        surface.autoresizingMask = [.width, .height]
        glass.contentView = surface
        contentView = glass

        let width = frame.width - 2 * inset
        if filter {
            let field = PanelFilter(frame: NSRect(x: inset, y: frame.height - PanelPlacement.filterHeight,
                                                  width: width, height: PanelPlacement.filterHeight - inset))
            field.isBezeled = false
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
            field.centersPlaceholder = false
            field.font = .systemFont(ofSize: 13)
            field.textColor = .labelColor
            field.placeholderString = String(localized: "panel.filter")
            field.setAccessibilityLabel(field.placeholderString)
            let symbol = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
            (field.cell as? NSSearchFieldCell)?.searchButtonCell?.image =
                symbol?.withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
            field.autoresizingMask = [.minYMargin]
            field.delegate = self
            surface.addSubview(field)
            search = field
        }

        if help {
            let label = MenuLabel(wrappingLabelWithString: String(localized:
                accessibility ? "panel.empty" : "layout.axMissing"))
            label.font = .systemFont(ofSize: 13)
            label.textColor = .labelColor
            label.alignment = .center
            label.frame = NSRect(x: 16, y: 40, width: frame.width - 32, height: 40)
            surface.addSubview(label)
            let title = String(localized: accessibility ? "menu.settings" : "login.systemSettings")
            let settingsButton = NSButton(title: title, target: self, action: #selector(settings))
            let restore = NSButton(title: String(localized: "menu.restore"), target: self, action: #selector(showAll))
            let restoreWidth = accessibility ? (width - inset) / 2 : 116
            let settingsWidth = width - inset - restoreWidth
            settingsButton.bezelStyle = .glass
            settingsButton.frame = NSRect(x: inset, y: inset, width: settingsWidth, height: 28)
            restore.bezelStyle = .glass
            restore.frame = NSRect(x: settingsButton.frame.maxX + inset, y: inset, width: restoreWidth, height: 28)
            surface.addSubview(settingsButton)
            surface.addSubview(restore)
            return
        }

        let header = filter ? PanelPlacement.filterHeight : 0
        scroll.frame = NSRect(x: inset, y: inset, width: width, height: max(0, frame.height - 2 * inset - header))
        scroll.autoresizingMask = [.height]
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.hasHorizontalScroller = !list && width < PanelStyle.barWidth(items.count)
        scroll.autohidesScrollers = true
        scroll.documentView = rows
        surface.addSubview(scroll)
        empty.stringValue = String(localized: "panel.noResults")
        empty.alignment = .center
        empty.font = .systemFont(ofSize: 13)
        empty.textColor = .labelColor
        rows.addSubview(empty)
        for (index, item) in items.enumerated() {
            let button = PanelButton(list: list)
            configure(button, for: item)
            button.tag = index
            button.target = self
            button.action = #selector(choose(_:))
            rows.addSubview(button)
            buttons.append(button)
        }
        layoutRows()
    }

    func present() {
        // Animate only presentation. Keep the window, hit targets and search
        // editor at their final coordinates even on the first keystroke.
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0
            fade.toValue = 1
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.98
            scale.toValue = 1
            let entrance = CAAnimationGroup()
            entrance.duration = 0.12
            fade.duration = entrance.duration
            scale.duration = entrance.duration
            entrance.animations = [fade, scale]
            entrance.timingFunction = CAMediaTimingFunction(name: .easeOut)
            contentView?.layer?.add(entrance, forKey: "panelEntrance")
        }
        makeKeyAndOrderFront(nil)
        guard !items.isEmpty else { return }
        if let search { makeFirstResponder(search) }
        let targets = items.map(\.window)
        resolveOwners(targets)
        snapshots = Task { [weak self] in
            await StatusSnapshots.load(targets) { [weak self] id, image in
                guard let self, !closing, let index = items.firstIndex(where: { $0.window.id == id }) else {
                    return
                }
                captured.insert(id)
                let scale = 18 / CGFloat(max(image.width, image.height))
                let size = NSSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                buttons[index].icon.image = NSImage(cgImage: image, size: size)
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
            // A toggle from Show All may still be folding the divider.
            if targets.contains(where: { $0.onScreen }) { try? await Task.sleep(for: .milliseconds(100)) }
            let owners = await StatusWindow.resolve(targets, applications: applications)
            guard !Task.isCancelled, let self, !closing else { return }
            discovery = nil
            for index in items.indices {
                var window = items[index].window
                guard let pid = owners[window.id] else { continue }
                window.sourcePID = pid
                items[index] = PanelItem(window: window, position: index + 1)
                configure(buttons[index], for: items[index])
            }
            selection.updateNames(items.map(\.name), query: search?.stringValue ?? "")
            layoutRows()
            if let pendingChoice { onChoose?(items[pendingChoice].window) }
        }
    }

    private func configure(_ button: PanelButton, for item: PanelItem) {
        let list = options.layout == .list
        button.nameLabel?.stringValue = item.name
        if !captured.contains(item.window.id) { button.icon.image = item.icon }
        button.setAccessibilityLabel(item.name)
        if !list && options.showTooltips { button.toolTip = item.name }
    }

    private func layoutRows() {
        let list = options.layout == .list
        let count = CGFloat(selection.matches.count)
        let rowHeight = PanelPlacement.rowHeight
        if list {
            // Keep the field editor and its marked text alive while the panel
            // grows or shrinks below the same menu-bar anchor.
            let size = PanelPlacement.listSize(matches: selection.matches.count, showFilter: options.showFilter)
            let target = PanelPlacement.frame(size: size, visible: availableFrame, anchor: menuAnchor)
            // Compare destinations, since another keystroke can reverse an
            // in-flight resize before the first frame has even been drawn.
            if target != targetFrame {
                targetFrame = target
                if isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    NSAnimationContext.runAnimationGroup { context in
                        context.duration = 0.1
                        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        animator().setFrame(target, display: true)
                    }
                } else {
                    setFrame(target, display: true)
                    contentView?.layoutSubtreeIfNeeded()
                }
            }
            let header = search == nil ? 0 : PanelPlacement.filterHeight
            scroll.hasVerticalScroller = count * rowHeight > target.height - 2 * PanelPlacement.inset - header
        }
        let width = scroll.contentSize.width
        let diameter = PanelStyle.barDiameter
        rows.frame.size = NSSize(width: list ? width : max(width, PanelStyle.barWidth(items.count)),
                                 height: list ? max(rowHeight, count * rowHeight) : diameter)
        let labelHeight = empty.intrinsicContentSize.height
        empty.frame = NSRect(x: 0, y: floor((rowHeight - labelHeight) / 2), width: width, height: labelHeight)
        empty.isHidden = count > 0
        for button in buttons { button.isHidden = true }
        for (row, index) in selection.matches.enumerated() {
            let button = buttons[index]
            button.isHidden = false
            button.frame = list
                ? NSRect(x: 0, y: CGFloat(row) * rowHeight, width: width, height: rowHeight)
                : NSRect(x: CGFloat(row) * PanelStyle.barStride, y: 0, width: diameter, height: diameter)
        }
        if list { highlightSelection() }
    }

    private func highlightSelection() {
        for button in buttons { button.highlightedRow = button.tag == selection.selected }
        if let index = selection.selected {
            let button = buttons[index]
            button.scrollToVisible(button.bounds)
            NSAccessibility.post(element: button, notification: .selectedChildrenChanged)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        pendingChoice = nil
        selection.filter(search?.stringValue ?? "")
        layoutRows()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.isDisjoint(with: [.command, .control, .option]),
           (firstResponder as? NSTextView)?.hasMarkedText() != true {
            switch event.keyCode {
            case 53: close(); return
            case 125, 126:
                guard options.layout == .list else { break }
                selection.move(up: event.keyCode == 126)
                highlightSelection()
                return
            case 36, 76:
                guard options.layout == .list else { break }
                if !event.isARepeat, let index = selection.selected { choose(buttons[index]) }
                return
            default: break
            }
        }
        super.sendEvent(event)
    }

    @objc private func choose(_ sender: NSButton) {
        guard !closing else { return }
        if discovery != nil {
            pendingChoice = sender.tag
        } else {
            onChoose?(items[sender.tag].window)
        }
    }

    @objc private func settings() { onSettings?() }
    @objc private func showAll() { onRestore?() }

    override func resignKey() {
        super.resignKey()
        if options.closeOnBlur { close() }
    }

    override func close() {
        guard !closing else { return }
        closing = true
        contentView?.layer?.removeAnimation(forKey: "panelEntrance")
        discovery?.cancel()
        discovery = nil
        snapshots?.cancel()
        snapshots = nil
        super.close()
        onClose?()
    }
}

import AppKit
import MenuBarCore

private final class PanelButton: NSButton {
    var highlightedRow = false {
        didSet {
            setAccessibilitySelected(highlightedRow)
            needsDisplay = true
        }
    }
    private var hovering = false { didSet { needsDisplay = true } }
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
        if highlightedRow || hovering || isHighlighted {
            let fill: NSColor = highlightedRow ? .controlAccentColor : .labelColor
            fill.withAlphaComponent(isHighlighted ? 0.28 : highlightedRow ? 0.18 : 0.09).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7, yRadius: 7).fill()
        }
        super.draw(dirtyRect)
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
    private let empty = NSTextField(labelWithString: "")
    private var buttons = [PanelButton]()
    private(set) var search: NSSearchField?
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
        let size: CGSize
        if help {
            size = CGSize(width: 344, height: 78)
        } else if list {
            size = PanelPlacement.listSize(matches: items.count, showFilter: filter)
        } else {
            size = CGSize(width: 16 + CGFloat(items.count) * 38, height: 54)
        }
        let frame = PanelPlacement.frame(size: size, visible: visible, anchor: anchor)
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
        let surface = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
        surface.material = .popover
        surface.state = .active
        surface.blendingMode = .behindWindow
        surface.wantsLayer = true
        surface.layer?.cornerRadius = 14
        surface.layer?.masksToBounds = true
        contentView = surface

        let width = frame.width - 16
        if filter {
            let field = NSSearchField(frame: NSRect(x: 8, y: frame.height - PanelPlacement.filterHeight,
                                                     width: width, height: 26))
            field.placeholderString = String(localized: "panel.filter")
            field.setAccessibilityLabel(field.placeholderString)
            field.autoresizingMask = [.minYMargin]
            field.delegate = self
            surface.addSubview(field)
            search = field
        }

        if help {
            let label = NSTextField(wrappingLabelWithString: String(localized:
                accessibility ? "panel.empty" : "layout.axMissing"))
            label.font = .systemFont(ofSize: 12)
            label.alignment = .center
            label.frame = NSRect(x: 8, y: 36, width: width, height: 33)
            surface.addSubview(label)
            let title = String(localized: accessibility ? "menu.settings" : "login.systemSettings")
            let settingsButton = NSButton(title: title, target: self, action: #selector(settings))
            let settingsWidth: CGFloat = accessibility ? 116 : 188
            let left = (surface.bounds.width - settingsWidth - 122) / 2
            settingsButton.frame = NSRect(x: left, y: 6, width: settingsWidth, height: 28)
            surface.addSubview(settingsButton)
            let restore = NSButton(title: String(localized: "menu.restore"), target: self, action: #selector(showAll))
            restore.frame = NSRect(x: settingsButton.frame.maxX + 6, y: 6, width: 116, height: 28)
            surface.addSubview(restore)
        }

        guard !items.isEmpty else { return }
        let header = filter ? PanelPlacement.filterHeight : 0
        scroll.frame = NSRect(x: 8, y: 8, width: width, height: max(0, frame.height - 16 - header))
        scroll.autoresizingMask = [.height]
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.hasHorizontalScroller = !list && width < CGFloat(items.count) * 38
        scroll.autohidesScrollers = true
        scroll.documentView = rows
        surface.addSubview(scroll)
        empty.stringValue = String(localized: "panel.noResults")
        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        rows.addSubview(empty)
        for (index, item) in items.enumerated() {
            let button = PanelButton(frame: .zero)
            button.isBordered = false
            configure(button, for: item)
            button.imagePosition = list ? .imageLeading : .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.alignment = list ? .left : .center
            button.cell?.lineBreakMode = .byTruncatingTail
            button.tag = index
            button.target = self
            button.action = #selector(choose(_:))
            rows.addSubview(button)
            buttons.append(button)
        }
        layoutRows()
    }

    func present() {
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
                buttons[index].image = NSImage(cgImage: image, size: size)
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

    private func configure(_ button: NSButton, for item: PanelItem) {
        let list = options.layout == .list
        button.title = list ? "  " + item.name : ""
        if !captured.contains(item.window.id) { button.image = item.icon }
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
            if target != frame { setFrame(target, display: true) }
            scroll.hasVerticalScroller = count * rowHeight > scroll.frame.height
        }
        let width = scroll.contentSize.width
        rows.frame.size = NSSize(width: list ? width : max(width, count * 38),
                                 height: list ? max(rowHeight, count * rowHeight) : 38)
        empty.frame = NSRect(x: 0, y: 7, width: width, height: 20)
        empty.isHidden = count > 0
        for button in buttons { button.isHidden = true }
        for (row, index) in selection.matches.enumerated() {
            let button = buttons[index]
            button.isHidden = false
            button.frame = list
                ? NSRect(x: 6, y: CGFloat(row) * rowHeight, width: width - 12, height: rowHeight)
                : NSRect(x: CGFloat(row) * 38, y: 0, width: 38, height: 38)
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
        discovery?.cancel()
        discovery = nil
        snapshots?.cancel()
        snapshots = nil
        super.close()
        onClose?()
    }
}

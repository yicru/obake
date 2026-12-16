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
    private let items: [PanelItem]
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

    init(options: ExpansionPreferences, items: [PanelItem], visible: CGRect, anchor: CGPoint,
         accessibility: Bool) {
        self.options = options
        self.items = items
        selection = ItemSelection(items.map(\.name))
        let list = options.layout == .list
        let filter = list && options.showFilter && !items.isEmpty
        let help = !accessibility || items.isEmpty
        let header: CGFloat = filter ? 34 : 0
        let footer: CGFloat = help ? 62 : 0
        let count = CGFloat(items.count)
        let height = list ? min(10, count) * 32 : count == 0 ? 0 : 38
        let size = CGSize(width: list ? 276 : max(help ? 312 : 0, 16 + count * 38),
                          height: 16 + header + height + footer)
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
            let field = NSSearchField(frame: NSRect(x: 8, y: frame.height - 34, width: width, height: 26))
            field.placeholderString = String(localized: "panel.filter")
            field.setAccessibilityLabel(field.placeholderString)
            field.delegate = self
            surface.addSubview(field)
            search = field
        }

        if help {
            let label = NSTextField(wrappingLabelWithString: String(localized:
                accessibility ? "panel.empty" : "panel.needsAccess"))
            label.font = .systemFont(ofSize: 12)
            label.alignment = .center
            label.frame = NSRect(x: 8, y: 36, width: width, height: 33)
            surface.addSubview(label)
            let settingsButton = NSButton(title: String(localized: "menu.settings"), target: self, action: #selector(settings))
            settingsButton.frame = NSRect(x: frame.midX - 119, y: 6, width: 116, height: 28)
            surface.addSubview(settingsButton)
            let restore = NSButton(title: String(localized: "menu.restore"), target: self, action: #selector(showAll))
            restore.frame = NSRect(x: frame.midX + 3, y: 6, width: 116, height: 28)
            surface.addSubview(restore)
        }

        guard !items.isEmpty else { return }
        scroll.frame = NSRect(x: 8, y: 8 + footer, width: width,
                              height: max(0, frame.height - 16 - header - footer))
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = list && height < count * 32
        scroll.hasHorizontalScroller = !list && width < count * 38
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
            button.title = list ? "  " + item.name : ""
            button.image = item.icon
            button.imagePosition = list ? .imageLeading : .imageOnly
            button.imageScaling = .scaleProportionallyDown
            button.alignment = list ? .left : .center
            button.cell?.lineBreakMode = .byTruncatingTail
            button.setAccessibilityLabel(item.name)
            if !list && options.showTooltips { button.toolTip = item.name }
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
        if let search { makeFirstResponder(search) }
        let targets = items.map(\.window)
        snapshots = Task { [weak self] in
            await StatusSnapshots.load(targets) { [weak self] id, image in
                guard let self, !closing, let index = items.firstIndex(where: { $0.window.id == id }) else {
                    return
                }
                let scale = 18 / CGFloat(max(image.width, image.height))
                let size = NSSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                buttons[index].image = NSImage(cgImage: image, size: size)
            }
        }
    }

    private func layoutRows() {
        let list = options.layout == .list
        let count = CGFloat(selection.matches.count)
        let width = scroll.contentSize.width
        rows.frame.size = NSSize(width: list ? width : max(width, count * 38),
                                 height: list ? max(32, count * 32) : 38)
        empty.frame = NSRect(x: 0, y: 7, width: width, height: 20)
        empty.isHidden = count > 0
        for button in buttons { button.isHidden = true }
        for (row, index) in selection.matches.enumerated() {
            let button = buttons[index]
            button.isHidden = false
            button.frame = list
                ? NSRect(x: 6, y: CGFloat(row) * 32, width: width - 12, height: 32)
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
        onChoose?(items[sender.tag].window)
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
        snapshots?.cancel()
        snapshots = nil
        super.close()
        onClose?()
    }
}

import AppKit
import MenuBarCore
import Sparkle

/// Pre-rasterize both template icons into in-memory DeviceRGB bitmaps once so
/// NSStatusBarButton never re-decodes URLs or runs ColorSync LUT conversions on toggle.
@MainActor
enum MenuMark {
    static let normal: NSImage = load("menubar-normal")
    static let folded: NSImage = load("menubar-folded")

    static func image(folded: Bool) -> NSImage {
        folded ? Self.folded : Self.normal
    }

    private static func load(_ name: String) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        guard let source = Bundle.main.image(forResource: NSImage.Name(name))
            ?? NSImage(named: NSImage.Name(name)) else {
            let empty = NSImage(size: size)
            empty.isTemplate = true
            return empty
        }
        let image = NSImage(size: size)
        for scale in [1, 2] {
            let pixels = 18 * scale
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixels,
                pixelsHigh: pixels,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            ) else { continue }
            rep.size = size
            NSGraphicsContext.saveGraphicsState()
            if let context = NSGraphicsContext(bitmapImageRep: rep) {
                NSGraphicsContext.current = context
                source.draw(
                    in: NSRect(origin: .zero, size: size),
                    from: .zero,
                    operation: .copy,
                    fraction: 1.0
                )
            }
            NSGraphicsContext.restoreGraphicsState()
            image.addRepresentation(rep)
        }
        if image.representations.isEmpty {
            source.isTemplate = true
            return source
        }
        image.cacheMode = .never
        image.isTemplate = true
        return image
    }
}

#if !WINDOW_TEST
@main
#endif
@MainActor
enum Application {
    static func main() {
        if let preview = PanelPreview(environment: ProcessInfo.processInfo.environment) {
            let app = NSApplication.shared
            app.delegate = preview
            withExtendedLifetime(preview) { app.run() }
            return
        }
        if Bundle.main.bundleURL.pathExtension == "app" {
            LegacyPreferences.migrate()
        }
        let app = NSApplication.shared
        let controller = AppController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}

final class AppWindow: NSWindow {
    static let settingsSize = NSSize(width: 720, height: 520)

    static func make(content: SettingsViewController) -> AppWindow {
        let window = AppWindow(contentRect: NSRect(origin: .zero, size: settingsSize),
                               styleMask: [.titled, .closable, .fullSizeContentView],
                               backing: .buffered, defer: false)
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.install(content)
        window.center()
        return window
    }

    func install(_ content: SettingsViewController) {
        contentViewController = content
        let height = min(Self.settingsSize.height, screen?.visibleFrame.height ?? Self.settingsSize.height)
        setContentSize(NSSize(width: Self.settingsSize.width, height: height))
    }

    // Handle a plain Escape even when no control owns focus.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.charactersIgnoringModifiers == "\u{1b}",
           event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
           attachedSheet == nil {
            performClose(nil)
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private static let normalAccessibilityLabel = String(localized: "status.button.normal")
    private static let foldedAccessibilityLabel = String(localized: "status.button.folded")
    private static let normalToolTip = String(localized: "status.tip.normal")
    private static let foldedToolTip = String(localized: "status.tip.folded")

    private(set) var session = Session() {
        didSet {
            guard session != oldValue else { return }
            if session.divider != oldValue.divider {
                if session.divider == .normal {
                    // This also covers a temporary reveal for click fallback.
                    panel?.discardSnapshots()
                    panelItems = nil
                }
                updateItems()
            }
            if session.pane != nil, let content = settings?.window?.contentViewController as? SettingsViewController {
                content.update(session: session)
            }
        }
    }
    let preferences = Preferences()

    private let control = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let separator = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var contextMenu: NSMenu?
    private var appliedFolded: Bool?
    private var settings: NSWindowController?
    private var savedWindowOrigin: NSPoint?
    private var lastPane = Session.Pane.expansion
    private(set) var shortcutRefresh: Timer?
    private(set) var panel: ExpansionPanel?
    // nil means denied. An authorized but empty Quartz read is retryable.
    var panelSnapshot: () -> [StatusWindow]? = {
        PanelPermission.accessibility.granted ? StatusWindow.read() : nil
    }
    private(set) var panelItems: PanelItemCache?
    var snapshotter = StatusSnapshots()
    private var pendingPanel: Task<Void, Never>?
    private var deferredFold: Task<Void, Never>?
    private var fold: StatusWindow.Fold?
    private var beforeFolding: [(display: CGRect, items: [StatusWindow])] = []
    private var activation: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if NSApp.activationPolicy() != .accessory { NSApp.setActivationPolicy(.accessory) }
        control.autosaveName = "ManagerControl"
        separator.autosaveName = "ManagerDivider"
        separator.button?.title = "|"
        separator.button?.setAccessibilityLabel(String(localized: "status.divider"))
        control.button?.target = self
        control.button?.action = #selector(click(_:))
        control.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        // Install the minimal application menu at launch so macOS Accessibility /
        // System Events exposes the status bar items (menu bar 2) immediately.
        installMainMenu()
        updateItems()
        preferences.start { [weak self] in self?.toggle() }
        if preferences.automaticUpdateChecksEnabled {
            DispatchQueue.main.async { [weak self] in
                self?.preferences.startUpdaterIfAutomaticChecksEnabled()
            }
        }
        let defaults = UserDefaults.standard
        if let pane = session.initialPane(
            hasSeenSetup: defaults.bool(forKey: "HasSeenSetup"),
            hasShortcut: preferences.active != nil,
            bundled: preferences.bundled
        ) {
            show(pane)
            defaults.set(true, forKey: "HasSeenSetup")
        } else if preferences.expansion.layout != .inline {
            scheduleInitialFold()
        }
    }

    private func installMainMenu() {
        // Accessory apps have no visible application menu. Supply only the local
        // key equivalents for the frontmost window, without monitoring events.
        let main = NSMenu()
        let commands = NSMenu(title: "obake")
        main.addItem(withTitle: "obake", action: nil, keyEquivalent: "").submenu = commands
        commands.addItem(withTitle: String(localized: "menu.settings"),
                         action: #selector(openPreferences), keyEquivalent: ",").target = self
        commands.addItem(withTitle: String(localized: "menu.quit"),
                         action: #selector(quit), keyEquivalent: "q").target = self
        commands.addItem(withTitle: String(localized: "menu.close"),
                         action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
    }

    private func ensureContextMenu() -> NSMenu {
        if let contextMenu { return contextMenu }
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "") {
            menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
        }
        add(String(localized: "menu.restore"), #selector(restore))
        menu.addItem(.separator())
        add(String(localized: "menu.settings"), #selector(openPreferences), ",")
        add(String(localized: "menu.arrange"), #selector(openGuide))
        add(String(localized: "menu.recovery"), #selector(openRecovery))
        menu.addItem(.separator())
        if preferences.bundled {
            // Defer Sparkle startup until requested; validateMenuItem disables it during an update.
            add(String(localized: "menu.updates"), #selector(checkForUpdates(_:)))
        }
        add(String(localized: "menu.quit"), #selector(quit), "q")
        contextMenu = menu
        return menu
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkForUpdates(_:)) {
            guard let updates = preferences.updatesIfLoaded else { return preferences.bundled }
            return updates.updater.canCheckForUpdates
        }
        return true
    }

    @objc private func checkForUpdates(_ sender: Any?) {
        preferences.checkForUpdates(sender)
    }

    @objc private func click(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            closePanel()
            NSMenu.popUpContextMenu(ensureContextMenu(), with: event, for: sender)
            return
        }
        toggle()
    }

    func changeExpansion(_ options: ExpansionPreferences) {
        closePanel()
        let changedLayout = options.layout != preferences.expansion.layout
        preferences.expansion = options
        if changedLayout {
            if options.layout == .inline { restore() }
            else {
                if session.divider == .wide, fold == nil { restore() }
                foldForPanel()
            }
        }
    }

    func toggle() {
        guard preferences.expansion.layout != .inline,
              session.pane != .arrange else {
            session.toggle()
            return
        }
        if panel != nil || pendingPanel != nil {
            closePanel()
            return
        }
        guard activation == nil else { return }
        let mouse = NSEvent.mouseLocation
        let button = control.button?.window
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
                ?? button?.screen ?? NSScreen.main else { return }
        let bounds = screen.frame
        // AppKit may report the button on a different display from its replica.
        let offset = button.flatMap { window in window.screen.map { $0.frame.maxX - window.frame.maxX } }
        let x = NSApp.currentEvent?.type == .leftMouseUp ? mouse.x : bounds.maxX - (offset ?? 8)
        let anchor = ExpansionPanel.anchor(on: screen, x: x)
        openPanel(on: screen, anchor: anchor)
    }

    // Keep the original display and anchor across both launch measurement
    // and pre-capture. A second toggle cancels only the pending presentation.
    private func waitForFold(on screen: NSScreen, anchor: CGPoint) -> Bool {
        guard let deferredFold else { return false }
        pendingPanel = Task { [weak self] in
            await deferredFold.value
            guard !Task.isCancelled, let self else { return }
            pendingPanel = nil
            guard NSScreen.screens.contains(screen) else { return }
            openPanel(on: screen, anchor: anchor)
        }
        return true
    }

    private func openPanel(on screen: NSScreen, anchor: CGPoint, attempt: Int = 0,
                           previousEmpty: CGRect? = nil) {
        guard !waitForFold(on: screen, anchor: anchor) else { return }
        let snapshot = panelSnapshot()
        let accessibility = snapshot != nil
        let cache = panelItems ?? PanelItemCache()
        cache.snapshotter = snapshotter
        panelItems = accessibility ? cache : nil
        // A completely empty read is transient (even our own status items
        // are missing). Preserve the visible thumbnails through the retry.
        if let snapshot, !snapshot.isEmpty { cache.reconcile(snapshot) }
        let result = snapshot.map { scan(on: screen, snapshot: $0) }
        let windows = result?.items ?? []
        let empty = result?.emptyDivider
        // On a normal-width miss give AppKit one more pass before recording
        // the fold. Then check the displaced replicas on the original display.
        if !accessibility || !windows.isEmpty || attempt > 0 {
            foldForPanel(snapshot: snapshot)
            if accessibility, waitForFold(on: screen, anchor: anchor) { return }
        }
        if accessibility, windows.isEmpty, attempt < 2 {
            pendingPanel = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(attempt == 0 ? 80 : 140))
                guard !Task.isCancelled, let self else { return }
                pendingPanel = nil
                guard NSScreen.screens.contains(screen) else { return }
                openPanel(on: screen, anchor: anchor, attempt: attempt + 1, previousEmpty: empty)
            }
            return
        }
        let unavailable = accessibility && windows.isEmpty && (empty == nil || empty != previousEmpty)
        var authorized = accessibility
        pendingPanel = cache.prepare(windows, reselect: { [weak self] in
            guard let self, NSScreen.screens.contains(screen) else { return [] }
            guard let latest = panelSnapshot() else {
                authorized = false
                return []
            }
            if !latest.isEmpty { cache.reconcile(latest) }
            return scan(on: screen, snapshot: latest).items
        }) { [weak self] items in
            guard let self else { return }
            pendingPanel = nil
            guard NSScreen.screens.contains(screen) else { return }
            if !authorized { panelItems = nil }
            presentPanel(items, cache: cache, on: screen, anchor: anchor, accessibility: authorized,
                         unavailable: unavailable || (!windows.isEmpty && items.isEmpty))
        }
    }

    private func presentPanel(_ items: [PanelItem], cache: PanelItemCache, on screen: NSScreen, anchor: CGPoint,
                              accessibility: Bool, unavailable: Bool) {
        let plan = cache.snapshots(for: items.map(\.window),
                                   permitted: accessibility && cache.snapshotter.permitted())
        let view = ExpansionPanel(options: preferences.expansion, items: items, snapshots: plan.images,
                                  visible: ExpansionPanel.available(on: screen), anchor: anchor,
                                  accessibility: accessibility, unavailable: unavailable)
        panel = view
        view.onClose = { [weak self] in self?.panel = nil }
        view.onSettings = { [weak self] in
            if accessibility {
                self?.openPreferences()
            } else {
                self?.panel?.close()
                PanelPermission.accessibility.openSettings()
            }
        }
        view.onRestore = { [weak self] in self?.restore() }
        view.onRetry = { [weak self] in
            self?.closePanel()
            self?.openPanel(on: screen, anchor: anchor)
        }
        let display = quartzRect(screen.frame)
        view.onChoose = { [weak self] in self?.activate($0, on: display) }
        view.present(cache: cache, capture: plan.missing)
    }

    func scheduleInitialFold() {
        deferredFold = Task { [weak self] in
            var startup = StatusWindow.Startup()
            // A turn of the main queue need not include a menu bar layout.
            // Sample across frames, then read Quartz only at a stable position.
            for delay in [40, 60, 100, 160, 240] {
                try? await Task.sleep(for: .milliseconds(delay))
                guard !Task.isCancelled, let self else { return }
                let frame = normalDividerFrame.map(quartzRect)
                guard let snapshot = startup.snapshot(at: frame, read: StatusWindow.read) else { continue }
                foldForPanel(snapshot: snapshot)
                return
            }
            // No reliable baseline. Leave the divider normal for the next open.
            self?.deferredFold = nil
        }
    }

    private func foldForPanel(snapshot: [StatusWindow]? = nil) {
        deferredFold?.cancel()
        deferredFold = nil
        guard session.divider == .normal else { return }
        let windows = snapshot ?? StatusWindow.read()
        guard let frame = normalDividerFrame, !windows.isEmpty else {
            // Startup and layout changes can precede the first AppKit layout.
            // Never record the old wide window as the normal width.
            if snapshot == nil {
                deferredFold = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(100))
                    guard !Task.isCancelled else { return }
                    self?.foldForPanel(snapshot: StatusWindow.read())
                }
            }
            return
        }
        recordFold(frame, windows: windows)
        let visible = beforeFolding.flatMap(\.items).filter(\.onScreen)
        guard !visible.isEmpty, snapshotter.permitted() else {
            session.toggle()
            return
        }

        let cache = panelItems ?? PanelItemCache()
        cache.snapshotter = snapshotter
        panelItems = cache
        deferredFold = Task { [weak self] in
            await cache.prefetch(visible)
            guard !Task.isCancelled, let self else { return }
            deferredFold = nil
            guard session.divider == .normal, let current = normalDividerFrame else { return }
            // A layout or process change may have occurred during capture.
            if let latest = panelSnapshot(), !latest.isEmpty {
                cache.reconcile(latest)
                recordFold(current, windows: latest)
            }
            session.toggle()
        }
    }

    private func recordFold(_ frame: CGRect, windows: [StatusWindow]) {
        fold = StatusWindow.Fold(originalWidth: frame.width, windows: windows)
        beforeFolding = NSScreen.screens.map { screen in
            (quartzRect(screen.frame), hiddenWindows(on: screen, snapshot: windows))
        }
    }

    private var normalDividerFrame: CGRect? {
        // The normal status item is a single "|" glyph, never a screen-wide spacer.
        guard let frame = separator.button?.window?.frame, !frame.isEmpty,
              frame.width < frame.height * 4 else { return nil }
        return frame
    }

    private func quartzRect(_ frame: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
    }

    func hiddenWindows(on target: NSScreen? = nil, snapshot: [StatusWindow]? = nil) -> [StatusWindow] {
        scan(on: target, snapshot: snapshot ?? StatusWindow.read()).items
    }

    private func scan(on target: NSScreen?, snapshot: [StatusWindow]) -> (items: [StatusWindow], emptyDivider: CGRect?) {
        guard let window = separator.button?.window, !window.frame.isEmpty,
              session.divider == .wide || normalDividerFrame != nil else { return ([], nil) }
        // The wide divider can span two displays. Its right edge stays on the
        // originating menu bar even when most of its area is on the left display.
        let edge = CGPoint(x: window.frame.maxX - 1, y: window.frame.midY)
        let screens = NSScreen.screens
        guard let origin = screens.first(where: { $0.frame.contains(edge) }) ?? window.screen else { return ([], nil) }
        let screen = target ?? origin
        let display = quartzRect(screen.frame)
        // The replicated status button's local NSWindow number can exceed
        // UInt32.max. Measure relative to the right edge, never cast it to a CG ID.
        var divider = quartzRect(window.frame)
        if screen != origin {
            divider.origin.x += screen.frame.maxX - origin.frame.maxX
            divider.origin.y = display.minY
            let menuHeight = screen.frame.maxY - screen.visibleFrame.maxY
            if menuHeight > 0 { divider.size.height = menuHeight }
        }
        let wide = session.divider == .wide
        let prior = wide ? beforeFolding.first { $0.display == display }?.items ?? [] : []
        let items = StatusWindow.hidden(in: snapshot, divider: divider, display: display,
                                        beforeFolding: prior, multipleDisplays: screens.count > 1,
                                        fold: wide ? fold : nil)
        guard items.isEmpty, !wide || fold != nil else { return (items, nil) }
        return (items, StatusWindow.emptyDivider(in: snapshot, divider: divider, display: display,
                                                 beforeFolding: prior, fold: wide ? fold : nil))
    }

    private func activate(_ item: StatusWindow, on display: CGRect) {
        guard activation == nil else { return }
        guard PanelPermission.accessibility.granted else {
            openPreferences()
            return
        }
        if preferences.expansion.closeOnBlur { panel?.close() }
        activation = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { activation = nil } }
            let result = await item.press()
            guard !Task.isCancelled else { return }
            switch result {
            case .sent, .uncertain: return
            case .unsupported:
                // Some custom status buttons expose no AX action. Reacquire the
                // same window after the divider contracts, never click a neighbour.
                session.restore()
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                if item.clickIfVisible(on: display) {
                    try? await Task.sleep(for: .milliseconds(350))
                    if !Task.isCancelled { foldForPanel() }
                    return
                }
            case .unavailable: break
            }
            openPreferences()
            if let window = settings?.window, window.attachedSheet == nil {
                let alert = NSAlert()
                alert.messageText = String(localized: "panel.failed")
                alert.informativeText = String(localized: "panel.manual")
                await alert.beginSheetModal(for: window)
            }
        }
    }

    private func closePanel() {
        pendingPanel?.cancel()
        pendingPanel = nil
        panel?.close()
    }

    private func dismissPanel() {
        closePanel()
        deferredFold?.cancel()
        deferredFold = nil
        activation?.cancel()
        activation = nil
        beforeFolding = []
        fold = nil
        panelItems = nil
    }

    /// Request only the width of the widest connected screen (capped at 5,000 pt)
    /// so we never allocate oversized 10,000 px IOSurfaces on laptop displays.
    private static func wideSeparatorLength() -> CGFloat {
        let maxWidth = NSScreen.screens.reduce(CGFloat(0)) { max($0, $1.frame.width) }
        let target = maxWidth > 0 ? ceil(maxWidth) : 1_800
        return min(target, 5_000)
    }

    private func updateItems() {
        let folded = session.divider == .wide
        guard appliedFolded != folded else { return }
        appliedFolded = folded

        // Clear the divider title BEFORE expanding and restore it AFTER shrinking
        // so AppKit's NSStatusItemReplicantShadowView never draws or blurs a giant
        // wide glyph bitmap (avoiding vImageConvolve CPU spikes and IOSurface bloat).
        if folded {
            separator.button?.title = ""
            separator.button?.isEnabled = false
            separator.length = Self.wideSeparatorLength()
        } else {
            separator.length = NSStatusItem.variableLength
            separator.button?.title = "|"
            separator.button?.isEnabled = true
        }

        control.button?.image = MenuMark.image(folded: folded)
        control.button?.setAccessibilityLabel(folded
            ? Self.foldedAccessibilityLabel
            : Self.normalAccessibilityLabel)
        if folded, preferences.expansion.layout != .inline, session.pane != .arrange {
            control.button?.toolTip = String(localized: "panel.tip")
            return
        }
        control.button?.toolTip = folded
            ? Self.foldedToolTip
            : Self.normalToolTip
    }

    @objc func restore() {
        dismissPanel()
        session.restore()
    }
    @objc func openPreferences() { show(lastPane) }
    @objc func openGuide() { show(.arrange) }
    @objc func openRecovery() { show(.arrange) }
    @objc func quit() { NSApp.terminate(nil) }

    func selectPane(_ pane: Session.Pane) {
        guard let current = session.pane, current != pane else { return }
        if pane == .arrange { dismissPanel() }
        session.select(pane)
        lastPane = pane
        if pane == .general { preferences.refreshLogin() }
        updateShortcutRefresh()
    }

    // All entry points share this one window, including a Finder reopen.
    private func show(_ pane: Session.Pane) {
        dismissPanel()
        session.show(pane)
        if pane == .general { preferences.refreshLogin() }
        if settings == nil {
            let content = SettingsViewController(app: self, preferences: preferences, session: session)
            let window = AppWindow.make(content: content)
            window.delegate = self
            settings = NSWindowController(window: window)
            bindPreferences(to: content)
        } else if let window = settings?.window as? AppWindow {
            if window.contentViewController == nil {
                let content = SettingsViewController(app: self, preferences: preferences, session: session)
                window.install(content)
                if let origin = savedWindowOrigin {
                    var restored = window.frame
                    restored.origin = origin
                    window.setFrame(window.constrainFrameRect(restored, to: window.screen), display: false)
                } else {
                    window.center()
                }
                bindPreferences(to: content)
            } else if let content = window.contentViewController as? SettingsViewController {
                content.update(session: session)
                bindPreferences(to: content)
            }
        }
        guard let window = settings?.window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        settings?.showWindow(nil)
        updateShortcutRefresh()
        NSApp.activate()

        // On macOS 26 a cooperative request from an accessory app can leave
        // Finder active. Retry only for this presentation, after launch/menu
        // tracking, and never for a dismissed or minimized window.
        DispatchQueue.main.async { [weak window] in
            guard let window, window.isVisible, !window.isMiniaturized else { return }
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
            window.makeKeyAndOrderFront(nil)
            if !NSApp.isActive { window.orderFrontRegardless() }
        }
    }

    private func bindPreferences(to content: SettingsViewController) {
        preferences.onChange = { [weak content] in
            content?.model.objectWillChange.send()
        }
    }

    private func stopShortcutRefresh() {
        shortcutRefresh?.invalidate()
        shortcutRefresh = nil
    }

    // System shortcuts can change without an activation event. Only poll while
    // the Settings window is actually visible and unoccluded.
    private func updateShortcutRefresh() {
        guard session.pane == .shortcut, let window = settings?.window,
              window.isVisible, !window.isMiniaturized,
              window.occlusionState.contains(.visible) else {
            stopShortcutRefresh()
            return
        }
        guard shortcutRefresh == nil else { return }
        preferences.updateSystemShortcuts(HotKeys.systemShortcuts())
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.preferences.updateSystemShortcuts(HotKeys.systemShortcuts())
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        shortcutRefresh = timer
    }

    func windowDidChangeOcclusionState(_ notification: Notification) { updateShortcutRefresh() }
    func windowWillClose(_ notification: Notification) {
        if pendingPanel != nil { closePanel() }
        stopShortcutRefresh()
        preferences.onChange = nil
        if let window = settings?.window {
            savedWindowOrigin = window.frame.origin
            // Release all settings views after AppKit finishes closing while
            // keeping the AppWindow instance for single-window reopens.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, !window.isVisible, self.session.pane == nil else { return }
                window.toolbar = nil
                window.contentViewController = nil
                window.contentView = nil
            }
        }
        session.close()
    }
    func windowDidMiniaturize(_ notification: Notification) {
        stopShortcutRefresh()
        session.interruptTrial()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPreferences()
        return false
    }

    private func refreshPermissions() {
        (settings?.window?.contentViewController as? SettingsViewController)?.model.refreshPermissions()
    }

    func windowDidBecomeKey(_ notification: Notification) { refreshPermissions() }

    func applicationDidBecomeActive(_ notification: Notification) {
        if let panelItems, !snapshotter.permitted() {
            panelItems.clearSnapshots()
            panel?.discardSnapshots()
        }
        if let pane = session.pane {
            if pane == .general { preferences.refreshLogin() }
            refreshPermissions()
            if shortcutRefresh != nil {
                preferences.updateSystemShortcuts(HotKeys.systemShortcuts())
            }
        }
    }
    func applicationDidResignActive(_ notification: Notification) { session.interruptTrial() }
    func applicationDidChangeScreenParameters(_ notification: Notification) { restore() }

    func applicationWillTerminate(_ notification: Notification) {
        stopShortcutRefresh()
        preferences.onChange = nil
        restore()
        preferences.stop()
    }
}

import AppKit
import Carbon.HIToolbox
import MenuBarCore
import SwiftUI

@MainActor private protocol HostingSurface {
    var sizingOptions: NSHostingSizingOptions { get }
}
extension NSHostingView: HostingSurface {}

// On a runner without an AX client SwiftUI need not materialize its virtual
// accessibility children. Measure real controls in their hosting windows and
// deliver local mouse events without requesting any system permissions.
struct ControlProbe: NSViewRepresentable {
    final class Marker: NSView {
        var controlName = ""
    }

    let name: String

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {
        view.controlName = name
    }

    static func rect(_ name: String, in window: NSWindow) -> NSRect? {
        // A grouped Form can retain and reuse offscreen row hosts.
        func locate(in view: NSView) -> NSRect? {
            guard !view.isHidden else { return nil }
            if let marker = view as? Marker, marker.controlName == name {
                return view.convert(view.bounds, to: nil)
            }
            for child in view.subviews {
                if let rect = locate(in: child) { return rect }
            }
            return nil
        }
        guard let root = window.contentView else { return nil }
        return locate(in: root)
    }
}

// Run the regular AppKit event loop, with Launch Services supplying the same
// foreground launch and reopen requests that a Finder double-click would send.
@main
@MainActor
enum WindowTests {
    static func main() {
        UserDefaults.standard.set(false, forKey: "HasSeenSetup")
        ExpansionPreferences().save(to: .standard)
        Task { @MainActor in
            guard let controller = NSApp.delegate as? AppController else { fail("Missing delegate") }
            let window = await frontWindow("pane.arrange", controller)
            guard NSApp.mainMenu != nil else { fail("Missing mainMenu at launch") }
            checkMenuMarks()
            weak var original = window.contentViewController as? SettingsViewController
            weak var originalModel = original?.model
            guard original != nil else { fail("Missing SwiftUI content") }
            await checkSettings(controller, window, original!)
            controller.openGuide()
            controller.toggle()
            guard let escape = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
            ) else { fail("Cannot construct Escape event") }
            window.sendEvent(escape)
            guard !window.isVisible, controller.session.pane == nil, controller.session.divider == .normal
            else { fail("Escape did not close and restore the trial") }

            let deadline = Date(timeIntervalSinceNow: 3)
            repeat {
                try? await Task.sleep(for: .milliseconds(50))
            } while (original != nil || originalModel != nil) && Date() < deadline
            guard window.contentViewController == nil, original == nil, originalModel == nil,
                  window.toolbar == nil, controller.preferences.onChange == nil, controller.shortcutRefresh == nil
            else { fail("Closed settings retained the view, model, toolbar, timer or subscription") }
            let reopen = Process()
            reopen.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            reopen.arguments = [Bundle.main.bundlePath]
            do { try reopen.run() } catch { fail("Reopen failed \(error)") }
            let reopened = await frontWindow("pane.expansion", controller)
            guard window === reopened else { fail("Reopen created a second window") }
            guard reopened.contentViewController is SettingsViewController else {
                fail("Reopen did not reattach SwiftUI content")
            }
            await click("sidebar.shortcut", in: reopened)
            guard controller.shortcutRefresh != nil else { fail("Missing shortcut timer on reopen") }
            reopened.performClose(nil)
            guard controller.shortcutRefresh == nil else { fail("Timer survived close") }
            print("Window tests passed")
            fflush(stdout)
            NSApp.terminate(nil)
        }
        Application.main()
    }

    static func checkMenuMarks() {
        for folded in [false, true] {
            let image = MenuMark.image(folded: folded)
            guard image.isTemplate, image.size == NSSize(width: 18, height: 18),
                  let bitmaps = image.representations as? [NSBitmapImageRep],
                  bitmaps.map(\.pixelsWide).sorted() == [18, 36]
            else { fail("Expected pre-rasterized 1x and 2x MenuMark templates") }

            for bitmap in bitmaps {
                let scale = bitmap.pixelsWide / 18
                func alpha(_ x: Int, _ y: Int) -> CGFloat {
                    bitmap.colorAt(x: x * scale, y: y * scale)?.alphaComponent ?? -1
                }
                // Both eyes and the space below them invert. The exposed shadow stays put.
                guard bitmap.pixelsHigh == bitmap.pixelsWide, bitmap.hasAlpha,
                      alpha(7, 7) == (folded ? 1 : 0), alpha(11, 8) == (folded ? 1 : 0),
                      alpha(9, 12) == (folded ? 0 : 1),
                      (0.30...0.38).contains(alpha(15, 10)), (0.30...0.38).contains(alpha(8, 16))
                else { fail("Unexpected MenuMark alpha at \(scale)x (folded: \(folded))") }
            }
        }
    }

    static func checkSettings(_ controller: AppController, _ window: NSWindow, _ content: SettingsViewController) async {
        guard content.model.pane == .arrange, controller.shortcutRefresh == nil,
              !window.styleMask.contains(.resizable), !window.styleMask.contains(.miniaturizable)
        else { fail("Expected first run to open Arrange & Recovery in a fixed window") }
        let frame = window.frame
        send(36, to: window, characters: "\r")
        try? await Task.sleep(for: .milliseconds(200))
        guard content.model.pane == .arrange, content.model.folded else { fail("Return did not start the trial") }
        controller.applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification))
        try? await Task.sleep(for: .milliseconds(150))
        guard !content.model.folded else { fail("Trial survived deactivation") }
        await click("guide.try", in: window)
        guard content.model.folded else { fail("Trial button did not fold") }
        await click("guide.restore", in: window)
        guard !content.model.folded else { fail("Restore button did not restore") }
        controller.openRecovery()
        guard content.model.pane == .arrange else { fail("Recovery left the arrangement pane") }
        controller.openPreferences()
        guard content.model.pane == .expansion else { fail("Expected Expansion") }

        await click("sidebar.general", in: window)
        checkTitle(window, "pane.general")
        guard window.toolbar?.items.contains(where: { $0.itemIdentifier == .toggleSidebar }) != true,
              let restore = ControlProbe.rect("general.restore", in: window),
              let quit = ControlProbe.rect("general.quit", in: window),
              abs(restore.maxX - quit.maxX) <= 1, quit.maxY < restore.minY
        else { fail("Unexpected sidebar toggle or misaligned General actions") }
        guard ControlProbe.rect("settings.updates", in: window) != nil,
              ControlProbe.rect("settings.check", in: window) != nil, controller.preferences.updatesIfLoaded == nil
        else { fail("Missing General controls or eager Sparkle startup") }
        await click("sidebar.permissions", in: window)
        guard content.model.permissions.count == 2, !content.model.needsAccess,
              ControlProbe.rect("permissions.accessibility", in: window) != nil,
              ControlProbe.rect("permissions.recording", in: window) != nil
        else { fail("Missing permission controls or unnecessary Inline warning") }
        await click("sidebar.shortcut", in: window)
        checkApply(controller.preferences)
        checkSelectionWarnings()
        await checkLiveShortcutRefresh(controller, window)
        let preferences = controller.preferences
        preferences.updateSystemShortcuts([Shortcut()])
        try? await Task.sleep(for: .milliseconds(150))
        guard ControlProbe.rect("shortcut.suggestion", in: window) != nil,
              ControlProbe.rect("shortcut.keyboardSettings", in: window) != nil
        else { fail("Missing conflict actions") }
        preferences.updateSystemShortcuts([])
        try? await Task.sleep(for: .milliseconds(150))
        guard ControlProbe.rect("shortcut.suggestion", in: window) == nil,
              ControlProbe.rect("shortcut.keyboardSettings", in: window) == nil,
              ControlProbe.rect("shortcut.test", in: window) != nil
        else { fail("Conflict actions visible without a conflict or missing test row") }
        await click("sidebar.expansion", in: window)
        guard controller.shortcutRefresh == nil, window.frame == frame
        else { fail("Timer survived pane switch or frame changed") }
        await checkLayouts(controller, content)
    }

    static func checkGlass(_ panel: ExpansionPanel) {
        let capsule = panel.model.options.layout == .bar && !panel.model.items.isEmpty
        guard let host = panel.contentView, let surface = host as? HostingSurface,
              surface.sizingOptions.isEmpty, host.layer?.isOpaque == false,
              host.layer?.borderWidth == 0, host.layer?.backgroundColor?.alpha == 0,
              host.layer?.masksToBounds == true,
              host.layer?.cornerCurve == (capsule ? .circular : .continuous),
              host.layer?.cornerRadius == (capsule ? 22 : 20),
              host.bounds.size == panel.frame.size,
              !panel.isOpaque, panel.backgroundColor?.alphaComponent == 0, !panel.hasShadow,
              !panel.styleMask.contains(.titled), panel.styleMask.contains(.nonactivatingPanel),
              panel.styleMask.contains(.fullSizeContentView)
        else { fail("Expected transparent, unsized SwiftUI host without window chrome or shadow") }
        host.layoutSubtreeIfNeeded()
    }

    static func click(_ name: String, in window: NSWindow) async {
        guard let rect = ControlProbe.rect(name, in: window), !rect.isEmpty,
              NSRect(origin: .zero, size: window.frame.size).contains(rect)
        else { fail("Missing or clipped control \(name) in \(window.frame)") }
        let point = NSPoint(x: rect.midX, y: rect.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else { fail("No mouse event") }
            NSApp.postEvent(event, atStart: false)
        }
        try? await Task.sleep(for: .milliseconds(200))
    }

    static func send(_ code: UInt16, to window: NSWindow, characters: String = "") {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { fail("No key") }
        window.sendEvent(event)
    }

    private struct SettingsGeometry: Equatable {
        let sidebar: NSRect
        let firstRowY: CGFloat
        let contentLayout: NSRect
        let closeButton: NSRect
    }

    // Use the denied-access preview to exercise the longest Permissions row
    // independently of the runner's privacy settings.
    private static func checkSidebar(_ content: SettingsViewController) async {
        let window = AppWindow.make(content: content)
        defer { window.close() }
        window.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(250))
        var baseline: SettingsGeometry?
        for pane in Session.Pane.allCases {
            await click("sidebar." + pane.rawValue, in: window)
            guard content.model.pane == pane, let toolbar = window.toolbar, toolbar.isVisible,
                  !toolbar.items.isEmpty, !toolbar.items.contains(where: { $0.itemIdentifier == .toggleSidebar }),
                  let close = window.standardWindowButton(.closeButton),
                  let sidebar = ControlProbe.rect("settings.sidebar", in: window),
                  let first = ControlProbe.rect("sidebar.expansion", in: window)
            else { fail("Missing toolbar or sidebar on \(pane)") }
            let geometry = SettingsGeometry(sidebar: sidebar, firstRowY: first.midY,
                                            contentLayout: window.contentLayoutRect,
                                            closeButton: close.convert(close.bounds, to: nil))
            print("Settings \(pane): \(geometry)")
            guard sidebar.width >= 212, sidebar.minX >= 0, sidebar.maxX < window.frame.width / 2
            else { fail("Unexpected sidebar width or position: \(sidebar)") }
            if let baseline, geometry != baseline { fail("Settings chrome shifted on \(pane)") }
            baseline = geometry

            // The title probes measure the single-line, uncompressed Text.
            // Require the entire label to fit, including alongside the badge.
            for row in Session.Pane.allCases {
                guard let title = ControlProbe.rect("sidebar.title." + row.rawValue, in: window),
                      !title.isEmpty, sidebar.contains(title)
                else { fail("Clipped sidebar title for \(row) on \(pane)") }
                if row == .permissions && pane == .permissions {
                    guard let warning = ControlProbe.rect("sidebar.warning", in: window),
                          sidebar.contains(warning), warning.minX > title.maxX
                    else { fail("Permissions warning overlaps the title or sidebar edge") }
                }
            }
        }
        print("Sidebar layout passed (\(Bundle.main.preferredLocalizations.first ?? "unknown"))")
    }

    // Simulate ten Control Center replicas without AX or recording rights.
    // Observe exactly what the first hosting view receives on both opens.
    static func checkInitialItems(visible: CGRect, anchor: CGPoint) async {
        let apps = PanelPreview.samples()
        let windows = apps.map(\.window)
        var scans = 0
        let cache = PanelItemCache(lookup: { pid, _ in
            guard pid != getpid(), let index = windows.firstIndex(where: { pid_t($0.id) == pid }) else { return nil }
            return PanelOwner(name: apps[index].name, icon: apps[index].icon)
        }, resolve: { targets, _ in
            scans += 1
            let sources = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, pid_t($0.id)) })
            return .init(windows: targets, sources: sources)
        })
        for layout in [ExpansionLayout.list, .bar] {
            var options = ExpansionPreferences()
            options.layout = layout
            var panel: ExpansionPanel?
            let task = cache.prepare(windows) { items in
                guard panel == nil else { fail("Published multiple initial models") }
                panel = ExpansionPanel(options: options, items: items, visible: visible, anchor: anchor,
                                       accessibility: true)
            }
            if layout == .bar, task != nil { fail("Reopening the panel repeated AX discovery") }
            await task?.value
            guard let panel, scans == 1, panel.model.items.map(\.name) == apps.map(\.name),
                  zip(panel.model.items, apps).allSatisfy({ $0.icon === $1.icon })
            else { fail("First frame did not contain resolved names and icons in \(layout)") }
            panel.close()
            guard panel.contentView == nil else { fail("Cache kept panel content alive") }
        }
        print("First presentation resolved 10 replicas, second presentation reused all 10")
    }

    static func glyph(_ color: CGColor) -> CGImage {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 36, height: 36, bitsPerComponent: 8,
                                      bytesPerRow: 144, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { fail("Could not create the 18 pt glyph fixture") }
        context.setFillColor(color)
        context.fill(CGRect(x: 8, y: 8, width: 20, height: 20))
        guard let image = context.makeImage() else { fail("Missing glyph bitmap") }
        return image
    }

    static func checkTemplateSnapshot() {
        func center(_ view: some View) -> NSColor {
            guard let rendered = ImageRenderer(content: view).cgImage,
                  let color = NSBitmapImageRep(cgImage: rendered).colorAt(x: rendered.width / 2, y: rendered.height / 2)?
                    .usingColorSpace(.sRGB), color.alphaComponent > 0.8
            else { fail("Missing glyph") }
            return color
        }
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        for (source, template) in [(CGColor.white, true), (CGColor.black, true), (red.cgColor, false)] {
            let raw = glyph(source)
            guard let icon = StatusSnapshots.thumbnail(raw)?.icon() else { fail("Discarded the status glyph") }
            guard icon.isTemplate == template else { fail("Incorrect template classification for \(source)") }
            for scheme in [ColorScheme.light, .dark] {
                let view = PanelIcon(image: icon).foregroundStyle(.primary).environment(\.colorScheme, scheme)
                let color = center(view)
                if template {
                    guard scheme == .light ? color.brightnessComponent < 0.3 : color.brightnessComponent > 0.7
                    else { fail("Template snapshot did not follow \(scheme) appearance") }
                } else {
                    // Compare with the unprocessed artwork under the same display
                    // profile. ImageRenderer can remap even saturated sRGB red.
                    let original = NSImage(cgImage: raw, size: NSSize(width: 18, height: 18))
                    let reference = center(Image(nsImage: original).renderingMode(.original)
                        .environment(\.colorScheme, scheme))
                    guard color.redComponent > 0.8, color.greenComponent < 0.3, color.blueComponent < 0.3,
                          abs(color.redComponent - reference.redComponent) < 0.02,
                          abs(color.greenComponent - reference.greenComponent) < 0.02,
                          abs(color.blueComponent - reference.blueComponent) < 0.02
                    else { fail("Changed \(reference) to \(color) in \(scheme) appearance") }
                }
            }
        }
    }

    static func checkPanelContent() async {
        checkTemplateSnapshot()
        guard PanelPreview(environment: [:]) == nil,
              PanelPreview(environment: ["OBAKE_PREVIEW_PANEL": "invalid"]) == nil
        else { fail("Preview must be opt-in") }
        let visible = NSScreen.screens[0].visibleFrame.insetBy(dx: 8, dy: 8)
        let anchor = CGPoint(x: visible.maxX - 20, y: visible.maxY - 10)
        await checkInitialItems(visible: visible, anchor: anchor)
        for mode in PanelPreview.Mode.allCases {
            guard let preview = PanelPreview(environment: ["OBAKE_PREVIEW_PANEL": mode.rawValue])
            else { fail("No preview for \(mode)") }
            if let pane = mode.settingsPane {
                let content = preview.makeSettings()
                let model = content.model
                guard model.options.layout == mode.settingsLayout, model.pane == pane,
                      model.permissions.isEmpty == model.inline, model.needsAccess == (mode == .permissions),
                      (model.preferences.systemConflict != nil) == (mode == .conflict),
                      model.preferences.updatesIfLoaded == nil, model.preferences.active == nil
                else { fail("Wrong settings preview for \(mode)") }
                if mode == .permissions { await checkSidebar(content) }
                continue
            }
            let sample = preview.makePanel(visible: visible, anchor: anchor)
            checkGlass(sample)
            guard sample.frame.size == sample.model.size, sample.frame.maxY == anchor.y
            else { fail("Preview must have no rectangular padding outside the glass") }
            if mode == .empty || mode == .permission || mode == .unavailable {
                guard sample.model.items.isEmpty, sample.model.accessibility == (mode != .permission),
                      sample.model.unavailable == (mode == .unavailable)
                else { fail("Wrong guidance preview") }
                if mode != .permission {
                    sample.makeKeyAndOrderFront(nil)
                    try? await Task.sleep(for: .milliseconds(200))
                    let expected = String(localized: mode == .empty ? "panel.empty" : "panel.unavailable")
                    guard sample.model.message == expected, expected.split(separator: "\n").count == 2,
                          let message = ControlProbe.rect("panel.message", in: sample),
                          message.height <= 40, message.minX >= 16, sample.frame.width - message.maxX >= 16,
                          let retry = ControlProbe.rect("panel.retry", in: sample),
                          let restore = ControlProbe.rect("panel.restore", in: sample),
                          let primary = ControlProbe.rect("panel.primary", in: sample),
                          primary == (mode == .empty ? restore : retry),
                          (mode == .empty ? retry.maxX < restore.minX : restore.maxX < retry.minX)
                    else { fail("Expected two balanced lines and the recommended action last for \(mode)") }
                    var retries = 0
                    var restores = 0
                    sample.onRetry = { retries += 1 }
                    sample.onRestore = { restores += 1 }
                    await click("panel.retry", in: sample)
                    guard retries == 1, restores == 0 else { fail("Retry triggered the wrong action") }
                    await click("panel.restore", in: sample)
                    guard retries == 1, restores == 1 else { fail("Show All triggered the wrong action") }
                }
            } else {
                guard sample.model.items.count == 10, Set(sample.model.items.map(\.name)).count == 10,
                      sample.model.items.allSatisfy({ $0.icon.isValid }), sample.model.hasFilter == (mode == .filter)
                else { fail("Expected 10 sample apps in \(mode)") }
            }
            sample.close()
        }

        let items = (1...17).map { StatusWindow(id: UInt32($0), pid: getpid(), frame: .zero, onScreen: false) }
        var options = ExpansionPreferences()
        options.showFilter = true
        options.closeOnBlur = false
        for layout in [ExpansionLayout.bar, .list] {
            options.layout = layout
            let denied = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                        accessibility: false)
            denied.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .milliseconds(200))
            checkGlass(denied)
            guard denied.model.items.isEmpty, !denied.model.hasFilter,
                  denied.model.message == String(localized: "layout.axMissing"),
                  denied.model.settingsTitle == String(localized: "login.systemSettings"),
                  ControlProbe.rect("panel.retry", in: denied) == nil,
                  denied.frame.height <= 110, denied.frame.width <= 400
            else { fail("Missing compact guidance for denied \(layout)") }
            var openedSettings = false
            var restored = false
            denied.onSettings = { openedSettings = true }
            denied.onRestore = { restored = true }
            await click("panel.settings", in: denied)
            guard openedSettings && !restored else { fail("System Settings click did not request access") }
            await click("panel.restore", in: denied)
            guard restored else { fail("Show All click did not restore the divider") }
            denied.close()
        }
        options.layout = .bar
        let bar = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                 accessibility: true)
        checkGlass(bar)
        guard bar.frame.height == 44, bar.frame.width == 12 + 17 * 32 + 16 * 2,
              !bar.model.hasFilter, bar.model.items.count == 17, bar.model.options.showTooltips
        else { fail("Floating bar must fit every icon with equal end insets") }
        bar.close()

        options.layout = .list
        let filtered = ExpansionPanel(options: options, windows: items, visible: visible, anchor: anchor,
                                      accessibility: true)
        checkGlass(filtered)
        let full = filtered.frame
        guard filtered.model.hasFilter, full.height == 354, full.maxY == anchor.y,
              PanelPlacement.innerRadius == 12, filtered.model.selection.matches.count == 17
        else { fail("Expected ten visible rows") }
        filtered.model.query = "NO MATCH"
        guard filtered.frame.height == 84, filtered.frame.maxY == full.maxY,
              filtered.model.selection.matches.isEmpty
        else { fail("Empty result did not shrink to one row at the same anchor") }
        filtered.model.query = ""
        guard filtered.frame == full else { fail("Clearing did not restore the full list") }
        filtered.close()
    }

    // AppKit and Quartz can lag each other when the runner is busy. Require
    // two matching observations instead of guessing when layout has settled.
    static func settledFixture(_ read: () -> StatusWindow?) async -> StatusWindow? {
        var previous: StatusWindow?
        let deadline = ContinuousClock.now + .seconds(2)
        repeat {
            try? await Task.sleep(for: .milliseconds(50))
            let current = read()
            if let current, current == previous { return current }
            previous = current
        } while ContinuousClock.now < deadline
        return nil
    }

    static func checkRefold(_ controller: AppController, fixture: StatusWindow) async {
        let original = controller.panelSnapshot
        let snapshotter = controller.snapshotter
        defer {
            controller.restore()
            controller.panelSnapshot = original
            controller.snapshotter = snapshotter
        }
        controller.restore()
        guard let restored = await settledFixture({
            guard let live = fixture.current, live.matches(fixture.frame) else { return nil }
            return live
        }) else { fail("Fixture did not return to normal width at \(fixture.frame)") }
        guard let snapshot = StatusSnapshots.thumbnail(glyph(.black)) else { fail("Missing refold fixture") }
        controller.panelSnapshot = {
            guard let live = fixture.current else { return [] }
            return [StatusWindow(id: live.id, pid: .max, frame: live.frame,
                                 onScreen: live.onScreen, ownerName: "Fixture")]
        }
        controller.snapshotter = StatusSnapshots(permitted: { true }, capture: { targets, output in
            for target in targets where target.onScreen { output.yield((target.id, snapshot)) }
        })
        controller.toggle()
        let deadline = Date(timeIntervalSinceNow: 2)
        while controller.panel == nil && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard let panel = controller.panel, controller.session.divider == .wide,
              let icon = panel.model.snapshots[fixture.id], panel.model.icon(0).image === icon
        else {
            fail("Missing refold snapshot at \(restored.frame), visible \(restored.onScreen), divider \(controller.session.divider), rows \(controller.panel?.model.items.count ?? 0)")
        }
        controller.restore()
        guard controller.panelItems == nil, panel.model.snapshots.isEmpty, controller.session.divider == .normal
        else { fail("Normal width retained a status snapshot") }
        print("Re-fold captured the visible fixture and restore discarded it")
    }

    static func checkLaunchOpen(_ controller: AppController, fixture: StatusWindow) async {
        let original = controller.panelSnapshot
        defer { controller.panelSnapshot = original }
        controller.restore()
        var reads = 0
        controller.panelSnapshot = {
            reads += 1
            guard controller.session.divider == .wide else { fail("First open bypassed launch recording") }
            guard let live = fixture.current else { return [] }
            // Use the real moving status item with a stand-in external owner.
            return [StatusWindow(id: live.id, pid: .max, frame: live.frame,
                                 onScreen: live.onScreen, ownerName: "Fixture")]
        }
        controller.scheduleInitialFold()
        controller.toggle()
        guard controller.session.divider == .normal, controller.panel == nil, reads == 0
        else { fail("First toggle interrupted the normal-width measurement") }
        let deadline = Date(timeIntervalSinceNow: 2)
        while controller.panel == nil && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard let panel = controller.panel, panel.model.items.map(\.window.id) == [fixture.id],
              panel.model.items.first?.name == "Fixture", (1...3).contains(reads)
        else { fail("First toggle did not open the restored fixture") }
        controller.toggle()
        print("First toggle waited for the launch fold and displayed the fixture")
    }

    static func checkPanelRetry(_ controller: AppController) async {
        let original = controller.panelSnapshot
        defer { controller.panelSnapshot = original }
        var reads = 0
        controller.panelSnapshot = { reads += 1; return [] }
        controller.toggle()
        guard reads == 1, controller.panel == nil else { fail("Flashed empty guidance before retry") }
        controller.toggle()
        try? await Task.sleep(for: .milliseconds(320))
        guard reads == 1, controller.panel == nil else { fail("A cancelled retry reopened the panel") }
        controller.toggle()
        let deadline = Date(timeIntervalSinceNow: 2)
        while controller.panel == nil && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard let failed = controller.panel, failed.model.unavailable, reads == 4
        else { fail("A failed read needs bounded retries and temporary guidance") }
        // Authorization can change while the guidance is visible.
        controller.panelSnapshot = { reads += 1; return nil }
        try? await Task.sleep(for: .milliseconds(200))
        await click("panel.retry", in: failed)
        guard let next = controller.panel, next !== failed, !next.model.accessibility, reads == 5,
              failed.contentView == nil, failed.onRetry == nil else { fail("Retry did not replace the panel once") }
        controller.toggle()
    }

    static func checkLayouts(_ controller: AppController, _ content: SettingsViewController) async {
        guard let settings = content.view.window else { fail("Missing settings window") }
        let frame = settings.frame
        func select(_ layout: ExpansionLayout) async {
            settings.makeKeyAndOrderFront(nil)
            await click("layout." + layout.rawValue, in: settings)
            guard content.model.options.layout == layout,
                  content.model.permissions.isEmpty == (layout == .inline),
                  (ControlProbe.rect("layout.close", in: settings) != nil) == (layout != .inline),
                  (ControlProbe.rect("layout.tooltips", in: settings) != nil) == (layout == .bar),
                  (ControlProbe.rect("layout.filter", in: settings) != nil) == (layout == .list),
                  (ControlProbe.rect("layout.permissions", in: settings) != nil) == (layout != .inline),
                  settings.frame == frame
            else { fail("Incorrect controls or window size for \(layout) at \(settings.frame)") }
        }
        await checkPanelContent()
        guard content.model.inline, content.model.permissions.isEmpty,
              frame.width == AppWindow.settingsSize.width, frame.height <= AppWindow.settingsSize.height
        else { fail("Expected Inline and stable settings size at \(frame)") }
        guard let notch = ControlProbe.rect("diagram.notch.inline", in: settings),
              let icons = ControlProbe.rect("diagram.inlineIcons", in: settings),
              !notch.isEmpty, !icons.isEmpty else { fail("Missing inline menu bar diagram") }
        // The nominal 2.5 pt gap can round to 2 pt on a non-Retina display.
        let gap = icons.minX - notch.maxX
        guard gap >= 2 else { fail("Inline symbols too close to the notch: \(gap) pt") }
        print("Inline symbol frame clears the notch by \(gap) pt")
        controller.toggle()
        guard controller.panel == nil, controller.session.divider == .wide else { fail("Inline regression") }
        controller.toggle()
        // A real NSStatusItem provides a macOS 26 fixture without screen or AX access.
        let existing = Set(StatusWindow.read().map(\.id))
        let fixture = NSStatusBar.system.statusItem(withLength: 24)
        fixture.button?.title = "T"
        func fixtureRect() -> CGRect {
            guard let frame = fixture.button?.window?.frame else { return .zero }
            return CGRect(x: frame.minX, y: NSScreen.screens[0].frame.maxY - frame.maxY,
                          width: frame.width, height: frame.height)
        }
        guard let original = await settledFixture({
            let rect = fixtureRect()
            return StatusWindow.read().first { !existing.contains($0.id) && $0.matches(rect) }
        }), let window = fixture.button?.window else {
            let frames = StatusWindow.read().filter { !existing.contains($0.id) }.map(\.frame)
            fail("Cannot match the AppKit fixture \(fixtureRect()) to a new Quartz frame in \(frames)")
        }
        if NSRunningApplication(processIdentifier: original.pid)?.bundleIdentifier?.lowercased() == "com.apple.controlcenter" {
            let unknown = PanelItem(window: original, position: 2)
            guard unknown.name == formatted("panel.unknown", 2), unknown.icon.isValid
            else { fail("Unidentified item was presented as Control Center") }
        }
        var resolved = original
        resolved.sourcePID = getpid()
        let owner = PanelItem(window: resolved, position: 2)
        guard owner.name == NSRunningApplication.current.localizedName, owner.icon.isValid
        else { fail("Missing resolved app name or icon before screen capture") }
        await select(.bar)
        guard let folded = await settledFixture({
            let matches = StatusWindow.read().filter { $0.id == original.id }
            guard matches.count == 1, let live = matches.first, live.pid == original.pid,
                  live.matches(fixtureRect()), !live.onScreen else { return nil }
            return live
        }) else { fail("Lost the fixture after moving it off screen") }
        if original.pid != getpid(), !controller.hiddenWindows().contains(folded) {
            fail("The panel did not discover the folded replica")
        }
        print("Matched the status fixture before and after folding")
        // Frame coordinates are global, while the two help actions live in panel coordinates.
        let help = ExpansionPanel(options: controller.preferences.expansion, windows: [],
                                  visible: CGRect(x: 0, y: 0, width: 1400, height: 900),
                                  anchor: CGPoint(x: 1300, y: 850), accessibility: true)
        checkGlass(help)
        guard help.model.settingsTitle == String(localized: "menu.settings"),
              help.model.message == String(localized: "panel.empty")
        else { fail("Missing empty-state actions") }
        help.close()
        guard controller.preferences.expansion.layout == .bar,
              controller.session.divider == .wide else { fail("Floating bar did not fold") }
        await checkRefold(controller, fixture: original)
        await checkLaunchOpen(controller, fixture: original)
        await checkPanelRetry(controller)
        controller.toggle()
        if controller.panel == nil { try? await Task.sleep(for: .milliseconds(350)) }
        guard let panel = controller.panel, panel.isVisible, !panel.model.hasFilter
        else { fail("Missing floating bar") }
        checkGlass(panel)
        controller.toggle()
        guard controller.panel == nil, !panel.isVisible, panel.model.panel == nil,
              panel.contentView == nil, controller.session.divider == .wide
        else { fail("Panel toggle did not release content and preserve folded state") }
        await select(.list)
        guard controller.preferences.expansion.layout == .list, !controller.preferences.expansion.showFilter
        else { fail("Missing vertical list default") }
        var options = controller.preferences.expansion
        options.showFilter = true
        options.closeOnBlur = false
        let items = [1, 2].map { StatusWindow(id: UInt32($0), pid: getpid(), frame: .zero, onScreen: false) }
        let test = ExpansionPanel(options: options, windows: items, visible: NSScreen.screens[0].visibleFrame,
                                  anchor: window.frame.origin, accessibility: true)
        var choice: CGWindowID?
        test.onChoose = { choice = $0.id }
        test.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .milliseconds(300))
        guard test.model.hasFilter, let search = ControlProbe.rect("panel.filter", in: test),
              let symbol = ControlProbe.rect("panel.magnifier", in: test)
        else { fail("Missing magnifier or search control") }
        guard let editor = test.firstResponder as? NSTextView else {
            func describe(_ view: NSView) {
                print(type(of: view), view.frame, view.acceptsFirstResponder)
                view.subviews.forEach(describe)
            }
            describe(test.contentView!)
            fail("Missing focused SwiftUI text field (\(String(describing: test.firstResponder)), key \(test.isKeyWindow))")
        }
        send(125, to: test)
        send(36, to: test)
        guard choice == 2 else { fail("Down/Return chose wrong item") }
        send(126, to: test)
        send(36, to: test)
        guard choice == 1 else { fail("Up/Return chose wrong item") }
        let top = test.frame.maxY
        let searchTop = test.frame.minY + search.maxY
        guard search.minX >= symbol.maxX + 5, search.width > 120,
              ControlProbe.rect("panel.clear", in: test) == nil
        else { fail("Search text must start after the magnifier, with no clear button yet") }
        let insertion = NSRange(location: NSNotFound, length: 0)
        editor.insertText("NO MATCH", replacementRange: insertion)
        editor.setMarkedText("あ", selectedRange: NSRange(location: 1, length: 0), replacementRange: insertion)
        let deadline = Date(timeIntervalSinceNow: 2)
        while test.frame.height != 84, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard test.frame.height == 84, test.frame.maxY == top,
              let after = ControlProbe.rect("panel.filter", in: test),
              abs(test.frame.minY + after.maxY - searchTop) <= 1
        else { fail("Typing did not resize below the search field (\(test.frame), \(search), \(test.model.query))") }
        guard editor.hasMarkedText(), test.firstResponder === editor
        else { fail("Filtering lost the field editor or its marked text") }
        send(53, to: test, characters: "\u{1b}")
        guard test.isVisible else { fail("Escape closed the panel during composition") }
        editor.unmarkText()
        choice = nil
        send(36, to: test)
        guard choice == nil else { fail("Empty filter activated an item") }
        await click("panel.clear", in: test)
        guard test.model.query.isEmpty, test.frame.height == 114, test.frame.maxY == top
        else { fail("Clear did not restore the filtered panel") }
        send(53, to: test)
        guard !test.isVisible else { fail("Escape failed to close panel") }
        settings.makeKeyAndOrderFront(nil)
        await click("layout.permissions", in: settings)
        guard controller.session.pane == .permissions, controller.session.divider == .wide
        else { fail("Permission summary did not navigate or changed the divider") }
        await click("sidebar.arrange", in: settings)
        guard controller.session.divider == .normal else { fail("Arrangement did not restore") }
        await click("guide.try", in: settings)
        guard controller.session.divider == .wide, controller.panel == nil else { fail("Trial opened the panel") }
        await click("sidebar.expansion", in: settings)
        guard controller.session.divider == .normal else { fail("Leaving the trial did not restore") }
        await select(.inline)
        guard controller.preferences.expansion.layout == .inline, controller.session.divider == .normal
        else { fail("Did not restore Inline") }
        NSStatusBar.system.removeStatusItem(fixture)
    }

    static func checkSelectionWarnings() {
        // Simulate a startup collision without taking over another app's keys.
        let preferences = Preferences()
        preferences.resetSelection()
        let busy = HotKeys.Failure(status: OSStatus(eventHotKeyExistsErr))
        preferences.recordRegistrationFailure(busy, for: Shortcut())
        guard let suggestion = preferences.suggestion, preferences.active == nil,
              preferences.shortcutError == formatted("shortcut.busy", Shortcut().label)
        else { fail("Missing warning for the unregistered shortcut") }
        preferences.updateSystemShortcuts([suggestion])
        preferences.select(suggestion)
        guard preferences.active == nil, preferences.canApply, preferences.shortcutError == nil,
              preferences.systemConflict == suggestion
        else { fail("Selecting a suggestion did not switch warnings before Apply") }
        preferences.resetSelection()
        guard preferences.shortcutError != nil, preferences.systemConflict == nil
        else { fail("Reset did not restore the warning for the failed shortcut") }
        preferences.modifiers = .controlCommand
        guard preferences.shortcutError == nil else { fail("Old warning after editing modifiers") }
    }

    static func checkLiveShortcutRefresh(_ controller: AppController, _ window: NSWindow) async {
        let preferences = controller.preferences
        // Leave the real system settings untouched. Seed a stale snapshot twice
        // so one refresh on opening or activating the window cannot pass.
        for _ in 0..<2 {
            guard let actual = HotKeys.systemShortcuts(), let selection = preferences.selection else {
                fail("Cannot inspect system shortcuts")
            }
            var stale = actual
            stale.formSymmetricDifference([selection])
            preferences.updateSystemShortcuts(stale)
            let deadline = Date(timeIntervalSinceNow: 6)
            while preferences.systemShortcuts != actual, Date() < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard NSApp.isActive, window.isKeyWindow, controller.session.pane == .shortcut,
                  preferences.systemShortcuts == actual,
                  (preferences.systemConflict != nil) == actual.contains(selection)
            else { fail("System warning did not refresh while Settings stayed in front") }
        }
    }

    static func checkApply(_ preferences: Preferences) {
        preferences.resetSelection()
        preferences.apply()
        guard preferences.active == Shortcut(), !preferences.canApply else { fail("Default still pending") }
        guard let system = preferences.systemShortcuts else { fail("Cannot read system shortcuts") }
        if let suggestion = preferences.suggestion {
            preferences.select(suggestion)
            guard preferences.active == Shortcut(), preferences.selection == suggestion,
                  preferences.canApply, !system.contains(suggestion)
            else { fail("Suggestion changed the registration or picked a system shortcut") }
        }
        preferences.letter = "K"
        guard preferences.canApply else { fail("Edited shortcut did not enable Apply") }
        preferences.apply()
        guard preferences.active?.letter == "K", !preferences.canApply else { fail("Edit still pending") }
        preferences.resetSelection()
        guard preferences.canApply else { fail("Reset did not enable Apply") }
        preferences.apply()
        guard preferences.active == Shortcut(), !preferences.canApply else { fail("Reset still pending") }
    }

    static func frontWindow(_ title: String.LocalizationValue, _ controller: AppController) async -> NSWindow {
        let deadline = Date(timeIntervalSinceNow: 5)
        repeat {
            try? await Task.sleep(for: .milliseconds(25))
            if NSApp.isActive, let window = NSApp.keyWindow,
               window.isVisible, window.isKeyWindow, window.delegate === controller,
               window.title == String(localized: title) {
                checkTitle(window, title)
                return window
            }
        } while Date() < deadline
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        let visible = NSApp.windows.filter { $0.isVisible && $0.delegate === controller }
        fail("Expected \(String(localized: title)). Visible \(visible.map(\.title)), active \(NSApp.isActive), frontmost \(front)")
    }

    static func checkTitle(_ window: NSWindow, _ title: String.LocalizationValue) {
        let expected = String(localized: title)
        guard window.title == expected else { fail("Expected \(expected), got \(window.title)") }
    }

    static func fail(_ reason: String) -> Never {
        print(reason)
        exit(1)
    }
}

import AppKit
import ApplicationServices
import ScreenCaptureKit

enum PanelPermission: CaseIterable {
    case accessibility, recording

    var granted: Bool {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .recording: CGPreflightScreenCaptureAccess()
        }
    }

    @MainActor func openSettings() {
        let pane: String
        switch self {
        case .accessibility:
            // Register obake with TCC only in response to this explicit action.
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            pane = "Accessibility"
        case .recording:
            _ = CGRequestScreenCaptureAccess()
            pane = "ScreenCapture"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// One Window Server snapshot, in Quartz coordinates (including negative origins).
/// Never persist an ID or infer identity from an application's display name.
struct StatusWindow: Equatable, Sendable {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
    let onScreen: Bool

    static func read() -> [Self] {
        guard let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        let level = Int(CGWindowLevelForKey(.statusWindow))
        return windows.compactMap { window in
            guard window[kCGWindowLayer as String] as? Int == level,
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  !frame.isEmpty else { return nil }
            return Self(id: id, pid: pid, frame: frame,
                        onScreen: window[kCGWindowIsOnscreen as String] as? Bool == true)
        }
    }

    /// A status item can already be ordered out at normal width. Keep its
    /// original geometry as evidence, never as a display assignment by itself.
    struct Fold: Sendable {
        let originalWidth: CGFloat
        private let originals: [CGWindowID: StatusWindow]

        init(originalWidth: CGFloat, windows: [StatusWindow]) {
            self.originalWidth = originalWidth
            originals = Dictionary(windows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }

        func contains(_ item: StatusWindow, divider: CGRect, display: CGRect) -> Bool {
            let shift = divider.width - originalWidth
            guard originalWidth > 0, shift > 0,
                  item.frame.maxX <= divider.minX + 1 else { return false }
            let slot = item.frame.offsetBy(dx: shift, dy: 0)
            guard slot.minX >= display.minX, slot.maxX <= display.maxX else { return false }
            // New replicas have only the reconstructed slot. For known ones,
            // require the same owner and actual displacement by the measured
            // growth. A stationary replica can be parked on the screen to the left.
            guard let original = originals[item.id] else { return true }
            return shift > 3 && !original.onScreen && original.pid == item.pid
                && original.frame.minX >= display.minX && original.frame.maxX <= display.maxX
                && original.frame.maxX <= divider.maxX - originalWidth + 1
                && abs(original.frame.midY - divider.midY) <= 3
                && abs(original.frame.height - divider.height) <= 6
                && abs(original.frame.minX - slot.minX) <= 3
                && abs(original.frame.maxX - slot.maxX) <= 3
                && abs(original.frame.midY - slot.midY) <= 3
        }

        func hasUnassignedItem(leftOf divider: CGRect, display: CGRect) -> Bool {
            originals.values.contains {
                !$0.onScreen && $0.frame.maxX <= divider.maxX - originalWidth + 1
                    && display.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
                    && abs($0.frame.midY - divider.midY) <= 3
            }
        }
    }

    /// An empty result is credible only if Quartz still shows this menu bar,
    /// the divider is in place, and we haven't lost a previously observed item.
    /// Compare the normal-width rectangle across reads, including across a fold.
    static func emptyDivider(in windows: [Self], divider: CGRect, display: CGRect,
                             beforeFolding: [Self], fold: Fold?) -> CGRect? {
        guard beforeFolding.isEmpty, display.contains(CGPoint(x: divider.maxX - 1, y: divider.midY)),
              windows.contains(where: {
                  $0.onScreen && abs($0.frame.midY - divider.midY) <= 3
                      && $0.frame.minX >= divider.maxX - 1 && $0.frame.maxX <= display.maxX
              }) else { return nil }
        let normal = fold ?? Fold(originalWidth: divider.width, windows: windows)
        guard fold == nil || divider.width > normal.originalWidth,
              !normal.hasUnassignedItem(leftOf: divider, display: display) else { return nil }
        return CGRect(x: divider.maxX - normal.originalWidth, y: divider.minY,
                      width: normal.originalWidth, height: divider.height)
    }

    static func hidden(in windows: [Self], divider: CGRect, display: CGRect,
                       beforeFolding: [Self], multipleDisplays: Bool = false,
                       fold: Fold? = nil, ownPID: pid_t = getpid()) -> [Self] {
        windows.filter { item in
            guard item.pid != ownPID, abs(item.frame.midY - divider.midY) <= 3,
                  abs(item.frame.height - divider.height) <= 6,
                  item.frame.maxX <= divider.maxX, item.frame.width < display.width else { return false }
            if !item.onScreen {
                // A replica parked at negative x can lie inside the display to
                // the left. Never reassign a known replica to a different screen.
                if beforeFolding.contains(where: { $0.id == item.id && $0.pid == item.pid }) { return true }
                if multipleDisplays {
                    return fold?.contains(item, divider: divider, display: display) == true
                }
                return item.frame.maxX <= divider.minX + 1
            }
            return item.frame.maxX <= divider.minX + 1
                && display.contains(CGPoint(x: item.frame.midX, y: item.frame.midY))
        }.sorted { $0.frame.minX < $1.frame.minX }
    }

    var current: Self? {
        Self.read().first { $0.id == id && $0.pid == pid }
    }

    // macOS 26 can host many apps' status windows in one process. Keep the
    // server PID for CG/ScreenCaptureKit and resolve the app PID independently.
    var sourcePID: pid_t?

    func matches(_ rect: CGRect) -> Bool {
        // The replica can have a two-point inset relative to the AX frame.
        !rect.isEmpty && abs(frame.midX - rect.midX) <= 3 && abs(frame.midY - rect.midY) <= 3
            && rect.width <= frame.width + 8 && rect.height <= frame.height + 8
    }

    private static func extras(in pid: pid_t) -> [(AXUIElement, CGRect)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        guard let extras = attribute(app, kAXExtrasMenuBarAttribute),
              CFGetTypeID(extras) == AXUIElementGetTypeID() else { return [] }
        let bar = extras as! AXUIElement
        AXUIElementSetMessagingTimeout(bar, 0.12)
        guard let children = attribute(bar, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return children.compactMap { element in
            guard !Task.isCancelled else { return nil }
            AXUIElementSetMessagingTimeout(element, 0.12)
            var point = CGPoint.zero
            var size = CGSize.zero
            guard let position = attribute(element, kAXPositionAttribute),
                  let dimensions = attribute(element, kAXSizeAttribute),
                  CFGetTypeID(position) == AXValueGetTypeID(),
                  CFGetTypeID(dimensions) == AXValueGetTypeID(),
                  AXValueGetValue(position as! AXValue, .cgPoint, &point),
                  AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { return nil }
            return (element, CGRect(origin: point, size: size))
        }
    }

    static func resolve(_ targets: [Self], applications: [pid_t]) async -> [CGWindowID: pid_t] {
        guard AXIsProcessTrusted(), !Task.isCancelled else { return [:] }
        // The divider can have moved since the user opened the panel.
        let live = read().filter { window in
            targets.contains { $0.id == window.id && $0.pid == window.pid }
        }
        guard !live.isEmpty else { return [:] }
        // Bound concurrent IPC. Pass only values back to the panel, never AX objects.
        return await withTaskGroup(of: [(CGWindowID, pid_t)].self) { group in
            for offset in 0..<4 {
                group.addTask {
                    var pairs: [(CGWindowID, pid_t)] = []
                    for index in stride(from: offset, to: applications.count, by: 4) {
                        guard !Task.isCancelled else { break }
                        let pid = applications[index]
                        for (_, frame) in extras(in: pid) {
                            let windows = live.filter { $0.matches(frame) }
                            if windows.count == 1, let window = windows.first, pid != window.pid {
                                pairs.append((window.id, pid))
                            }
                        }
                    }
                    return pairs
                }
            }
            var owners: [CGWindowID: Set<pid_t>] = [:]
            for await pairs in group {
                for (id, pid) in pairs { owners[id, default: []].insert(pid) }
            }
            return owners.compactMapValues { $0.count == 1 ? $0.first : nil }
        }
    }

    enum Activation { case sent, unsupported, uncertain, unavailable }

    // AX IPC can block when a target enters its menu tracking loop. Run it away
    // from AppKit and never double-click on a timeout (the press may have landed).
    nonisolated func press() async -> Activation {
        guard !Task.isCancelled, AXIsProcessTrusted(), let current else { return .unavailable }
        let matches = Self.extras(in: sourcePID ?? pid).filter { current.matches($0.1) }
        guard matches.count == 1, let item = matches.first?.0 else { return .unsupported }
        guard !Task.isCancelled, self.current?.frame == current.frame else { return .unavailable }
        AXUIElementSetMessagingTimeout(item, 0.6)
        var result = AXUIElementPerformAction(item, kAXPressAction as CFString)
        if result == .actionUnsupported, !Task.isCancelled {
            result = AXUIElementPerformAction(item, kAXShowMenuAction as CFString)
        }
        switch result {
        case .success: return .sent
        case .cannotComplete: return .uncertain
        case .actionUnsupported, .notImplemented: return .unsupported
        default: return .unavailable
        }
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    /// Last resort after a temporary reveal. Never post a global click, or send
    /// one at an off-screen, stale or ambiguous coordinate.
    func clickIfVisible(on display: CGRect) -> Bool {
        guard AXIsProcessTrusted(), CGPreflightPostEventAccess(), let current, current.onScreen else {
            return false
        }
        let point = CGPoint(x: current.frame.midX, y: current.frame.midY)
        guard display.contains(point),
              let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                                 mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp,
                               mouseCursorPosition: point, mouseButton: .left) else { return false }
        for event in [down, up] {
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(id))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(id))
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.postToPid(pid)
        }
        return true
    }
}

struct PanelItem {
    let window: StatusWindow
    let name: String
    let icon: NSImage

    init(window: StatusWindow, name: String, icon: NSImage) {
        self.window = window
        self.name = name
        self.icon = icon
    }

    @MainActor init(window: StatusWindow, position: Int) {
        self.window = window
        let app = NSRunningApplication(processIdentifier: window.sourcePID ?? window.pid)
        let unresolved = window.sourcePID == nil && app?.bundleIdentifier?.lowercased() == "com.apple.controlcenter"
        let image: NSImage?
        if !unresolved, let owner = app?.localizedName ?? app?.bundleIdentifier {
            name = owner
            image = app?.icon
        } else {
            // Keep unidentified items distinct while AX resolves and if it fails.
            name = formatted("panel.unknown", position)
            image = NSImage(systemSymbolName: "\(position).circle", accessibilityDescription: name)
        }
        let fallback = image ?? NSImage(systemSymbolName: "app", accessibilityDescription: name)
        icon = fallback?.copy() as? NSImage ?? NSApp.applicationIconImage
        icon.size = NSSize(width: 18, height: 18)
    }
}

/// The only capture path. No stream, display capture, disk cache or refresh timer.
/// Use a window-specific filter even for items pushed outside the display.
enum StatusSnapshots {
    static func load(_ targets: [StatusWindow], deliver: @MainActor (CGWindowID, CGImage) -> Void) async {
        guard !targets.isEmpty, !Task.isCancelled, PanelPermission.recording.granted,
              let content = try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: false
              ) else { return }
        for target in targets {
            guard !Task.isCancelled else { return }
            guard let window = content.windows.first(where: {
                $0.windowID == target.id && $0.owningApplication?.processID == target.pid
            }) else { continue }
            let config = SCStreamConfiguration()
            config.width = min(256, max(1, Int(window.frame.width * 2)))
            config.height = min(80, max(1, Int(window.frame.height * 2)))
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
                  !Task.isCancelled, hasContent(image) else { continue }
            await deliver(target.id, image)
        }
    }

    // Reject fully transparent and solid placeholder images returned for hidden windows.
    static func hasContent(_ image: CGImage) -> Bool {
        guard let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8,
                                      bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt32.self) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        return (1..<256).contains { pixels[$0] != pixels[0] }
    }
}

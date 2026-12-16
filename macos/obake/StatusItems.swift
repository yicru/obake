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

    static func hidden(in windows: [Self], divider: CGRect, display: CGRect,
                       beforeFolding: [Self], ownPID: pid_t = getpid()) -> [Self] {
        windows.filter { item in
            guard item.pid != ownPID, abs(item.frame.midY - divider.midY) <= 3,
                  abs(item.frame.height - divider.height) <= 6,
                  item.frame.maxX <= divider.maxX, item.frame.width < display.width else { return false }
            // Window Server may retain the last on-screen frame for an ordered-out
            // status item. Only accept that frame for a previously identified ID.
            if !item.onScreen && beforeFolding.contains(where: { $0.id == item.id && $0.pid == item.pid }) {
                return true
            }
            guard item.frame.maxX <= divider.minX + 1 else { return false }
            return !item.onScreen || display.contains(CGPoint(x: item.frame.midX, y: item.frame.midY))
        }.sorted { $0.frame.minX < $1.frame.minX }
    }

    var current: Self? {
        Self.read().first { $0.id == id && $0.pid == pid }
    }

    enum Activation { case sent, unsupported, uncertain, unavailable }

    // AX IPC can block when a target enters its menu tracking loop. Run it away
    // from AppKit and never double-click on a timeout (the press may have landed).
    nonisolated func press() async -> Activation {
        guard !Task.isCancelled, AXIsProcessTrusted(), let current else { return .unavailable }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        guard let extras = Self.attribute(app, kAXExtrasMenuBarAttribute),
              CFGetTypeID(extras) == AXUIElementGetTypeID() else { return .unsupported }
        let bar = extras as! AXUIElement
        AXUIElementSetMessagingTimeout(bar, 0.4)
        guard let children = Self.attribute(bar, kAXChildrenAttribute) as? [AXUIElement] else {
            return .unsupported
        }
        let matches = children.filter { element in
            guard !Task.isCancelled else { return false }
            AXUIElementSetMessagingTimeout(element, 0.4)
            var point = CGPoint.zero
            var size = CGSize.zero
            guard let position = Self.attribute(element, kAXPositionAttribute),
                  let dimensions = Self.attribute(element, kAXSizeAttribute),
                  CFGetTypeID(position) == AXValueGetTypeID(),
                  CFGetTypeID(dimensions) == AXValueGetTypeID(),
                  AXValueGetValue(position as! AXValue, .cgPoint, &point),
                  AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { return false }
            let rect = CGRect(origin: point, size: size)
            return rect.contains(CGPoint(x: current.frame.midX, y: current.frame.midY))
                && current.frame.contains(CGPoint(x: rect.midX, y: rect.midY))
        }
        guard matches.count == 1, let item = matches.first else { return .unsupported }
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

    @MainActor init(window: StatusWindow) {
        self.window = window
        let app = NSRunningApplication(processIdentifier: window.pid)
        name = app?.localizedName ?? app?.bundleIdentifier ?? String(localized: "panel.unknown")
        let fallback = app?.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: name)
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

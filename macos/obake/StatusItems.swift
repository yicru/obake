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
    var ownerName: String?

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
                        onScreen: window[kCGWindowIsOnscreen as String] as? Bool == true,
                        ownerName: window[kCGWindowOwnerName as String] as? String)
        }
    }

    /// An autosaved status item can have a plausible temporary frame before
    /// AppKit restores its position. Quartz can still be one layout behind.
    struct Startup {
        private var previous: CGRect?

        mutating func snapshot(at divider: CGRect?, read: () -> [StatusWindow]) -> [StatusWindow]? {
            defer { previous = divider }
            guard let divider, divider == previous else { return nil }
            let windows = read()
            return windows.contains { $0.matches(divider) } ? windows : nil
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
            // A late restore can also displace a previously visible icon
            // that missed the per-display list. Require the same proof.
            return shift > 3 && original.pid == item.pid
                && original.frame.minX >= display.minX && original.frame.maxX <= display.maxX
                && original.frame.maxX <= divider.maxX - originalWidth + 1
                && abs(original.frame.midY - divider.midY) <= 3
                && abs(original.frame.height - divider.height) <= 6
                && abs(original.frame.minX - slot.minX) <= 3
                && abs(original.frame.maxX - slot.maxX) <= 3
                && abs(original.frame.midY - slot.midY) <= 3
        }

        func hasUnassignedItem(leftOf divider: CGRect, display: CGRect) -> Bool {
            originals.values.contains { item in
                guard item.frame.maxX <= divider.maxX - originalWidth + 1,
                      display.contains(CGPoint(x: item.frame.midX, y: item.frame.midY)),
                      abs(item.frame.midY - divider.midY) <= 3 else { return false }
                // Recheck even visible candidates against the restored edge.
                return !item.onScreen || (item.pid != getpid() && item.frame.width < display.width
                    && abs(item.frame.height - divider.height) <= 6)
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

    private static func extras(in pid: pid_t, discoveryTimeout: Float? = nil) -> [(AXUIElement, CGRect)] {
        let timeout = discoveryTimeout ?? 0.12
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        guard let extras = attribute(app, kAXExtrasMenuBarAttribute),
              CFGetTypeID(extras) == AXUIElementGetTypeID() else { return [] }
        let bar = extras as! AXUIElement
        AXUIElementSetMessagingTimeout(bar, timeout)
        guard let children = attribute(bar, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        return children.compactMap { element in
            guard !Task.isCancelled else { return nil }
            AXUIElementSetMessagingTimeout(element, timeout)
            // One IPC for both attributes on discovery. Keep the original
            // reads for activation and clients without batch support.
            if discoveryTimeout != nil {
                var values: CFArray?
                let attributes = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
                let status = AXUIElementCopyMultipleAttributeValues(element, attributes, [], &values)
                if status == .cannotComplete { return nil }
                if status == .success, let pair = values as? [AnyObject], pair.count == 2,
                   let frame = rect(position: pair[0], dimensions: pair[1]) {
                    return (element, frame)
                }
            }
            guard let position = attribute(element, kAXPositionAttribute),
                  let dimensions = attribute(element, kAXSizeAttribute),
                  let frame = rect(position: position, dimensions: dimensions) else { return nil }
            return (element, frame)
        }
    }

    private static func rect(position: CFTypeRef, dimensions: CFTypeRef) -> CGRect? {
        var point = CGPoint.zero
        var size = CGSize.zero
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(dimensions) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(dimensions as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    @MainActor static func discover(_ targets: [Self]) async -> [CGWindowID: pid_t] {
        guard AXIsProcessTrusted(), !Task.isCancelled else { return [:] }
        let applications = NSWorkspace.shared.runningApplications.compactMap { app -> pid_t? in
            guard app.activationPolicy != .prohibited, !app.isTerminated,
                  app.processIdentifier != getpid() else { return nil }
            return app.processIdentifier
        }
        return await resolve(targets, applications: applications)
    }

    static func resolve(_ targets: [Self], applications: [pid_t],
                        snapshot: () -> [Self] = { read() },
                        collect: ([pid_t], ContinuousClock.Instant) async -> [(pid_t, [CGRect])] = collectFrames)
        async -> [CGWindowID: pid_t] {
        // A normal-width open can cross a fold. Collect AX frames first, then
        // match against the new coordinates without a fixed settling delay.
        let deadline = ContinuousClock.now + .milliseconds(75)
        let frames = await collect(applications, deadline)
        guard !Task.isCancelled else { return [:] }
        // Even already ordered-out replicas can move with the divider.
        // Recheck geometry on every AX miss, including an all-offscreen set.
        let hosts = Dictionary(targets.map { ($0.id, $0.pid) }, uniquingKeysWith: { first, _ in first })
        let live = snapshot().filter { hosts[$0.id] == $0.pid }
        // If the divider moved during discovery, verify the handful of
        // candidates at their new slots. Never cache a stale coordinate match.
        let moved = live.contains { window in
            targets.contains { $0.id == window.id && $0.frame != window.frame }
        }
        if moved {
            let candidates = frames.map(\.0)
            let refreshed = await collect(candidates, deadline)
            return uniqueOwners(refreshed, in: live)
        }
        return uniqueOwners(frames, in: live)
    }

    private static func collectFrames(_ applications: [pid_t], deadline: ContinuousClock.Instant) async
        -> [(pid_t, [CGRect])] {
        await withTaskGroup(of: (pid_t, [CGRect]).self) { group in
            var result: [(pid_t, [CGRect])] = []
            for (index, pid) in applications.enumerated() {
                if index >= 8, let next = await group.next(), !next.1.isEmpty { result.append(next) }
                guard !Task.isCancelled else { break }
                group.addTask {
                    guard !Task.isCancelled else { return (pid, []) }
                    // Soft budget: shorten IPC timeouts for stragglers, but
                    // don't omit apps or accept the first of ambiguous matches.
                    let timeout: Float = ContinuousClock.now < deadline ? 0.03 : 0.01
                    return (pid, extras(in: pid, discoveryTimeout: timeout).map(\.1))
                }
            }
            for await next in group where !next.1.isEmpty { result.append(next) }
            return result
        }
    }

    static func uniqueOwners(_ frames: [(pid_t, [CGRect])], in live: [Self]) -> [CGWindowID: pid_t] {
        var owners: [CGWindowID: Set<pid_t>] = [:]
        for (pid, rectangles) in frames {
            for rect in rectangles {
                let matches = live.filter { $0.matches(rect) }
                if matches.count == 1, let match = matches.first, pid != match.pid {
                    owners[match.id, default: []].insert(pid)
                }
            }
        }
        return owners.compactMapValues { $0.count == 1 ? $0.first : nil }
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
        if let owner = PanelOwner.lookup(window.sourcePID ?? window.pid,
                                         ownerName: window.sourcePID == nil ? window.ownerName : nil) {
            self.init(window: window, name: owner.name, icon: owner.icon)
        } else {
            self.init(unknown: window, position: position)
        }
    }

    @MainActor init(unknown window: StatusWindow, position: Int) {
        let name = formatted("panel.unknown", position)
        let icon = NSImage(systemSymbolName: "\(position).circle", accessibilityDescription: name)
            ?? NSImage(systemSymbolName: "app", accessibilityDescription: name)
        self.init(window: window, name: name, icon: icon ?? NSApp.applicationIconImage)
    }
}

/// The only capture path. No stream, display capture, disk cache or refresh timer.
/// Use a window-specific filter even for items pushed outside the display.
enum StatusSnapshots {
    static func load(_ targets: [StatusWindow]) async -> [CGWindowID: CGImage] {
        guard !targets.isEmpty, !Task.isCancelled, PanelPermission.recording.granted,
              let content = try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: false
              ) else { return [:] }
        let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        var images: [CGWindowID: CGImage] = [:]
        for target in targets {
            guard !Task.isCancelled else { return [:] }
            guard let window = windows[target.id], window.owningApplication?.processID == target.pid else { continue }
            let config = SCStreamConfiguration()
            let scale = 36 / max(1, window.frame.width, window.frame.height)
            config.width = max(1, Int((window.frame.width * scale).rounded()))
            config.height = max(1, Int((window.frame.height * scale).rounded()))
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
                  !Task.isCancelled, hasContent(image) else { continue }
            images[target.id] = image
        }
        return images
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

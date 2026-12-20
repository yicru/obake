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

/// Only attached to a real AX child of the Control Center process. Never
/// interpret generic window titles, proxy placeholders or arbitrary AX text.
enum SystemModule: String, Sendable {
    case battery, bluetooth, clock, wifi, controlCenter, display, mirroring, sound, focus, nowPlaying

    init?(identifier: String?, description: String? = nil) {
        switch identifier {
        case "com.apple.menuextra.battery": self = .battery
        case "com.apple.menuextra.bluetooth": self = .bluetooth
        case "com.apple.menuextra.clock": self = .clock
        case "com.apple.menuextra.wifi": self = .wifi
        case "com.apple.menuextra.controlcenter", "com.apple.menuextra.controlcenter-BentoBox-0": self = .controlCenter
        case "com.apple.menuextra.display", "com.apple.menuextra.displays": self = .display
        case "com.apple.menuextra.screenmirroring": self = .mirroring
        case "com.apple.menuextra.sound": self = .sound
        case "com.apple.menuextra.focusmode": self = .focus
        case "com.apple.menuextra.now-playing": self = .nowPlaying
        case nil, "":
            switch description {
            case "ディスプレイ": self = .display
            case "画面ミラーリング": self = .mirroring
            case "サウンド": self = .sound
            case "集中モード": self = .focus
            default: return nil
            }
        default: return nil
        }
    }

    var name: String { NSLocalizedString("panel.system.\(rawValue)", comment: "") }

    var symbol: String {
        switch self {
        case .battery: "battery.100percent"
        case .bluetooth: "antenna.radiowaves.left.and.right"
        case .clock: "clock"
        case .wifi: "wifi"
        case .controlCenter: "switch.2"
        case .display: "display"
        case .mirroring: "rectangle.on.rectangle"
        case .sound: "speaker.wave.2"
        case .focus: "moon"
        case .nowPlaying: "play.circle"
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

    struct Extra: Sendable {
        let frame: CGRect
        var module: SystemModule?
    }

    struct Probe: Sendable {
        var extras: [Extra]
        var error: AXError

        init(_ frames: [CGRect], error: AXError = .success) {
            extras = frames.map { Extra(frame: $0) }
            self.error = error
        }
    }

    private static func extras(in pid: pid_t, discoveryTimeout: Float? = nil, controlCenter: Bool = false,
                               limit: ContinuousClock.Instant? = nil, error: inout AXError) -> [(AXUIElement, Extra)] {
        let timeout = discoveryTimeout ?? 0.12
        func canRead(_ element: AXUIElement) -> Bool {
            guard !Task.isCancelled else { return false }
            var remaining = timeout
            if let limit {
                let duration = ContinuousClock.now.duration(to: limit).components
                remaining = min(timeout, Float(duration.seconds) + Float(duration.attoseconds) / 1e18)
                guard remaining >= 0.001 else { return false }
            }
            AXUIElementSetMessagingTimeout(element, remaining)
            return true
        }
        func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
            guard canRead(element) else { return nil }
            var value: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(element, name as CFString, &value)
            if status != .success, error != .cannotComplete { error = status }
            return status == .success ? value : nil
        }

        let app = AXUIElementCreateApplication(pid)
        guard let extras = attribute(app, kAXExtrasMenuBarAttribute),
              CFGetTypeID(extras) == AXUIElementGetTypeID() else { return [] }
        let bar = extras as! AXUIElement
        guard let children = attribute(bar, kAXChildrenAttribute) as? [AXUIElement] else { return [] }
        var attributes = [kAXPositionAttribute, kAXSizeAttribute]
        if controlCenter { attributes += [kAXIdentifierAttribute, kAXDescriptionAttribute] }
        return children.compactMap { element in
            // Discovery batches the frame and (only for the host) module metadata.
            if discoveryTimeout != nil {
                guard canRead(element) else { return nil }
                var values: CFArray?
                let status = AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &values)
                if status == .cannotComplete {
                    error = status
                    return nil
                }
                if status == .success, let values = values as? [AnyObject], values.count == attributes.count {
                    // AX may report the failure in an individual result even
                    // when the batch call itself succeeded.
                    for value in values where CFGetTypeID(value) == AXValueGetTypeID() {
                        let ax = value as! AXValue
                        var failure = AXError.success
                        if AXValueGetType(ax) == .axError, AXValueGetValue(ax, .axError, &failure),
                           failure == .cannotComplete { error = failure }
                    }
                    if let frame = rect(position: values[0], dimensions: values[1]) {
                        guard !frame.isEmpty else { return nil }
                        let module = controlCenter ? SystemModule(identifier: values[2] as? String,
                                                                  description: values[3] as? String) : nil
                        return (element, Extra(frame: frame, module: module))
                    }
                }
            }
            // Activation and clients without batch support use individual reads.
            guard let position = attribute(element, kAXPositionAttribute),
                  let dimensions = attribute(element, kAXSizeAttribute),
                  let frame = rect(position: position, dimensions: dimensions), !frame.isEmpty else { return nil }
            let module = controlCenter ? SystemModule(identifier: attribute(element, kAXIdentifierAttribute) as? String,
                                                      description: attribute(element, kAXDescriptionAttribute) as? String) : nil
            return (element, Extra(frame: frame, module: module))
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

    struct Resolution {
        var windows: [StatusWindow]
        var sources: [CGWindowID: pid_t] = [:]
        var modules: [CGWindowID: SystemModule] = [:]
    }

    @MainActor static func discover(_ targets: [Self], snapshot: () -> [Self]) async -> Resolution {
        guard !Task.isCancelled else { return Resolution(windows: []) }
        guard AXIsProcessTrusted() else { return Resolution(windows: snapshot()) }
        let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated && $0.processIdentifier != getpid() }
        let host = apps.first { $0.bundleIdentifier?.lowercased() == "com.apple.controlcenter" }?.processIdentifier
        let pids = apps.filter { $0.activationPolicy != .prohibited || $0.processIdentifier == host }.map(\.processIdentifier)
        return await resolve(targets, applications: pids, snapshot: snapshot) { candidates, refresh in
            let deadline: ContinuousClock.Instant? = refresh ? nil : .now + .milliseconds(75)
            return await collectFrames(candidates, deadline: deadline) { pid, timeout, limit in
                var result = Probe([])
                let items = extras(in: pid, discoveryTimeout: timeout, controlCenter: pid == host,
                                   limit: limit, error: &result.error)
                result.extras = items.map(\.1)
                return result
            }
        }
    }

    @MainActor static func resolve(_ targets: [Self], applications: [pid_t], snapshot: () -> [Self],
                                   collect: ([pid_t], Bool) async -> [pid_t: Probe]) async -> Resolution {
        let probes = await collect(applications, false)
        guard !Task.isCancelled else { return Resolution(windows: []) }
        // Re-select once with the same screen and divider. Only this selection
        // determines which rows can appear in the panel.
        let live = snapshot()
        guard !live.isEmpty else { return Resolution(windows: []) }
        let original = Dictionary(targets.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let added = live.contains { original[$0.id]?.pid != $0.pid }
        let moved = live.contains { original[$0.id]?.frame != $0.frame }
        guard added || moved || targets.count != live.count else { return match(probes, in: live) }

        // Movement invalidates all old coordinates. Give the candidates a new
        // full timeout even when the first scan exhausted its soft budget.
        let refreshed = await collect(added ? applications : Array(probes.keys), true)
        guard !Task.isCancelled else { return Resolution(windows: []) }
        let final = snapshot()
        var result = match(refreshed, in: final)
        // A second change can drop a row, but cannot start a third scan. Keep
        // all final slots in the ambiguity check, including late arrivals.
        result.windows = final.filter { window in
            let prior = live.first(where: { $0.id == window.id && $0.pid == window.pid })
            if prior?.frame != window.frame {
                result.sources[window.id] = nil
                result.modules[window.id] = nil
            }
            return prior != nil
        }
        return result
    }

    typealias Reader = @Sendable (pid_t, Float, ContinuousClock.Instant?) -> Probe

    static func collectFrames(_ applications: [pid_t], deadline: ContinuousClock.Instant?,
                              read: @escaping Reader) async -> [pid_t: Probe] {
        var probes: [pid_t: Probe] = [:]
        var retry: [pid_t] = []
        func scan(_ pids: [pid_t], limit: ContinuousClock.Instant?) async {
            await withTaskGroup(of: (pid_t, Probe, Bool).self) { group in
                var pending = pids.makeIterator()
                func enqueue() {
                    guard !Task.isCancelled, let pid = pending.next() else { return }
                    group.addTask {
                        let short = limit == nil && (deadline.map { .now >= $0 } ?? false)
                        guard !Task.isCancelled, limit.map({ .now < $0 }) ?? true else { return (pid, Probe([]), false) }
                        return (pid, read(pid, short ? 0.01 : 0.03, limit), short)
                    }
                }
                for _ in 0..<8 { enqueue() }
                while let (pid, probe, short) = await group.next() {
                    if short && probe.error == .cannotComplete { retry.append(pid) }
                    if !probe.extras.isEmpty {
                        var result = probe
                        // A partial retry must not erase evidence of an
                        // ambiguous owner already seen on the first pass.
                        if let prior = probes[pid] {
                            result.extras += prior.extras.filter { old in !probe.extras.contains { $0.frame == old.frame } }
                        }
                        probes[pid] = result
                    }
                    enqueue()
                }
            }
        }
        await scan(applications, limit: nil)
        if !retry.isEmpty && !Task.isCancelled {
            // One shared grace period. Do not start another IPC after it expires.
            await scan(retry, limit: .now + .milliseconds(90))
        }
        return probes
    }

    static func match(_ probes: [pid_t: Probe], in live: [Self]) -> Resolution {
        var owners: [CGWindowID: Set<pid_t>] = [:]
        var hostExtras: [CGWindowID: [Extra]] = [:]
        for (pid, probe) in probes {
            for extra in probe.extras {
                let matches = live.filter { $0.matches(extra.frame) }
                guard matches.count == 1, let window = matches.first else { continue }
                if pid != window.pid {
                    owners[window.id, default: []].insert(pid)
                } else {
                    hostExtras[window.id, default: []].append(extra)
                }
            }
        }
        var result = Resolution(windows: live)
        result.sources = owners.compactMapValues { $0.count == 1 ? $0.first : nil }
        for (id, extras) in hostExtras where extras.count == 1 && owners[id] == nil {
            result.modules[id] = extras[0].module
        }
        return result
    }

    enum Activation { case sent, unsupported, uncertain, unavailable }

    // AX IPC can block when a target enters its menu tracking loop. Run it away
    // from AppKit and never double-click on a timeout (the press may have landed).
    nonisolated func press() async -> Activation {
        guard !Task.isCancelled, AXIsProcessTrusted(), let current else { return .unavailable }
        var error = AXError.success
        let matches = Self.extras(in: sourcePID ?? pid, error: &error).filter { current.matches($0.1.frame) }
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
struct StatusSnapshots {
    enum Style: Sendable { case original, template }
    struct Snapshot: Sendable {
        let image: CGImage
        let style: Style

        @MainActor func icon() -> NSImage {
            let scale = min(36 / CGFloat(image.width), 18 / CGFloat(image.height))
            let icon = NSImage(cgImage: image, size: NSSize(width: CGFloat(image.width) * scale,
                                                           height: CGFloat(image.height) * scale))
            icon.isTemplate = style == .template
            return icon
        }
    }

    typealias Results = AsyncStream<(CGWindowID, Snapshot)>
    typealias Capture = @Sendable ([StatusWindow], Results.Continuation) async -> Void
    var permitted: @Sendable () -> Bool = {
        PanelPermission.accessibility.granted && PanelPermission.recording.granted
    }
    var capture: Capture = { await captureWindows($0, $1) }

    // ScreenCaptureKit calls need not respond to cancellation. Finish the
    // results independently so a slow window cannot hold up the divider or
    // discard the other windows that have already delivered their images.
    func load(_ targets: [StatusWindow], timeout: Duration) -> Results {
        Results { output in
            guard !targets.isEmpty, !Task.isCancelled, permitted() else {
                output.finish()
                return
            }
            let deadline = ContinuousClock.now + timeout
            let worker = Task.detached(priority: .userInitiated) {
                if !Task.isCancelled { await capture(targets, output) }
                output.finish()
            }
            let timer = Task {
                try? await Task.sleep(until: deadline, clock: .continuous)
                if !Task.isCancelled { output.finish() }
            }
            output.onTermination = { _ in
                worker.cancel()
                timer.cancel()
            }
        }
    }

    private static func captureWindows(_ targets: [StatusWindow], _ output: Results.Continuation) async {
        guard !Task.isCancelled, PanelPermission.recording.granted,
              let content = try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: false
              ), !Task.isCancelled else { return }
        let windows = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        await withTaskGroup(of: Void.self) { group in
            var pending = targets.makeIterator()
            func enqueue() {
                guard !Task.isCancelled, let target = pending.next() else { return }
                group.addTask {
                    guard !Task.isCancelled, let window = windows[target.id],
                          window.owningApplication?.processID == target.pid,
                          PanelPermission.recording.granted else { return }
                    let config = SCStreamConfiguration()
                    let size = pixelSize(window.frame.size)
                    config.width = Int(size.width)
                    config.height = Int(size.height)
                    config.scalesToFit = true
                    config.showsCursor = false
                    config.ignoreShadowsSingleWindow = true
                    // Including offscreen windows in the enumeration alone
                    // still clips their pixels at the originating display.
                    config.ignoreGlobalClipSingleWindow = true
                    config.shouldBeOpaque = false
                    config.backgroundColor = .clear
                    let filter = SCContentFilter(desktopIndependentWindow: window)
                    guard let image = try? await SCScreenshotManager.captureImage(
                        contentFilter: filter, configuration: config
                    ), !Task.isCancelled, let snapshot = thumbnail(image) else { return }
                    output.yield((target.id, snapshot))
                }
            }
            for _ in 0..<8 { enqueue() }
            while await group.next() != nil { enqueue() }
        }
    }

    static func pixelSize(_ size: CGSize) -> CGSize {
        let scale = min(72 / max(1, size.width), 36 / max(1, size.height))
        return CGSize(width: max(1, (size.width * scale).rounded()),
                      height: max(1, (size.height * scale).rounded()))
    }

    // Inspect premultiplied RGBA at icon size. A single different pixel can
    // be capture noise, including on an otherwise opaque placeholder.
    static func thumbnail(_ image: CGImage) -> Snapshot? {
        // Own a bounded copy even if the producer returns a larger surface.
        // Downsampling again to a square can erase a single Retina hairline.
        let size = pixelSize(CGSize(width: image.width, height: image.height))
        let width = min(image.width, Int(size.width)), height = min(image.height, Int(size.height))
        // The panel may open on a different display from the captured item.
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let style = style(pixels, count: width * height),
              let copy = context.makeImage() else { return nil }
        return Snapshot(image: copy, style: style)
    }

    private static func style(_ pixels: UnsafePointer<UInt8>, count: Int) -> Style? {
        func pixel(_ i: Int) -> SIMD4<Int> {
            SIMD4(Int(pixels[i]), Int(pixels[i+1]), Int(pixels[i+2]), Int(pixels[i+3]))
        }
        var total = SIMD4<Int>.zero
        var ink = 0, clear = 0
        var white = true, black = true
        for i in stride(from: 0, to: count * 4, by: 4) {
            let rgba = pixel(i)
            total &+= rgba
            if rgba.w < 32 { clear += 1 }
            guard rgba.w >= 40 else { continue }
            ink += 1
            // Neutral glyphs on transparency can follow the panel's foreground
            // color. Preserve hues, gradients and two-tone artwork.
            let low = min(rgba.x, rgba.y, rgba.z)
            let high = max(rgba.x, rgba.y, rgba.z)
            white = white && high - low <= 12 && low * 4 >= rgba.w * 3
            black = black && high - low <= 12 && high * 4 <= rgba.w
        }
        guard ink >= 3 else { return nil }
        if clear >= 3 && (white || black) { return .template }
        let mean = total / count
        var distinct = 0
        for i in stride(from: 0, to: count * 4, by: 4) {
            let difference = pixel(i) &- mean
            if difference.max() >= 32 || difference.min() <= -32 { distinct += 1 }
            if distinct >= 3 { return .original }
        }
        return nil
    }
}

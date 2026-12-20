import AppKit

struct PanelOwner {
    let name: String
    let icon: NSImage
    // Workspace launch/termination notifications can omit accessory apps.
    // isTerminated tracks this instance even when its PID has been reused.
    var application: NSRunningApplication?

    @MainActor static func lookup(_ pid: pid_t, ownerName: String?) -> Self? {
        let app = NSRunningApplication(processIdentifier: pid)
        // A proxy's localized name says nothing about the item it hosts.
        guard app?.isTerminated != true, app?.bundleIdentifier?.lowercased() != "com.apple.controlcenter",
              let name = app?.localizedName ?? ownerName ?? app?.bundleIdentifier, !name.isEmpty else { return nil }
        if app?.bundleIdentifier == nil {
            let key = name.lowercased().replacingOccurrences(of: " ", with: "")
            guard key != "controlcenter", key != "コントロールセンター" else { return nil }
        }
        let image = app?.icon ?? NSImage(systemSymbolName: "app", accessibilityDescription: name)
        return Self(name: name, icon: thumbnail(image ?? NSApp.applicationIconImage), application: app)
    }

    // Do not keep the original app icon's full set of representations alive.
    @MainActor private static func thumbnail(_ image: NSImage) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 36, pixelsHigh: 36,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return image }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: 36, height: 36), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        bitmap.size = size
        let result = NSImage(size: size)
        result.addRepresentation(bitmap)
        result.cacheMode = .never
        return result
    }
}

/// Shared by the two panel layouts. Only presentation data survives a close.
/// Every open uses the latest Quartz membership, order, geometry and host PID.
@MainActor
final class PanelItemCache: NSObject {
    private struct Entry {
        let host: pid_t
        let hostName: String?
        // A visible window may deliver pixels before the first AX lookup.
        var source: pid_t?
        var owner: PanelOwner?
        var isModule = false
        var snapshot: NSImage?
        var attempted: ContinuousClock.Instant?
    }

    private var entries: [CGWindowID: Entry] = [:]
    private static let limit = 64
    var snapshotter = StatusSnapshots()
    private let lookup: @MainActor (pid_t, String?) -> PanelOwner?
    typealias Resolver = @MainActor ([StatusWindow], () -> [StatusWindow]) async -> StatusWindow.Resolution
    private let resolve: Resolver

    override convenience init() {
        self.init(lookup: PanelOwner.lookup, resolve: StatusWindow.discover)
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(processChanged), name: event, object: nil)
        }
    }

    init(lookup: @escaping @MainActor (pid_t, String?) -> PanelOwner?,
         resolve: @escaping Resolver) {
        self.lookup = lookup
        self.resolve = resolve
    }

    @objc private func processChanged(_ notification: Notification) {
        if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
            invalidate(pid: app.processIdentifier)
        }
    }

    func invalidate(pid: pid_t) {
        entries = entries.filter { $0.value.host != pid && $0.value.source != pid }
    }

    func reconcile(_ snapshot: [StatusWindow]) {
        guard !entries.isEmpty else { return }
        let hosts = Dictionary(snapshot.map { ($0.id, $0.pid) }, uniquingKeysWith: { first, _ in first })
        entries = entries.filter { hosts[$0.key] == $0.value.host }
    }

    /// Deliver synchronously for direct owners and cache hits. On an AX miss
    /// deliver *once*, after assigning unique owners, before creating any views.
    func prepare(_ windows: [StatusWindow], reselect: (() -> [StatusWindow])? = nil,
                 deliver: @escaping ([PanelItem]) -> Void) -> Task<Void, Never>? {
        var owners: [pid_t: PanelOwner?] = [:]
        func owner(_ pid: pid_t, name: String? = nil) -> PanelOwner? {
            if let hit = owners[pid] { return hit }
            let result = lookup(pid, name)
            owners.updateValue(result, forKey: pid)
            return result
        }

        func known(_ window: StatusWindow, useModule: Bool = true) -> PanelItem? {
            let cached = entry(for: window)
            if let cached, let owner = cached.owner, useModule || !cached.isModule {
                var live = window
                live.sourcePID = cached.source
                return PanelItem(window: live, name: owner.name, icon: owner.icon)
            }
            if cached == nil || cached?.isModule == true { entries[window.id] = nil }
            if let direct = owner(window.pid, name: window.ownerName) {
                return store(direct, for: window)
            }
            return nil
        }
        let initial = windows.compactMap { known($0) }
        guard initial.count != windows.count else {
            deliver(initial)
            return nil
        }

        return Task {
            guard !Task.isCancelled else { return }
            // Cached and direct windows can overlap an unresolved replica.
            // Keep every slot in the uniqueness check, but fill only misses.
            let result = await resolve(windows, reselect ?? { windows })
            guard !Task.isCancelled else { return }
            let items = result.windows.enumerated().map { index, current -> PanelItem in
                var window = current
                if let item = known(window, useModule: result.sources[window.id] == nil) { return item }
                if let pid = result.sources[window.id], let app = owner(pid) {
                    window.sourcePID = pid
                    return store(app, for: window)
                }
                if let module = result.modules[window.id] {
                    // A host's module label never supplies an activation PID.
                    let icon = NSImage(systemSymbolName: module.symbol, accessibilityDescription: module.name)
                    let owner = PanelOwner(name: module.name, icon: icon ?? NSApp.applicationIconImage)
                    return store(owner, for: window, isModule: true)
                }
                // Never cache a transient failure or an ambiguous AX match.
                return PanelItem(unknown: window, position: index + 1)
            }
            deliver(items)
        }
    }

    private func entry(for window: StatusWindow) -> Entry? {
        guard let entry = entries[window.id], entry.host == window.pid,
              entry.hostName == window.ownerName, entry.owner?.application?.isTerminated != true else { return nil }
        return entry
    }

    private func reserve(_ window: StatusWindow) {
        if entry(for: window) != nil { return }
        entries[window.id] = nil
        guard entries.count < Self.limit else { return }
        entries[window.id] = Entry(host: window.pid, hostName: window.ownerName)
    }

    private func store(_ owner: PanelOwner, for window: StatusWindow, isModule: Bool = false) -> PanelItem {
        reserve(window)
        entries[window.id]?.source = window.sourcePID
        entries[window.id]?.owner = owner
        entries[window.id]?.isModule = isModule
        return PanelItem(window: window, name: owner.name, icon: owner.icon)
    }

    /// Reserve the host identity before suspending. A termination or a
    /// reconciliation during capture must not bring back an invalidated ID.
    func prefetch(_ windows: [StatusWindow], timeout: Duration = .milliseconds(160)) async {
        let targets = Array(windows.lazy.filter(\.onScreen).prefix(Self.limit))
        guard !targets.isEmpty, snapshotter.permitted() else { return }
        for target in targets { reserve(target) }
        var images: [CGWindowID: NSImage] = [:]
        for await (id, snapshot) in snapshotter.load(targets, timeout: timeout) {
            images[id] = snapshot.icon()
        }
        guard !Task.isCancelled, snapshotter.permitted() else { return }
        // A miss here should still get an attempt when the panel opens.
        record(images, for: targets.filter { images[$0.id] != nil })
    }

    func clearSnapshots() {
        for id in entries.keys {
            entries[id]?.snapshot = nil
            entries[id]?.attempted = nil
        }
    }

    // Throttle refreshes for five seconds. Keep a good image throughout
    // this fold even when the displaced replica stops producing pixels.
    func snapshots(for windows: [StatusWindow], permitted: Bool, now: ContinuousClock.Instant = .now)
        -> (images: [CGWindowID: NSImage], missing: [StatusWindow]) {
        var images: [CGWindowID: NSImage] = [:]
        var missing: [StatusWindow] = []
        guard permitted else {
            clearSnapshots()
            return (images, missing)
        }
        for window in windows.prefix(Self.limit) {
            if let entry = entry(for: window), entry.source == window.sourcePID {
                images[window.id] = entry.snapshot
                if let attempted = entry.attempted, now - attempted < .seconds(5) { continue }
            }
            missing.append(window)
        }
        return (images, missing)
    }

    func record(_ images: [CGWindowID: NSImage], for targets: [StatusWindow], now: ContinuousClock.Instant = .now) {
        for target in targets {
            guard let entry = entry(for: target), entry.source == target.sourcePID else { continue }
            if let image = images[target.id] { entries[target.id]?.snapshot = image }
            entries[target.id]?.attempted = now
        }
    }
}

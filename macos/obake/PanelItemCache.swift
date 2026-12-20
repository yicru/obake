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
        let source: pid_t?
        let owner: PanelOwner
        let isModule: Bool
        var snapshot: NSImage?
        var attempted: ContinuousClock.Instant?
    }

    private var entries: [CGWindowID: Entry] = [:]
    private static let limit = 64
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
            if let entry = entry(for: window), useModule || !entry.isModule {
                var live = window
                live.sourcePID = entry.source
                return PanelItem(window: live, name: entry.owner.name, icon: entry.owner.icon)
            }
            entries[window.id] = nil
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
              entry.hostName == window.ownerName, entry.owner.application?.isTerminated != true else { return nil }
        return entry
    }

    private func store(_ owner: PanelOwner, for window: StatusWindow, isModule: Bool = false) -> PanelItem {
        if entries.count >= Self.limit, let id = entries.keys.first { entries[id] = nil }
        entries[window.id] = Entry(host: window.pid, hostName: window.ownerName,
                                   source: window.sourcePID, owner: owner, isModule: isModule)
        return PanelItem(window: window, name: owner.name, icon: owner.icon)
    }

    // A short reuse interval accommodates rapid toggles without hiding changes
    // to dynamic menu icons indefinitely. Never poll or capture while closed.
    func snapshots(for windows: [StatusWindow], permitted: Bool, now: ContinuousClock.Instant = .now)
        -> (images: [CGWindowID: NSImage], missing: [StatusWindow]) {
        var images: [CGWindowID: NSImage] = [:]
        var missing: [StatusWindow] = []
        guard permitted else {
            for id in entries.keys where entries[id]?.attempted != nil {
                entries[id]?.snapshot = nil
                entries[id]?.attempted = nil
            }
            return (images, missing)
        }
        for window in windows {
            if let entry = entry(for: window), entry.source == window.sourcePID,
               let attempted = entry.attempted, now - attempted < .seconds(5) {
                images[window.id] = entry.snapshot
            } else {
                missing.append(window)
            }
        }
        return (images, missing)
    }

    func record(_ images: [CGWindowID: NSImage], for targets: [StatusWindow], now: ContinuousClock.Instant = .now) {
        for target in targets {
            guard let entry = entry(for: target), entry.source == target.sourcePID else { continue }
            entries[target.id]?.snapshot = images[target.id]
            entries[target.id]?.attempted = now
        }
    }
}

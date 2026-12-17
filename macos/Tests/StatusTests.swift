import AppKit
import Testing
@testable import obake

struct StatusTests {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let divider = CGRect(x: -140, y: 0, width: 1440, height: 24)

    private func item(_ id: UInt32, _ x: CGFloat, y: CGFloat = 0,
                      pid: pid_t = 12, visible: Bool = false) -> StatusWindow {
        StatusWindow(id: id, pid: pid, frame: CGRect(x: x, y: y, width: 24, height: 24), onScreen: visible)
    }

    @Test func selectsOnlyOtherAppsLeftOfTheDividerOnThisMenuBar() {
        let windows = [item(1, -174), item(2, -202), item(3, -235, pid: 42),
                       item(4, -235, visible: true), item(5, -250, y: 900), item(6, 1320, visible: true)]
        let hidden = StatusWindow.hidden(in: windows, divider: divider, display: screen,
                                         beforeFolding: [], ownPID: 42)
        #expect(hidden.map(\.id) == [2, 1])
    }

    @Test func alignedDisplaysKeepOnlyPreviouslyIdentifiedReplicas() {
        let normal = CGRect(x: 1280, y: 0, width: 20, height: 24)
        let originals = [item(1, 1200, visible: true), item(2, -240, visible: true), item(3, -1800)]
        let prior = StatusWindow.hidden(in: originals, divider: normal, display: screen,
                                        beforeFolding: [], multipleDisplays: true)
        #expect(prior.map(\.id) == [1])
        let folded = [item(1, -240), item(2, -1680), item(3, -1800), item(1, -240, pid: 99)]
        let hidden = StatusWindow.hidden(in: folded, divider: divider, display: screen,
                                         beforeFolding: prior, multipleDisplays: true)
        #expect(hidden == [folded[0]])
    }

    @Test func newOrRestartedItemsRecoverOnlyTheirOriginalDisplaySlot() {
        let prior = [item(1, 1200, visible: true)]
        let fold = StatusWindow.Fold(originalWidth: 20, windows: prior + [item(2, -240, visible: true)])
        // Both displays are 1,440 points wide. The divider grew by 1,420.
        let restarted = item(3, -220, pid: 30)
        let added = item(4, -250, pid: 31)
        let neighbour = item(5, -1660, pid: 30)
        let windows = [restarted, added, neighbour, item(2, -280), item(1, -310, pid: 99)]
        let right = StatusWindow.hidden(in: windows, divider: divider, display: screen,
                                        beforeFolding: prior, multipleDisplays: true, fold: fold)
        #expect(right == [added, restarted])
        let left = StatusWindow.hidden(in: windows, divider: divider.offsetBy(dx: -1440, dy: 0),
                                       display: screen.offsetBy(dx: -1440, dy: 0), beforeFolding: [],
                                       multipleDisplays: true, fold: fold)
        #expect(left == [neighbour])
    }

    @Test func threeDisplaysRecoverOnlyReplicasThatMovedWithTheDivider() {
        // An internal display flanked by two 1,920 pt displays, all top aligned.
        // Quartz can mark items offscreen even before the divider widens.
        let displays = [screen, CGRect(x: -1920, y: 0, width: 1920, height: 900),
                        CGRect(x: 1440, y: 0, width: 1920, height: 900)]
        let originals = [item(1, 1200), item(2, -240), item(3, 3120),
                         item(4, -700), item(5, 1200), item(6, -268, visible: true)]
        let fold = StatusWindow.Fold(originalWidth: 20, windows: originals)
        // 1,900 pt growth. #4 stayed parked, #5 changed owner, and #6 was
        // visible on the left display. None can stand in for #1 in the middle.
        let folded = [item(1, -700), item(2, -2140), item(3, 1220),
                      item(4, -700), item(5, -700, pid: 99), item(6, -2168)]
        for (index, display) in displays.enumerated() {
            let normal = CGRect(x: display.maxX - 160, y: 0, width: 20, height: 24)
            let wide = CGRect(x: display.maxX - 2060, y: 0, width: 1920, height: 24)
            let prior = StatusWindow.hidden(in: originals, divider: normal, display: display,
                                            beforeFolding: [], multipleDisplays: true, ownPID: 42)
            let matches = StatusWindow.hidden(in: folded, divider: wide, display: display,
                                              beforeFolding: prior, multipleDisplays: true,
                                              fold: fold, ownPID: 42)
            #expect(matches == (index == 1 ? [folded[5], folded[1]] : [folded[index]]))
        }
    }

    @Test func initialFoldWaitsForRestoredAppKitAndQuartzPositions() {
        var startup = StatusWindow.Startup()
        let temporary = CGRect(x: 1030, y: 0, width: 20, height: 24)
        let restored = CGRect(x: 1280, y: 0, width: 20, height: 24)
        let icon = item(1, 1200, visible: true)
        let provisional = [icon, item(2, 1028, visible: true)]
        let ready = [icon, item(2, 1278, visible: true)]
        var reads = 0
        func sample(_ frame: CGRect?, _ windows: [StatusWindow]) -> [StatusWindow]? {
            startup.snapshot(at: frame) { reads += 1; return windows }
        }
        #expect(sample(nil, []) == nil)
        #expect(sample(temporary, provisional) == nil)
        #expect(sample(restored, provisional) == nil)
        #expect(reads == 0)
        #expect(sample(restored, []) == nil)
        #expect(sample(restored, provisional) == nil)
        #expect(sample(restored, ready) == ready)
        #expect(reads == 3)
    }

    @Test func restoredDividerRecoversVisibleReplicasMissedAtLaunch() {
        let provisional = CGRect(x: 1030, y: 0, width: 20, height: 24)
        let originals = [item(1, 1200, visible: true), item(2, 1340, visible: true),
                         item(3, -240, visible: true)]
        let prior = StatusWindow.hidden(in: originals, divider: provisional, display: screen,
                                        beforeFolding: [], multipleDisplays: true)
        #expect(prior.isEmpty)
        let fold = StatusWindow.Fold(originalWidth: provisional.width, windows: originals)
        // The saved right edge (1300) arrived after the first normal-width read.
        // Only #1 moved by the 1900 pt growth from a slot on this display.
        let wide = CGRect(x: -620, y: 0, width: 1920, height: 24)
        let current = [item(1, -700), originals[1], item(3, -2140)]
        let hidden = StatusWindow.hidden(in: current, divider: wide, display: screen,
                                         beforeFolding: prior, multipleDisplays: true, fold: fold)
        #expect(hidden == [current[0]])
        #expect(StatusWindow.emptyDivider(in: [originals[1]], divider: wide, display: screen,
                                           beforeFolding: prior, fold: fold) == nil)
    }

    @Test func orderedOutWindowsMustMatchBothOwnerAndID() {
        let originals = [item(1, 1200, visible: true), item(2, 1170, visible: true)]
        let windows = [item(1, 1200), item(2, 1170, pid: 21), item(3, 1140)]
        #expect(StatusWindow.hidden(in: windows, divider: divider, display: screen,
                                    beforeFolding: originals, ownPID: 42).map(\.id) == [1])
    }

    @Test func stableEmptyRequiresTheSameDividerAndEvidenceOfThisMenuBar() {
        let normal = CGRect(x: 1280, y: 0, width: 20, height: 24)
        let right = item(1, 1320, visible: true)
        let fold = StatusWindow.Fold(originalWidth: 20, windows: [right])
        func evidence(_ windows: [StatusWindow], frame: CGRect, prior: [StatusWindow] = [],
                      history: StatusWindow.Fold? = nil) -> CGRect? {
            StatusWindow.emptyDivider(in: windows, divider: frame, display: screen,
                                      beforeFolding: prior, fold: history)
        }
        #expect(evidence([right], frame: normal) == normal)
        #expect(evidence([right], frame: divider, history: fold) == normal)
        #expect(evidence([], frame: divider, history: fold) == nil)
        #expect(evidence([item(1, 1320, y: 40, visible: true)], frame: normal) == nil)
        #expect(evidence([right], frame: normal, history: fold) == nil)
        #expect(evidence([right], frame: divider, prior: [item(2, 1200)], history: fold) == nil)
        let missing = StatusWindow.Fold(originalWidth: 20, windows: [right, item(2, 1200)])
        #expect(evidence([right], frame: divider, history: missing) == nil)
    }

    @Test func aReplicaMatchesItsInsetStatusButtonButNotItsNeighbour() {
        let replica = StatusWindow(id: 34, pid: 99, frame: CGRect(x: 697, y: 2, width: 36, height: 26),
                                   onScreen: true)
        #expect(replica.matches(CGRect(x: 695, y: 0, width: 40, height: 30)))
        #expect(!replica.matches(CGRect(x: 735, y: 0, width: 24, height: 30)))
        #expect(!replica.matches(.zero))
    }

    @Test func alreadyOrderedOutReplicasStillMoveDuringDiscovery() async {
        let before = [item(1, 1200), item(2, 1150), item(3, 1100)]
        let after = [item(1, -220), item(2, -270, pid: 99)]
        let owners = await StatusWindow.resolve(before, applications: [42, 43, 44], snapshot: { after }) {
            applications, _ in
            if applications.count == 3 {
                // The first AX response raced the fold. Another app occupies
                // the old slot, and one candidate exposes no status extras.
                return [(42, [after[0].frame]), (43, [before[0].frame])]
            }
            return [(42, [after[0].frame]), (43, [after[1].frame, before[2].frame])]
        }
        #expect(owners == [1: 42])
    }

    @Test func rejectsAmbiguousAXOwnersAndOverlappingSlots() {
        let left = item(1, -220)
        let right = item(2, -180)
        let frames: [(pid_t, [CGRect])] = [(42, [left.frame, right.frame]), (43, [right.frame])]
        #expect(StatusWindow.uniqueOwners(frames, in: [left, right]) == [1: 42])
        #expect(StatusWindow.uniqueOwners(frames, in: [left, item(3, -220)]).isEmpty)
    }

    @Test func placeholderScreenshotsKeepTheAppIcon() throws {
        let context = try #require(CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8,
                                             bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let blank = try #require(context.makeImage())
        #expect(!StatusSnapshots.hasContent(blank))
        context.fill(CGRect(x: 4, y: 4, width: 8, height: 8))
        let drawn = try #require(context.makeImage())
        #expect(StatusSnapshots.hasContent(drawn))
    }
}

@MainActor
struct PanelItemCacheTests {
    private func replica(_ id: UInt32, host: pid_t = 77, x: CGFloat = -40) -> StatusWindow {
        StatusWindow(id: id, pid: host, frame: CGRect(x: x, y: 0, width: 24, height: 24), onScreen: false)
    }

    @Test func firstPresentationAndReopenUseRealOwnersAndIcons() async {
        let windows = (1...10).map { replica(UInt32($0), x: CGFloat(-30 * $0)) }
        let icon = NSImage(size: CGSize(width: 18, height: 18))
        var lookups: [pid_t] = []
        var scans = 0
        let cache = PanelItemCache(lookup: { pid, _ in
            lookups.append(pid)
            return pid == 77 ? nil : PanelOwner(name: "App \(pid)", icon: icon)
        }, resolve: { targets in
            scans += 1
            return Dictionary(uniqueKeysWithValues: targets.map { ($0.id, pid_t($0.id)) })
        })
        var presentations: [[PanelItem]] = []
        let cold = cache.prepare(windows) { presentations.append($0) }
        #expect(presentations.isEmpty)
        await cold?.value
        #expect(presentations.count == 1)
        #expect(presentations.first?.map(\.name) == (1...10).map { "App \($0)" })
        #expect(presentations.first?.allSatisfy { $0.icon === icon } == true)
        #expect(lookups.count == 11)
        let warm = cache.prepare(windows) { presentations.append($0) }
        #expect(warm == nil)
        #expect(presentations.count == 2)
        #expect(presentations.last?.map(\.name) == presentations.first?.map(\.name))
        #expect(presentations.last?.allSatisfy { $0.icon === icon } == true)
        #expect(lookups.count == 11)
        #expect(scans == 1)
    }

    @Test func cachedAndDirectWindowsStillDisambiguateNewReplicas() async {
        let icon = NSImage(size: .zero)
        let cached = replica(1)
        let direct = replica(2, host: 9, x: -100)
        let cache = PanelItemCache(lookup: { pid, _ in
            pid == 77 ? nil : PanelOwner(name: "App \(pid)", icon: icon)
        }, resolve: { windows in
            StatusWindow.uniqueOwners([(42, [cached.frame]), (9, [direct.frame])], in: windows)
        })
        await cache.prepare([cached]) { _ in }?.value
        var rows: [PanelItem] = []
        await cache.prepare([cached, direct, replica(3), replica(4, x: -100)]) { rows = $0 }?.value
        let fallback = [formatted("panel.unknown", 3), formatted("panel.unknown", 4)]
        #expect(rows.map(\.name) == ["App 42", "App 9"] + fallback)
        #expect(rows.map(\.window.sourcePID) == [42, nil, nil, nil])
    }

    @Test func invalidatesOnlyChangedWindowsAndProcesses() async {
        let icon = NSImage(size: .zero)
        var scans: [[UInt32]] = []
        var source: pid_t = 42
        let cache = PanelItemCache(lookup: { pid, _ in
            pid == 77 || pid == 78 ? nil : PanelOwner(name: "App \(pid)", icon: icon)
        }, resolve: { targets in
            scans.append(targets.map(\.id))
            return Dictionary(uniqueKeysWithValues: targets.map { ($0.id, source) })
        })
        var rows: [PanelItem] = []
        func open(_ windows: [StatusWindow]) async {
            await cache.prepare(windows) { rows = $0 }?.value
        }
        await open([replica(1), replica(2, host: 9)])
        #expect(rows.map(\.name) == ["App 42", "App 9"])
        await open([replica(1, x: -60), replica(3)])
        #expect(rows.first?.window.frame.minX == -60)
        #expect(scans == [[1, 2], [1, 3]])
        cache.invalidate(pid: 42)
        source = 43
        await open([replica(1), replica(3)])
        #expect(rows.map(\.name) == ["App 43", "App 43"])
        await open([replica(1, host: 78), replica(4)])
        #expect(scans == [[1, 2], [1, 3], [1, 3], [1, 4]])
        cache.reconcile([])
        await open([replica(1, host: 78)])
        #expect(scans.last == [1])
    }

    @Test func cancelledDiscoveryCannotPublishOrPopulateCache() async {
        var delivered = false
        let cache = PanelItemCache(lookup: { _, _ in nil }, resolve: { _ in [:] })
        let pending = cache.prepare([replica(1)]) { _ in delivered = true }
        pending?.cancel()
        await pending?.value
        #expect(!delivered)
    }

    @Test func onlyUnidentifiedReplicasGetNumberedFallbacks() async {
        let icon = NSImage(size: .zero)
        let cache = PanelItemCache(lookup: { pid, _ in
            pid == 1 ? PanelOwner(name: "Resolved", icon: icon) : nil
        }, resolve: { _ in [1: 1] })
        var rows: [PanelItem] = []
        await cache.prepare([replica(1), replica(2)]) { rows = $0 }?.value
        #expect(rows.map(\.name) == ["Resolved", formatted("panel.unknown", 2)])
        #expect(rows.last?.window.sourcePID == nil)
    }

    @Test func directOwnersShareOneLookupAndNeverNeedAX() {
        let icon = NSImage(size: .zero)
        var lookups = 0
        let cache = PanelItemCache(lookup: { _, name in
            lookups += 1
            return PanelOwner(name: name ?? "", icon: icon)
        }, resolve: { _ in Issue.record("Unexpected AX scan"); return [:] })
        var windows = [replica(1), replica(2)]
        windows[0].ownerName = "Direct"
        windows[1].ownerName = "Direct"
        var rows: [PanelItem] = []
        let task = cache.prepare(windows) { rows = $0 }
        #expect(task == nil)
        #expect(rows.map(\.name) == ["Direct", "Direct"])
        #expect(lookups == 1)
    }

    @Test func thumbnailsAreBoundedAndRespectExpiryAndRevocation() {
        let icon = NSImage(size: .zero)
        let cache = PanelItemCache(lookup: { _, _ in PanelOwner(name: "Direct", icon: icon) },
                                   resolve: { _ in [:] })
        let windows = (1...70).map { replica(UInt32($0)) }
        let start = ContinuousClock.now
        _ = cache.prepare(windows) { _ in }
        cache.record(Dictionary(uniqueKeysWithValues: windows.map { ($0.id, icon) }), for: windows, now: start)
        let warm = cache.snapshots(for: windows, permitted: true, now: start + .seconds(1))
        #expect(warm.images.count == 64)
        #expect(warm.missing.count == 6)
        let expired = cache.snapshots(for: windows, permitted: true, now: start + .seconds(6))
        #expect(expired.images.isEmpty)
        #expect(expired.missing == windows)
        let denied = cache.snapshots(for: windows, permitted: false)
        #expect(denied.images.isEmpty)
        #expect(denied.missing.isEmpty)
        #expect(cache.snapshots(for: windows, permitted: true).missing == windows)
    }
}

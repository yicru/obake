import AppKit
import MenuBarCore
import Synchronization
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

    @MainActor @Test func alreadyOrderedOutReplicasStillMoveDuringDiscovery() async {
        let before = [item(1, 1200), item(2, 1150), item(3, 1100)]
        let after = [item(1, -220), item(2, -270, pid: 99)]
        var reads = 0
        let result = await StatusWindow.resolve(before, applications: [42, 43, 44], snapshot: {
            reads += 1
            return after
        }) { applications, refresh in
            if !refresh {
                // The first AX response raced the fold. Another app occupies
                // the old slot, and one candidate exposes no status extras.
                return [42: .init([after[0].frame]), 43: .init([before[0].frame])]
            }
            #expect(Set(applications).isSuperset(of: [42, 43]))
            return [42: .init([after[0].frame]), 43: .init([after[1].frame, before[2].frame])]
        }
        #expect(reads == 2)
        #expect(result.windows == after)
        #expect(result.sources == [1: 42, 2: 43])
    }

    @Test func rejectsAmbiguousAXOwnersAndOverlappingSlots() {
        let left = item(1, -220)
        let right = item(2, -180)
        let frames: [pid_t: StatusWindow.Probe] = [42: .init([left.frame, right.frame]), 43: .init([right.frame])]
        #expect(StatusWindow.match(frames, in: [left, right]).sources == [1: 42])
        #expect(StatusWindow.match(frames, in: [left, item(3, -220)]).sources.isEmpty)
    }

    @Test func onlyShortCommunicationFailuresRetryOnceAndRetainPartialResults() async {
        let slots = (1...26).map { item(UInt32($0), CGFloat($0 * 30)) }
        let pids = (101...126).map { pid_t($0) }
        let calls = Mutex<[pid_t: [Float]]>([:])
        let probes = await StatusWindow.collectFrames(pids, deadline: .now - .seconds(1)) { pid, timeout, limit in
            calls.withLock { $0[pid, default: []].append(timeout) }
            let frame = slots[Int(pid) - 101].frame
            if timeout == 0.01 {
                if pid == 124 { return .init([], error: .noValue) }
                if pid == 125 { return .init([frame], error: .cannotComplete) }
                if pid == 126 { return .init([], error: .cannotComplete) }
                return .init([frame])
            }
            #expect(timeout == 0.03 && limit != nil)
            #expect(pid == 125 || pid == 126)
            if pid == 125 { return .init([], error: .cannotComplete) }
            return .init([frame])
        }
        let result = StatusWindow.match(probes, in: slots)
        let times = calls.withLock { $0 }
        #expect(times[124] == [0.01])
        #expect(times[125] == [0.01, 0.03])
        #expect(times[126] == [0.01, 0.03])
        #expect(result.sources.count == 25)
        #expect(result.sources[24] == nil)
        #expect(result.sources[25] == 125)
        #expect(result.sources[26] == 126)
        let normal = await StatusWindow.collectFrames([42], deadline: .now + .seconds(1)) { _, timeout, limit in
            #expect(timeout == 0.03 && limit == nil)
            return .init([], error: .cannotComplete)
        }
        #expect(normal.isEmpty)
    }

    @Test func controlCenterNeedsOneRealSlotAndNeverOverridesAnApp() {
        let windows = (1...4).map { item(UInt32($0), CGFloat($0 * 30), pid: 572) }
        let empty = CGRect(x: 0, y: 982, width: 0, height: 0)
        var host = StatusWindow.Probe(Array(repeating: empty, count: 25))
        host.extras += [
            .init(frame: windows[0].frame, module: .init(identifier: "com.apple.menuextra.wifi")),
            .init(frame: windows[1].frame, module: .init(identifier: "com.apple.menuextra.display")),
            .init(frame: windows[2].frame, module: .init(identifier: nil, description: "画面ミラーリング")),
            .init(frame: windows[3].frame, module: .clock),
            .init(frame: windows[3].frame, module: .battery)
        ]
        let probes: [pid_t: StatusWindow.Probe] = [572: host, 80: .init([windows[1].frame])]
        let result = StatusWindow.match(probes, in: windows)
        #expect(result.sources == [2: 80])
        #expect(result.modules == [1: .wifi, 3: .mirroring])
        #expect(StatusWindow.match(probes, in: windows + [item(5, 30, pid: 572)]).modules[1] == nil)
        for id in ["Item-0", UUID().uuidString, "", "com.apple.menuextra.unknown", "arbitrary title"] {
            #expect(SystemModule(identifier: id) == nil)
        }
    }

    @Test func preservesRetinaHairlinesAndTheAspectOfWideStatusItems() throws {
        #expect(StatusSnapshots.pixelSize(CGSize(width: 24, height: 24)) == CGSize(width: 36, height: 36))
        #expect(StatusSnapshots.pixelSize(CGSize(width: 96, height: 24)) == CGSize(width: 72, height: 18))
        let context = try #require(CGContext(data: nil, width: 36, height: 36, bitsPerComponent: 8,
                                             bytesPerRow: 144, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for gray: CGFloat in [0, 1] {
            context.clear(CGRect(x: 0, y: 0, width: 36, height: 36))
            context.setFillColor(CGColor(gray: gray, alpha: 0.5))
            context.fill(CGRect(x: 17, y: 6, width: 1, height: 24))
            let line = try #require(context.makeImage())
            #expect(StatusSnapshots.thumbnail(line)?.style == .template)
        }
        context.setFillColor(CGColor(red: 0, green: 0.4, blue: 1, alpha: 1))
        context.fill(CGRect(x: 14, y: 7, width: 4, height: 4))
        let multicolor = try #require(context.makeImage())
        #expect(StatusSnapshots.thumbnail(multicolor)?.style == .original)
    }

    @Test func rejectsNoiseAndAdaptsSmallSymbolsWithoutTintingColor() throws {
        let context = try #require(CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8,
                                             bytesPerRow: 64, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let blank = try #require(context.makeImage())
        #expect(StatusSnapshots.thumbnail(blank) == nil)
        func sample(_ color: CGColor, width: Int = 3) throws -> CGImage {
            context.clear(CGRect(x: 0, y: 0, width: 16, height: 16))
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: 0, width: width, height: width))
            return try #require(context.makeImage())
        }
        #expect(try StatusSnapshots.thumbnail(sample(.white, width: 16)) == nil)
        #expect(try StatusSnapshots.thumbnail(sample(.black, width: 1)) == nil)
        #expect(try StatusSnapshots.thumbnail(sample(CGColor(gray: 1, alpha: 0.03), width: 10)) == nil)
        #expect(try StatusSnapshots.thumbnail(sample(.white))?.style == .template)
        #expect(try StatusSnapshots.thumbnail(sample(.black))?.style == .template)
        #expect(try StatusSnapshots.thumbnail(sample(CGColor(red: 1, green: 0, blue: 0, alpha: 1)))?.style == .original)
    }
}

@MainActor
struct PanelItemCacheTests {
    private func replica(_ id: UInt32, host: pid_t = 77, x: CGFloat = -40) -> StatusWindow {
        StatusWindow(id: id, pid: host, frame: CGRect(x: x, y: 0, width: 24, height: 24), onScreen: false)
    }

    @Test func reselectsOnceBeforePublishingAndDropsVanishedAndRehostedWindows() async {
        let before = (1...26).map { replica(UInt32($0), x: CGFloat($0 * 30 - 900)) }
        let next = Array(before.prefix(24)) + [replica(25, host: 99), replica(27, x: -10)]
        let final = Array(next.dropFirst()) + [replica(28, x: 20)]
        var reads = 0
        let cache = PanelItemCache(lookup: { pid, _ in
            pid == 99 ? PanelOwner(name: "New host", icon: NSImage(size: .zero)) : nil
        }, resolve: { targets, snapshot in
            await StatusWindow.resolve(targets, applications: [77], snapshot: snapshot) { _, _ in [:] }
        })
        var rows: [PanelItem] = []
        await cache.prepare(before, reselect: {
            reads += 1
            return reads == 1 ? next : final
        }) { rows = $0 }?.value
        #expect(reads == 2)
        #expect(rows.map(\.window) == Array(next.dropFirst()))
        #expect(rows.first?.name == formatted("panel.unknown", 1))
        #expect(rows.dropLast().last?.name == "New host")
        #expect(rows.last?.name == formatted("panel.unknown", 25))
    }

    @Test func systemLabelDoesNotRedirectActivationAndReopensWithoutAX() async {
        let windows = [replica(1)]
        var scans = 0
        let cache = PanelItemCache(lookup: { _, _ in nil }, resolve: { targets, _ in
            scans += 1
            return .init(windows: targets, modules: [1: .display])
        })
        var rows: [PanelItem] = []
        await cache.prepare(windows) { rows = $0 }?.value
        #expect(rows.first?.name == SystemModule.display.name)
        #expect(rows.first?.window == windows.first)
        let warm = cache.prepare(windows) { rows = $0 }
        #expect(warm == nil && scans == 1)
        #expect(rows.first?.window.sourcePID == nil)
    }

    @Test func laterAppEvidenceSupersedesACachedModuleLabel() async {
        let windows = [replica(1), replica(2, x: -70)]
        let icon = NSImage(size: .zero)
        let cache = PanelItemCache(lookup: { pid, _ in
            pid == 42 ? PanelOwner(name: "App", icon: icon) : nil
        }, resolve: { targets, _ in
            if targets.count == 1 { return .init(windows: targets, modules: [1: .display]) }
            return .init(windows: targets, sources: [1: 42])
        })
        var rows: [PanelItem] = []
        await cache.prepare([windows[0]]) { rows = $0 }?.value
        #expect(rows.first?.window.sourcePID == nil)
        await cache.prepare(windows) { rows = $0 }?.value
        #expect(rows.first?.name == "App")
        #expect(rows.first?.window.sourcePID == 42)
    }

    @Test func firstPresentationAndReopenUseRealOwnersAndIcons() async {
        let windows = (1...10).map { replica(UInt32($0), x: CGFloat(-30 * $0)) }
        let icon = NSImage(size: CGSize(width: 18, height: 18))
        var lookups: [pid_t] = []
        var scans = 0
        let cache = PanelItemCache(lookup: { pid, _ in
            lookups.append(pid)
            return pid == 77 ? nil : PanelOwner(name: "App \(pid)", icon: icon)
        }, resolve: { targets, _ in
            scans += 1
            let sources = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, pid_t($0.id)) })
            return .init(windows: targets, sources: sources)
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
        }, resolve: { windows, _ in
            StatusWindow.match([42: .init([cached.frame]), 9: .init([direct.frame])], in: windows)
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
        }, resolve: { targets, _ in
            scans.append(targets.map(\.id))
            return .init(windows: targets, sources: Dictionary(uniqueKeysWithValues: targets.map { ($0.id, source) }))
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
        let cache = PanelItemCache(lookup: { _, _ in nil }, resolve: { windows, _ in .init(windows: windows) })
        let pending = cache.prepare([replica(1)]) { _ in delivered = true }
        pending?.cancel()
        await pending?.value
        #expect(!delivered)
    }

    @Test func onlyUnidentifiedReplicasGetNumberedFallbacks() async {
        let icon = NSImage(size: .zero)
        let cache = PanelItemCache(lookup: { pid, _ in
            pid == 1 ? PanelOwner(name: "Resolved", icon: icon) : nil
        }, resolve: { windows, _ in .init(windows: windows, sources: [1: 1]) })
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
        }, resolve: { windows, _ in
            Issue.record("Unexpected AX scan")
            return .init(windows: windows)
        })
        var windows = [replica(1), replica(2)]
        windows[0].ownerName = "Direct"
        windows[1].ownerName = "Direct"
        var rows: [PanelItem] = []
        let task = cache.prepare(windows) { rows = $0 }
        #expect(task == nil)
        #expect(rows.map(\.name) == ["Direct", "Direct"])
        #expect(lookups == 1)
    }

    @Test func visibleReplicaSurvivesFailedRefreshInBothLayoutsUntilItsAppQuits() async throws {
        let fallback = NSImage(size: CGSize(width: 18, height: 18))
        let cache = PanelItemCache(lookup: { pid, _ in
            pid == 42 ? PanelOwner(name: "Source", icon: fallback) : nil
        }, resolve: { windows, _ in .init(windows: windows, sources: [1: 42]) })
        let visible = StatusWindow(id: 1, pid: 77, frame: CGRect(x: 1200, y: 0, width: 24, height: 24),
                                   onScreen: true)
        let folded = replica(1)
        let context = try #require(CGContext(data: nil, width: 36, height: 36, bitsPerComponent: 8,
                                             bytesPerRow: 144, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor.white)
        context.fill(CGRect(x: 10, y: 8, width: 16, height: 20))
        let image = try #require(context.makeImage())
        let glyph = try #require(StatusSnapshots.thumbnail(image))
        cache.snapshotter = StatusSnapshots(permitted: { true }, capture: { targets, output in
            #expect(targets == [visible])
            output.yield((visible.id, glyph))
            // A stalled second capture must not hold up the first result.
            try? await Task.sleep(for: .seconds(5))
        })
        let started = ContinuousClock.now
        await cache.prefetch([visible, replica(2)])
        #expect(ContinuousClock.now - started < .seconds(2))
        cache.reconcile([folded])
        var items: [PanelItem] = []
        await cache.prepare([folded]) { items = $0 }?.value
        let target = try #require(items.first?.window)
        #expect(target.sourcePID == 42)
        let plan = cache.snapshots(for: [target], permitted: true)
        let icon = try #require(plan.images[1])
        #expect(plan.missing.isEmpty && icon.isTemplate)
        let later = ContinuousClock.now + .seconds(30)
        let stale = cache.snapshots(for: [target], permitted: true, now: later)
        #expect(stale.images[1] === icon && stale.missing == [target])
        cache.record([:], for: stale.missing, now: later)
        for layout in [ExpansionLayout.list, .bar] {
            var options = ExpansionPreferences()
            options.layout = layout
            let retry = cache.snapshots(for: [target], permitted: true, now: later + .seconds(1))
            let model = PanelModel(options: options, items: items, snapshots: retry.images,
                                   accessibility: true, unavailable: false)
            #expect(retry.missing.isEmpty)
            #expect(model.items[0].name == "Source")
            #expect(model.icon(0).image === icon)
            #expect(model.icon(0).width == (layout == .list ? 20 : 28))
        }
        cache.invalidate(pid: 42)
        #expect(cache.snapshots(for: [target], permitted: true).images.isEmpty)
    }

    @Test func deniedRecordingNeverEntersTheCaptureBackend() async {
        let window = StatusWindow(id: 1, pid: 77, frame: CGRect(x: 1100, y: 0, width: 24, height: 24),
                                  onScreen: true)
        let icon = NSImage(size: CGSize(width: 18, height: 18))
        let cache = PanelItemCache(lookup: { _, _ in PanelOwner(name: "Direct", icon: icon) },
                                   resolve: { windows, _ in .init(windows: windows) })
        cache.snapshotter = StatusSnapshots(permitted: { false }, capture: { _, _ in
            Issue.record("ScreenCaptureKit reached without permission")
        })
        await cache.prefetch([window])
        var items: [PanelItem] = []
        _ = cache.prepare([window]) { items = $0 }
        let plan = cache.snapshots(for: [window], permitted: cache.snapshotter.permitted())
        #expect(plan.images.isEmpty && plan.missing.isEmpty)
        let model = PanelModel(options: ExpansionPreferences(), items: items, snapshots: plan.images,
                               accessibility: true, unavailable: false)
        #expect(model.icon(0).image === icon)
        for await _ in cache.snapshotter.load([window], timeout: .seconds(1)) {
            Issue.record("Unexpected image")
        }
    }

    @Test func thumbnailsAreBoundedAndRespectRefreshAndRevocation() {
        let icon = NSImage(size: .zero)
        let cache = PanelItemCache(lookup: { _, _ in PanelOwner(name: "Direct", icon: icon) },
                                   resolve: { windows, _ in .init(windows: windows) })
        let windows = (1...70).map { replica(UInt32($0)) }
        let start = ContinuousClock.now
        _ = cache.prepare(windows) { _ in }
        cache.record(Dictionary(uniqueKeysWithValues: windows.map { ($0.id, icon) }), for: windows, now: start)
        let warm = cache.snapshots(for: windows, permitted: true, now: start + .seconds(1))
        #expect(warm.images.count == 64)
        #expect(warm.missing.isEmpty)
        let expired = cache.snapshots(for: windows, permitted: true, now: start + .seconds(6))
        #expect(expired.images.count == 64)
        #expect(expired.missing == Array(windows.prefix(64)))
        let denied = cache.snapshots(for: windows, permitted: false)
        #expect(denied.images.isEmpty)
        #expect(denied.missing.isEmpty)
        let restored = cache.snapshots(for: windows, permitted: true)
        #expect(restored.images.isEmpty && restored.missing == expired.missing)
    }
}

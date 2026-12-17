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

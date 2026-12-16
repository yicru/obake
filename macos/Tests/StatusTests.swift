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

    @Test func orderedOutWindowsMustMatchBothOwnerAndID() {
        let originals = [item(1, 1200, visible: true), item(2, 1170, visible: true)]
        let windows = [item(1, 1200), item(2, 1170, pid: 21), item(3, 1140)]
        #expect(StatusWindow.hidden(in: windows, divider: divider, display: screen,
                                    beforeFolding: originals, ownPID: 42).map(\.id) == [1])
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

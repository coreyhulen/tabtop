// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class KeepTopTests: DeskTestCase {
    private let area = DisplayArea(id: "ext", bounds: CGRect(x: 0, y: 0, width: 2560, height: 1440), usable: CGRect(x: 0, y: 25, width: 2560, height: 1415)).reservingStrip()

    private func tiled(_ count: Int = 1, _ prepare: (FakeMac) -> Void = { _ in }) -> (FakeMac, Desk) {
        let mac = FakeMac([area])
        for id in 1...count { mac.add(WindowID(id), "vm\(id)", CGRect(x: 100 * id, y: 200, width: 900, height: 700)) }
        prepare(mac)
        var desk = start(mac, [area])
        desk.setLayout(.even, of: desk.workspaces.strips[0].activeID)
        mac.run(&desk, now: 1)
        return (mac, desk)
    }

    private func settle(_ desk: inout Desk, _ mac: FakeMac, rounds: Int = 20, from now: TimeInterval = 2, each: () -> Void = {}) {
        for step in 0..<rounds {
            each()
            let time = now + Double(step) * 0.1
            if observe(&desk, mac, now: time).needsPlan { mac.run(&desk, focusing: false, now: time) }
        }
    }

    func testAWindowThatGrowsUpwardLaterKeepsItsTopBelowTheStrip() {
        var (mac, desk) = tiled()
        mac.ownHeight = [1: 1442]
        var grown = 0
        settle(&desk, mac) {
            if mac.frames[1]!.height != 1442 { mac.applyOwnHeightsKeepingTheBottom(); grown += 1 }
        }
        XCTAssertEqual(mac.frames[1], CGRect(x: 0, y: area.usable.minY, width: 2560, height: 1442))
        XCTAssertEqual(grown, 2)
    }

    func testALateOldSizeIsReplacedByTheRightOne() {
        var (mac, desk) = tiled()
        mac.ownHeight = [1: 1442]
        mac.applyOwnHeightsKeepingTheBottom()
        settle(&desk, mac)
        XCTAssertEqual(mac.frames[1], area.usable)
    }

    func testAnAppThatAlwaysMovesUpIsNotFoughtForever() {
        var (mac, desk) = tiled()
        mac.ownHeight = [1: 1442]
        let before = mac.moves
        settle(&desk, mac) { mac.applyOwnHeightsKeepingTheBottom() }
        XCTAssertLessThanOrEqual(mac.moves - before, 3)
    }

    func testAWindowThatKeepsItsBottomWhileSizingIsMovedDownOnce() {
        let (mac, desk) = tiled { mac in
            mac.smallest[1] = CGSize(width: 800, height: 1442)
            mac.ignoresPositionAfterSizing = [1]
        }
        XCTAssertEqual(mac.frames[1]!.minY, area.usable.minY)
        XCTAssertEqual(mac.frames[1]!.height, 1442)
        XCTAssertLessThanOrEqual(mac.moves, 4)
        XCTAssertFalse(desk.hasUnfinishedMoves)
    }

    func testARefusedHeightOverflowsAtTheBottom() {
        var (mac, desk) = tiled(2) { $0.smallest[1] = CGSize(width: 800, height: 1500) }
        settle(&desk, mac)
        XCTAssertEqual(mac.frames[1]!.minY, area.usable.minY)
        XCTAssertEqual(mac.frames[2]!, CGRect(x: 1280, y: area.usable.minY, width: 1280, height: area.usable.height))
    }

    func testAFixedShapeKeepsItsTop() {
        for ratio: CGFloat in [0.5, 1, 16.0 / 9] {
            var (mac, desk) = tiled(2) { $0.aspect[1] = ratio; $0.ignoresPositionAfterSizing = [1] }
            settle(&desk, mac)
            XCTAssertEqual(mac.frames[1]!.minY, area.usable.minY, "\(ratio)")
            XCTAssertFalse(desk.hasUnfinishedMoves)
            let moves = mac.moves
            settle(&desk, mac, from: 30)
            XCTAssertEqual(mac.moves, moves, "\(ratio)")
        }
    }

    func testChangingTheLayoutAsksForTheNewSizeAgain() {
        var (mac, desk) = tiled(2)
        mac.ownHeight = [1: 1442]
        settle(&desk, mac) { if mac.frames[1]!.height != 1442 { mac.applyOwnHeightsKeepingTheBottom() } }
        mac.ownHeight = [:]
        desk.setGap(8, of: desk.workspaces.strips[0].activeID)
        mac.run(&desk, now: 40)
        XCTAssertEqual(mac.frames[1]!, CGRect(x: 8, y: area.usable.minY + 8, width: 1268, height: area.usable.height - 16))
    }
}

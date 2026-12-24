// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class GapTests: DeskTestCase {
    private func tiled(_ count: WindowID, _ kind: LayoutKind) -> (mac: FakeMac, desk: Desk, tab: TabID) {
        let mac = FakeMac([external])
        for id in 1...count { mac.add(id, "app\(id)", CGRect(x: CGFloat(id) * 100, y: 200, width: 900, height: 700)) }
        var desk = start(mac, [external])
        let tab = desk.active()
        desk.setLayout(kind, of: tab)
        mac.run(&desk, now: 1)
        return (mac, desk, tab)
    }

    func testEveryGapStepShowsAtOnceInEveryTiledLayout() {
        for kind in [LayoutKind.even, .widePlusTwo, .grid] {
            for count in 1...WindowID(kind.capacity) {
                let (mac, start, tab) = tiled(count, kind)
                var desk = start
                let plain = mac.frames
                for gap: CGFloat in [4, 8, 12, 8, 4, 0] {
                    let note = "\(kind) \(count) windows, gap \(gap)"
                    desk.setGap(gap, of: tab)
                    mac.run(&desk, focusing: false, now: 2)
                    let frames = Array(mac.frames.values) + desk.preview(of: tab)!.emptyAreas.map(\.frame)
                    let room = external.usable.insetBy(dx: gap, dy: gap)
                    XCTAssertEqual(frames.dropFirst().reduce(frames[0]) { $0.union($1) }, room, note)
                    for a in frames {
                        let after = frames.filter { $0.minX >= a.maxX && $0.minY < a.maxY && $0.maxY > a.minY }.map { $0.minX - a.maxX }
                        if let nearest = after.min() { XCTAssertEqual(nearest, gap, note) }
                        let below = frames.filter { $0.minY >= a.maxY && $0.minX < a.maxX && $0.maxX > a.minX }.map { $0.minY - a.maxY }
                        if let nearest = below.min() { XCTAssertEqual(nearest, gap, note) }
                    }
                    XCTAssertTrue(desk.plan(focusing: false, now: 3).isEmpty, note)
                }
                XCTAssertEqual(mac.frames, plain)
            }
        }
    }

    func testMaximizedWindowIgnoresTheGap() {
        let (mac, start, tab) = tiled(2, .even)
        var desk = start
        desk.setGap(12, of: tab)
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 2)
        desk.toggleMaximized()
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[1], external.usable)
    }

    func testEveningOutASmallDifferenceMovesTheBorder() {
        let (mac, start, tab) = tiled(2, .even)
        var desk = start
        let before = mac.frames
        for width: CGFloat in [1290, 1282] {
            mac.frames[1]!.size.width = width
            XCTAssertTrue(desk.dragging(1, at: mac.frames[1]!, version: desk.records[1]!.version))
            mac.run(&desk, focusing: false, now: 2)
        }
        _ = observe(&desk, mac, byUser: true, now: 3)
        mac.run(&desk, focusing: false, now: 3)
        XCTAssertEqual(mac.frames[2]!.minX, 1282)
        desk.evenOut(tab)
        mac.run(&desk, focusing: false, now: 4)
        XCTAssertEqual(mac.frames, before)
    }

    func testAppsThatRoundTheirSizeAreNotSentMovesForever() {
        let (mac, start, tab) = tiled(3, .even)
        var desk = start
        mac.sizeStep[2] = 7
        desk.setGap(4, of: tab)
        mac.run(&desk, focusing: false, now: 2)
        let moves = mac.moves
        for step in 0..<10 {
            _ = observe(&desk, mac, now: 3 + Double(step))
            mac.run(&desk, focusing: false, now: 3 + Double(step))
        }
        XCTAssertEqual(mac.moves, moves)
    }
}

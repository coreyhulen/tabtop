// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class LayoutHistoryTests: DeskTestCase {
    private var mac = FakeMac([])
    private var history = LayoutHistory()
    private var now: TimeInterval = 10

    private func settle(_ desk: inout Desk) {
        now += 20
        mac.run(&desk, focusing: false, now: now)
    }

    private func edit(_ desk: inout Desk, step: UUID? = nil, _ change: (inout LayoutDraft, LayoutPreview) -> Void) {
        let tab = desk.workspaces.strips[0].tabs[0].id
        var draft = LayoutDraft(tab: tab)
        change(&draft, desk.preview(of: tab)!)
        let before = desk
        desk = draft.applied(to: desk).desk
        history.record(from: before, to: desk, step: step)
        settle(&desk)
    }

    private func opened(_ count: WindowID) -> Desk {
        mac = FakeMac([external])
        history = LayoutHistory()
        for id in 1...count { mac.add(id, "app\(id)", CGRect(x: CGFloat(id) * 100, y: 200, width: 900, height: 700)) }
        var desk = start(mac, [external])
        desk.setLayout(.even, of: desk.workspaces.strips[0].tabs[0].id)
        settle(&desk)
        return desk
    }

    func testUndoPutsTheRealWindowsBack() throws {
        var desk = opened(3)
        let start = mac.frames
        edit(&desk) { $0.choose(.largeLeft, from: $1) }
        let large = mac.frames
        edit(&desk) { $0.float(2, from: $1) }
        XCTAssertNotEqual(mac.frames, large)
        desk = try history.undo(on: desk)
        settle(&desk)
        XCTAssertEqual(mac.frames, large)
        desk = try history.undo(on: desk)
        settle(&desk)
        XCTAssertEqual(mac.frames, start)
        XCTAssertThrowsError(try history.undo(on: desk))
    }

    func testAWindowThatOpenedSinceStaysAfterUndo() throws {
        var desk = opened(2)
        let tab = desk.workspaces.strips[0].tabs[0].id
        edit(&desk) { $0.choose(.rows, from: $1) }
        mac.add(9, "app9", CGRect(x: 50, y: 200, width: 900, height: 700))
        _ = observe(&desk, mac, .opened, now: now)
        desk.moveByHand(9, to: tab)
        settle(&desk)
        XCTAssertTrue(desk.workspaces.windows(in: tab).contains(9))
        XCTAssertTrue(history.canUndo(on: desk))
        desk = try history.undo(on: desk)
        XCTAssertEqual(desk.workspaces.layout(of: tab).kind, .even)
        XCTAssertTrue(desk.workspaces.windows(in: tab).contains(9))
    }

    func testStepsOfOneGestureMergeAndOldOnesAreDropped() throws {
        var desk = opened(2)
        let tab = desk.workspaces.strips[0].tabs[0].id
        let gesture = UUID()
        let gap = desk.workspaces.layout(of: tab).gap
        for gap in [2, 4, 6] { edit(&desk, step: gesture) { draft, _ in draft.gap = CGFloat(gap) } }
        desk = try history.undo(on: desk)
        XCTAssertEqual(desk.workspaces.layout(of: tab).gap, gap)
        XCTAssertFalse(history.canUndo(on: desk))
        for gap in 0...LayoutHistory.limit { edit(&desk) { draft, _ in draft.gap = CGFloat(gap + 10) } }
        for _ in 0..<LayoutHistory.limit { desk = try history.undo(on: desk) }
        XCTAssertFalse(history.canUndo(on: desk))
        XCTAssertEqual(desk.workspaces.layout(of: tab).gap, 10)
    }
}

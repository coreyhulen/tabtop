// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class DeskLayoutTests: DeskTestCase {
    private func tiled(_ count: WindowID, _ kind: LayoutKind = .even) -> (mac: FakeMac, desk: Desk, tab: TabID) {
        let mac = FakeMac([external])
        for id in 1...count { mac.add(id, "app\(id)", CGRect(x: CGFloat(id) * 100, y: 200, width: 900, height: 700)) }
        var desk = start(mac, [external])
        let tab = desk.workspaces.strips[0].activeID
        focus(1, &desk)
        desk.setLayout(kind, of: tab)
        mac.run(&desk, now: 1)
        return (mac, desk, tab)
    }

    private func focus(_ id: WindowID, _ desk: inout Desk) { _ = desk.focusChanged(to: id, previousIsGone: false, now: 1) }

    private func widths(_ mac: FakeMac) -> [CGFloat] { mac.frames.sorted { $0.key < $1.key }.map(\.value.width) }

    func testEveryTabUsesEvenColumnsByDefault() {
        var desk = Desk(displays: [external])
        for tab in desk.workspaces.allTabs where !desk.workspaces.isOther(tab) { XCTAssertEqual(desk.workspaces.layout(of: tab).kind, .even) }
        let added = desk.workspaces.addTab()!
        XCTAssertEqual(desk.workspaces.layout(of: added).kind, .even)
    }

    func testSavedStateFromTheVersionBeforeLayoutsLoadsAsEvenColumns() throws {
        let (mac, desk, tab) = tiled(2)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(desk.saved)) as? [String: Any])
        var workspaces = try XCTUnwrap(json["workspaces"] as? [String: Any])
        XCTAssertNotNil(workspaces.removeValue(forKey: "layouts"))
        json["workspaces"] = workspaces
        let old = try JSONDecoder().decode(SavedDesk.self, from: JSONSerialization.data(withJSONObject: json))
        let again = start(mac, [external], saved: old)
        XCTAssertEqual(again.workspaces.layout(of: tab).kind, .even)
        XCTAssertEqual(widths(mac), [1280, 1280])
        XCTAssertEqual(again.workspaces.windows(in: tab), [1, 2])
    }

    func testStoredFreeLayoutsSwitchToEvenColumnsOnlyOnce() throws {
        let (mac, first, tab) = tiled(2, .free)
        var desk = first
        desk.setGap(8, of: tab)
        let closed = desk.addFreeTab()
        desk.workspaces.close(closed, into: tab)
        desk.workspaces.select(tab)
        mac.run(&desk, now: 2)
        let originals = mac.frames
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(desk.saved)) as? [String: Any])
        var workspaces = try XCTUnwrap(json["workspaces"] as? [String: Any])
        XCTAssertNotNil(workspaces.removeValue(forKey: "hasEvenDefault"))
        json["workspaces"] = workspaces
        let old = try JSONDecoder().decode(SavedDesk.self, from: JSONSerialization.data(withJSONObject: json))

        var switched = start(mac, [external], saved: old)
        for id in switched.workspaces.allTabs where !switched.workspaces.isOther(id) { XCTAssertEqual(switched.workspaces.layout(of: id).kind, .even) }
        XCTAssertEqual(switched.workspaces.layout(of: tab).gap, 8)
        XCTAssertEqual(widths(mac), [1268, 1268])
        let journal = switched.journal()
        let tiles = mac.frames
        for order in switched.restoreOrders() { _ = mac.apply(order) }
        XCTAssertEqual(mac.frames, originals)

        mac.frames = tiles
        let afterCrash = start(mac, [external], saved: switched.saved, journal: journal)
        for order in afterCrash.restoreOrders() { _ = mac.apply(order) }
        XCTAssertEqual(mac.frames, originals)

        XCTAssertEqual(switched.workspaces.reopen(), closed)
        XCTAssertEqual(switched.workspaces.layout(of: closed).kind, .even)
        switched.setLayout(.free, of: tab)
        let saved = try JSONDecoder().decode(SavedDesk.self, from: JSONEncoder().encode(switched.saved))
        let again = start(mac, [external], saved: saved)
        XCTAssertEqual(again.workspaces.layout(of: tab).kind, .free)
        XCTAssertEqual(again.workspaces.layout(of: closed).kind, .even)
    }

    func testTilesFillTheAreaBelowTheStripAndQuitRestoresOriginals() {
        let (mac, desk, _) = tiled(4)
        XCTAssertEqual(widths(mac), [640, 640, 640, 640])
        XCTAssertTrue(mac.frames.values.allSatisfy { $0.minY == external.usable.minY && $0.height == external.usable.height })
        for order in desk.restoreOrders() { _ = mac.apply(order) }
        XCTAssertEqual(mac.frames[3], CGRect(x: 300, y: 200, width: 900, height: 700))
    }

    func testNothingIsSentWhenNothingChanged() {
        let (mac, start, _) = tiled(4)
        var desk = start
        let moves = mac.moves
        for step in 0..<5 {
            XCTAssertEqual(observe(&desk, mac, now: 5 + Double(step)), Outcome())
            mac.run(&desk, focusing: false, now: 5 + Double(step))
        }
        XCTAssertEqual(mac.moves, moves)
    }

    func testSizeIsSentOnlyWhenItChanges() {
        let (mac, start, tab) = tiled(2)
        var desk = start
        let other = desk.addFreeTab()
        mac.run(&desk, now: 2)
        XCTAssertNotEqual(tab, other)
        desk.workspaces.select(tab)
        XCTAssertTrue(desk.plan(focusing: false, now: 3).shows.allSatisfy { $0.size == nil })
    }

    func testHiddenTabIsLaidOutBeforeItIsShown() {
        let (mac, start, tab) = tiled(3)
        var desk = start
        _ = desk.addFreeTab()
        mac.run(&desk, now: 2)
        mac.frames[3] = nil
        _ = desk.remove([3], now: 3)
        let moves = mac.moves
        mac.run(&desk, focusing: false, now: 3)
        XCTAssertEqual(mac.moves, moves)
        desk.workspaces.select(tab)
        mac.run(&desk, now: 4)
        XCTAssertEqual(widths(mac), [1280, 1280])
        check(desk, mac)
    }

    func testOpeningClosingMinimizingAndHidingReflow() {
        let (mac, start, tab) = tiled(2)
        var desk = start
        desk.assignApp("app3", to: tab)
        mac.add(3, "app3", small)
        _ = observe(&desk, mac, .opened, now: 2)
        mac.run(&desk, now: 2)
        XCTAssertEqual(widths(mac), [853, 854, 853])
        mac.minimized = [2]
        XCTAssertTrue(observe(&desk, mac, now: 3).needsPlan)
        mac.run(&desk, now: 3)
        XCTAssertEqual([mac.frames[1]!.width, mac.frames[3]!.width], [1280, 1280])
        mac.minimized = []
        XCTAssertTrue(observe(&desk, mac, now: 4).needsPlan)
        mac.run(&desk, now: 4)
        XCTAssertEqual(widths(mac), [853, 854, 853])
        XCTAssertTrue(desk.setHidden(pid: mac.owners[1]!.pid, true, now: 5).needsPlan)
        mac.run(&desk, now: 5)
        XCTAssertEqual([mac.frames[2]!.width, mac.frames[3]!.width], [1280, 1280])
        XCTAssertTrue(desk.setHidden(pid: mac.owners[1]!.pid, false, now: 6).needsPlan)
        mac.frames[2] = nil
        _ = desk.remove([2], now: 7)
        mac.run(&desk, now: 7)
        XCTAssertEqual(widths(mac), [1280, 1280])
    }

    func testMaximizeCoversTheAreaAndSurvivesTabSwitches() {
        let (mac, start, tab) = tiled(3)
        var desk = start
        focus(2, &desk)
        desk.toggleMaximized()
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[2], external.usable)
        XCTAssertEqual(mac.frames[1]!.width, 853)
        _ = desk.addFreeTab()
        mac.run(&desk, now: 3)
        desk.workspaces.select(tab)
        mac.run(&desk, now: 4)
        XCTAssertEqual(mac.frames[2], external.usable)
        focus(2, &desk)
        desk.toggleMaximized()
        mac.run(&desk, now: 5)
        XCTAssertEqual(widths(mac), [853, 854, 853])
    }

    func testMaximizeInAFreeTabReturnsTheOldFrame() {
        let (mac, start, tab) = tiled(2, .free)
        var desk = start
        let before = mac.frames
        focus(2, &desk)
        desk.toggleMaximized()
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[2], external.usable)
        focus(2, &desk)
        desk.toggleMaximized()
        mac.run(&desk, now: 3)
        XCTAssertEqual(mac.frames, before)
        XCTAssertEqual(desk.workspaces.layout(of: tab).kind, .free)
    }

    func testFloatReturnsToItsSlotAndRemembersItsSize() {
        let (mac, start, tab) = tiled(3)
        var desk = start
        let tiles = mac.frames
        focus(2, &desk)
        desk.toggleFloating()
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[2], CGRect(x: 200, y: 200, width: 900, height: 700))
        XCTAssertEqual(mac.frames[1]!.width, 1280)
        let placed = CGRect(x: 500, y: 300, width: 700, height: 500)
        mac.frames[2] = placed
        _ = observe(&desk, mac, byUser: true, now: 3)
        desk.toggleFloating()
        mac.run(&desk, now: 4)
        XCTAssertEqual(mac.frames, tiles)
        desk.toggleFloating()
        mac.run(&desk, now: 5)
        XCTAssertEqual(mac.frames[2], placed)
        XCTAssertEqual(desk.workspaces.layout(of: tab).floating, [2])
    }

    func testNewWindowFloatsCenteredAndCanBeSetToFloat() {
        let (mac, start, tab) = tiled(2)
        var desk = start
        desk.setTilesNewWindows(false, of: tab)
        desk.assignApp("app3", to: tab)
        mac.add(3, "app3", small)
        _ = observe(&desk, mac, .opened, now: 2)
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[3], small)
        XCTAssertEqual(mac.frames[1]!.width, 1280)
    }

    func testFixedSizeWindowsAlwaysFloat() {
        let mac = FakeMac([external])
        mac.add(1, "a", big)
        mac.add(2, "b", small)
        mac.fixedSize = [2]
        var desk = start(mac, [external])
        desk.setLayout(.even, of: desk.workspaces.strips[0].activeID)
        mac.run(&desk, now: 1)
        XCTAssertEqual(mac.frames[1], external.usable)
        XCTAssertEqual(mac.frames[2], small)
    }

    func testAppWithAMinimumSizeGetsItWithoutALoop() {
        let (mac, start, tab) = tiled(4, .free)
        var desk = start
        mac.smallest[2] = CGSize(width: 1000, height: 400)
        desk.setLayout(.even, of: tab)
        mac.run(&desk, now: 2)
        XCTAssertEqual(widths(mac), [520, 1000, 520, 520])
        let moves = mac.moves
        for step in 0..<10 {
            _ = observe(&desk, mac, now: 3 + Double(step))
            mac.run(&desk, focusing: false, now: 3 + Double(step))
        }
        XCTAssertEqual(mac.moves, moves)
        XCTAssertLessThan(moves, 20)
    }

    func testImpossibleMinimumsSettle() {
        let (mac, start, tab) = tiled(3, .free)
        var desk = start
        for id: WindowID in 1...3 { mac.smallest[id] = CGSize(width: 1400, height: 400) }
        desk.setLayout(.even, of: tab)
        mac.run(&desk, now: 2)
        XCTAssertFalse(desk.hasUnfinishedMoves)
        XCTAssertLessThan(mac.moves, 20)
    }

    func testAppThatMovesItsOwnTileIsNotFoughtForever() {
        let (mac, start, _) = tiled(2)
        var desk = start
        var corrections = 0
        for step in 0..<20 {
            mac.frames[1] = small
            if observe(&desk, mac, now: 2 + Double(step) * 0.1).needsPlan {
                corrections += 1
                mac.run(&desk, focusing: false, now: 2 + Double(step) * 0.1)
            }
        }
        XCTAssertEqual(corrections, 3)
        XCTAssertEqual(mac.frames[2]!.width, 1280)
    }

    func testDraggingABorderResizesTheNeighborLiveAndRemembersIt() {
        let (mac, start, tab) = tiled(2)
        var desk = start
        for width in stride(from: 1290, through: 1600, by: 10) {
            mac.frames[1]!.size.width = CGFloat(width)
            XCTAssertTrue(desk.dragging(1, at: mac.frames[1]!, version: desk.records[1]!.version))
            let plan = desk.plan(focusing: false, now: 2)
            XCTAssertFalse(plan.shows.contains { $0.window == 1 })
            for order in plan.shows { _ = desk.confirm(order, landed: mac.apply(order), asShown: true) }
            XCTAssertEqual(mac.frames[2]!.minX, CGFloat(width), accuracy: 1)
        }
        _ = observe(&desk, mac, byUser: true, now: 3)
        mac.run(&desk, focusing: false, now: 3)
        XCTAssertNil(desk.draggedWindow)
        XCTAssertEqual(widths(mac), [1600, 960])
        _ = desk.addFreeTab()
        mac.run(&desk, now: 4)
        desk.workspaces.select(tab)
        mac.run(&desk, now: 5)
        XCTAssertEqual(widths(mac), [1600, 960])
        desk.evenOut(tab)
        mac.run(&desk, now: 6)
        XCTAssertEqual(widths(mac), [1280, 1280])
    }

    func testMovingATileIsNotTreatedAsABorderDrag() {
        let (mac, start, _) = tiled(2)
        var desk = start
        XCTAssertFalse(desk.dragging(1, at: mac.frames[1]!.offsetBy(dx: 300, dy: 0), version: desk.records[1]!.version))
        XCTAssertFalse(desk.dragging(1, at: small, version: -1))
        XCTAssertNil(desk.draggedWindow)
    }

    func testDroppingATileSwapsOrSnapsBack() {
        let (mac, start, _) = tiled(3)
        var desk = start
        let before = mac.frames
        mac.frames[1] = before[1]!.offsetBy(dx: 1700, dy: 40)
        _ = observe(&desk, mac, byUser: true, now: 2)
        mac.run(&desk, focusing: false, now: 2)
        XCTAssertEqual(mac.frames[1], before[3])
        XCTAssertEqual(mac.frames[3], before[1])
        mac.frames[2] = before[2]!.offsetBy(dx: 60, dy: 30)
        _ = observe(&desk, mac, byUser: true, now: 3)
        mac.run(&desk, focusing: false, now: 3)
        XCTAssertEqual(mac.frames[2], before[2])
    }

    func testDroppingATileOnAnEmptyAreaMovesItThere() {
        let (mac, start, tab) = tiled(1, .halves)
        var desk = start
        let left = mac.frames[1]!
        XCTAssertEqual(left.width, external.usable.width / 2)
        mac.frames[1] = left.offsetBy(dx: 1000, dy: 40)
        _ = observe(&desk, mac, byUser: true, now: 2)
        mac.run(&desk, focusing: false, now: 2)
        XCTAssertEqual(mac.frames[1], left.offsetBy(dx: left.width, dy: 0))
        XCTAssertEqual(desk.workspaces.layout(of: tab).slots, [[], [1]])
        mac.run(&desk, now: 3)
        XCTAssertEqual(desk.workspaces.layout(of: tab).slots, [[], [1]])
    }

    func testSwappingTowardAnEmptyAreaMovesTheWindowThere() {
        let (mac, start, tab) = tiled(2, .grid)
        var desk = start
        focus(1, &desk)
        desk.swapNeighbor(on: .right)
        desk.swapNeighbor(on: .down)
        mac.run(&desk, focusing: false, now: 2)
        XCTAssertEqual(desk.workspaces.layout(of: tab).slots.flatMap { $0 }.sorted(), [1, 2])
        XCTAssertEqual(desk.preview(of: tab)?.tile(of: 1)?.area, 4)
    }

    func testAFloatingWindowLeavesTheAreaItComesFromEmpty() throws {
        let (mac, start, tab) = tiled(2, .halves)
        var desk = start
        let right = mac.frames[2]
        try desk.perform(.floatWindow(1, true))
        mac.run(&desk, focusing: false, now: 2)
        XCTAssertEqual(mac.frames[2], right)
        XCTAssertEqual(desk.preview(of: tab)?.emptyAreas.map(\.area), [1])
    }

    func testFocusAndSwapByDirectionAndCyclingAStack() throws {
        let (mac, start, _) = tiled(5)
        var desk = start
        try desk.perform(.orderWindows(desk.workspaces.strips[0].activeID, [[1], [2], [3], [4, 5]]))
        mac.run(&desk, focusing: false, now: 1)
        focus(2, &desk)
        XCTAssertEqual(desk.neighbor(on: .right), 3)
        let stack = desk.workspaces.layout(of: desk.workspaces.strips[0].activeID).slots.first { $0.count == 2 }!
        focus(stack[0], &desk)
        XCTAssertEqual(desk.neighbor(on: .down), stack[1])
        XCTAssertEqual(desk.neighbor(on: .up), stack[1])
        XCTAssertEqual(mac.frames[stack[0]], mac.frames[stack[1]])
        focus(2, &desk)
        let place = mac.frames[2]
        desk.swapNeighbor(on: .right)
        mac.run(&desk, now: 3)
        XCTAssertEqual(mac.frames[3], place)
        focus(2, &desk)
        desk.focusNeighbor(on: .left)
        mac.run(&desk, now: 4)
        XCTAssertEqual(mac.focused, 3)
    }

    func testFocusReachesTheOtherDisplay() {
        let mac = FakeMac([external, laptopRight])
        mac.add(1, "a", CGRect(x: 100, y: 500, width: 900, height: 700))
        mac.add(2, "b", CGRect(x: 2700, y: 600, width: 900, height: 600))
        var desk = start(mac, [external, laptopRight])
        focus(1, &desk)
        desk.focusNeighbor(on: .right)
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.focused, 2)
        XCTAssertEqual(desk.workspaces.focusedDisplay, "lap")
    }

    func testRatiosAndTilesFollowDisplaySetups() {
        let (mac, start, tab) = tiled(2)
        var desk = start
        mac.frames[1]!.size.width = 1600
        _ = observe(&desk, mac, byUser: true, now: 2)
        mac.run(&desk, focusing: false, now: 2)
        XCTAssertEqual(widths(mac), [1600, 960])
        let before = mac.frames
        mac.displays = [laptopAlone.bounds]
        desk.displaysChanged(to: [laptopAlone])
        desk.workspaces.select(tab)
        mac.run(&desk, now: 3)
        XCTAssertEqual(widths(mac), [756, 756])
        check(desk, mac)
        mac.displays = [external.bounds]
        desk.displaysChanged(to: [external])
        mac.run(&desk, now: 4)
        XCTAssertEqual(mac.frames, before)
    }

    func testLayoutSurvivesARestart() throws {
        let (mac, first, tab) = tiled(5)
        var desk = first
        focus(3, &desk)
        desk.toggleFloating()
        mac.run(&desk, now: 2)
        let before = mac.frames
        let data = try JSONEncoder().encode(desk.saved)
        for order in desk.restoreOrders() { _ = mac.apply(order) }
        var again = Desk(displays: [external], saved: try JSONDecoder().decode(SavedDesk.self, from: data))
        for info in mac.infos().shuffled() {
            _ = again.observe([info], arrival: .existing, versions: [:], now: 0)
            mac.run(&again, focusing: false, now: 0)
        }
        XCTAssertEqual(again.workspaces.layout(of: tab).slots, desk.workspaces.layout(of: tab).slots)
        XCTAssertEqual(mac.frames, before)
    }

    func testFreeLeavesWindowsWhereTheyAre() {
        let (mac, start, tab) = tiled(3)
        var desk = start
        let before = mac.frames
        desk.setLayout(.free, of: tab)
        mac.run(&desk, focusing: false, now: 2)
        XCTAssertEqual(mac.frames, before)
    }

    func testRandomUseNeverLosesAWindowOrLoops() {
        let (mac, start, tab) = tiled(8)
        var desk = start
        let tabs = [tab, desk.workspaces.addTab()!, desk.workspaces.addTab()!]
        mac.smallest[4] = CGSize(width: 900, height: 300)
        for step in 0..<400 {
            let now = Double(step) * 3
            switch Int.random(in: 0..<11) {
            case 0: desk.workspaces.select(tabs.randomElement()!)
            case 10: desk.toggleFilling()
            case 1: desk.setLayout(LayoutKind.allCases.randomElement()!, of: tabs.randomElement()!)
            case 2: desk.moveByHand(WindowID.random(in: 1...8), to: tabs.randomElement()!)
            case 3: desk.toggleFloating()
            case 4: desk.toggleMaximized()
            case 5: desk.swapNeighbor(on: Side.allCases.randomElement()!)
            case 6: desk.focusNeighbor(on: Side.allCases.randomElement()!)
            case 7: desk.assignApp("app\(Int.random(in: 1...8))", to: tabs.randomElement()!)
            case 8: mac.minimized = Bool.random() ? [WindowID.random(in: 1...8)] : []
            default: desk.setGap(TabLayout.gaps.randomElement()!, of: tabs.randomElement()!)
            }
            _ = observe(&desk, mac, now: now)
            mac.run(&desk, now: now, dropping: 0.3)
        }
        mac.minimized = []
        _ = observe(&desk, mac, now: 5000)
        for step in 0..<4 { mac.run(&desk, now: 5001 + Double(step)) }
        XCTAssertFalse(desk.hasUnfinishedMoves)
        XCTAssertEqual(desk.workspaces.windows.count, 8)
        check(desk, mac)
        XCTAssertTrue(desk.plan(focusing: false, now: 6000).isEmpty)
    }
}

final class AssignmentTests: DeskTestCase {
    private func desk(_ mac: FakeMac) -> (desk: Desk, first: TabID, second: TabID) {
        var desk = start(mac, mac.displays.count == 2 ? [external, laptopRight] : [external])
        let first = desk.workspaces.strips[0].activeID
        let second = desk.addFreeTab(on: "ext")
        desk.workspaces.select(first)
        mac.run(&desk, now: 1)
        return (desk, first, second)
    }

    private func mac(_ displays: [DisplayArea]? = nil) -> FakeMac {
        let mac = FakeMac(displays ?? [external])
        mac.add(1, "code", small)
        mac.add(2, "code", small.offsetBy(dx: 30, dy: 30))
        mac.add(3, "chat", small.offsetBy(dx: 60, dy: 60))
        return mac
    }

    func testAssigningMovesOpenWindowsAtOnceEvenIfPlacedByHand() {
        let mac = mac()
        var (desk, first, second) = desk(mac)
        desk.moveByHand(1, to: first)
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 2)
        desk.assignApp("code", to: second)
        XCTAssertEqual(desk.workspaces.windows, [1: second, 2: second, 3: first])
        XCTAssertEqual(desk.workspaces.strips[0].activeID, first)
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.focused, 3)
        check(desk, mac)
    }

    func testAssigningToTheShownTabJoinsItsLayout() {
        let mac = mac()
        var (desk, first, second) = desk(mac)
        desk.moveByHand(1, to: second)
        desk.moveByHand(2, to: second)
        desk.setLayout(.even, of: first)
        mac.run(&desk, now: 2)
        desk.assignApp("code", to: first)
        mac.run(&desk, now: 3)
        XCTAssertEqual(mac.frames.values.map(\.width).sorted(), [853, 853, 854])
        check(desk, mac)
    }

    func testAssigningBringsWindowsFromAnotherDisplay() {
        let mac = mac([external, laptopRight])
        mac.frames[2] = CGRect(x: 2700, y: 700, width: 900, height: 600)
        var (desk, _, second) = desk(mac)
        XCTAssertEqual(desk.workspaces.strip(holding: desk.workspaces.windows[2]!)?.display, "lap")
        desk.assignApp("code", to: second)
        desk.workspaces.select(second)
        mac.run(&desk, now: 2)
        XCTAssertLessThan(mac.frames[2]!.maxX, 2561)
        check(desk, mac)
    }

    func testAppThatRestoresItsOwnPositionStaysInItsAssignedTab() {
        let mac = mac([external, laptopRight])
        var (desk, first, _) = desk(mac)
        desk.assignApp("code", to: first)
        mac.run(&desk, now: 2)
        mac.frames[1] = CGRect(x: 2700, y: 700, width: 900, height: 600)
        _ = observe(&desk, mac, now: 3)
        mac.run(&desk, focusing: false, now: 3)
        XCTAssertEqual(desk.workspaces.windows[1], first)
        check(desk, mac)
    }

    func testAssigningAnAppWithNoWindowsSavesTheRule() {
        let mac = mac()
        var (desk, _, second) = desk(mac)
        let before = desk.workspaces.windows
        desk.assignApp("music", to: second)
        XCTAssertEqual(desk.workspaces.appRules["music"], second)
        XCTAssertEqual(desk.workspaces.windows, before)
    }

    func testMinimizedAndHiddenWindowsChangeTabQuietly() {
        let mac = mac()
        var (desk, _, second) = desk(mac)
        mac.minimized = [1]
        _ = observe(&desk, mac, now: 2)
        _ = desk.setHidden(pid: mac.owners[3]!.pid, true, now: 2)
        desk.assignApp("code", to: second)
        desk.assignApp("chat", to: second)
        XCTAssertEqual(Set(desk.workspaces.windows.values), [second])
        XCTAssertFalse(desk.plan(focusing: false, now: 3).parks.contains { $0.window == 1 })
        XCTAssertNil(desk.plan(focusing: true, now: 3).focus)
    }

    func testMovedByHandAfterAssignmentStaysPut() {
        let mac = mac()
        var (desk, first, second) = desk(mac)
        desk.assignApp("code", to: second)
        desk.moveByHand(1, to: first)
        mac.run(&desk, now: 2)
        _ = observe(&desk, mac, now: 3)
        XCTAssertEqual(desk.workspaces.windows[1], first)
        let again = start(mac, [external], saved: desk.saved)
        XCTAssertEqual(again.workspaces.windows[1], first)
        XCTAssertEqual(again.workspaces.windows[2], second)
    }

    func testTitleRuleForAnotherTabWins() {
        let mac = mac()
        var (desk, first, second) = desk(mac)
        desk.workspaces.addTitleRule(bundleID: "code", contains: "notes", tab: first)
        var info = mac.infos()[0]
        info.title = "My Notes"
        _ = desk.observe([info], arrival: .existing, versions: [:], now: 100)
        desk.assignApp("code", to: second)
        XCTAssertEqual(desk.workspaces.windows, [1: first, 2: second, 3: first])
    }

    func testNewTitleRuleMovesOpenWindows() {
        let mac = mac()
        var (desk, first, second) = desk(mac)
        desk.moveByHand(1, to: first)
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 50)
        desk.workspaces.addTitleRule(bundleID: "code", contains: "notes", tab: second)
        var info = mac.infos()[0]
        info.title = "My Notes"
        XCTAssertEqual(desk.observe([info], arrival: .existing, versions: [:], now: 100), Outcome())
        let outcome = desk.observe([info], arrival: .existing, versions: [:], sortsTitles: true, now: 101)
        XCTAssertEqual(outcome, Outcome(needsPlan: true, refocus: true))
        XCTAssertEqual(desk.workspaces.windows[1], second)
        XCTAssertEqual(desk.workspaces.strips[0].activeID, first)
    }

    func testUnassigningLeavesWindowsAlone() {
        let mac = mac()
        var (desk, _, second) = desk(mac)
        desk.assignApp("code", to: second)
        desk.assignApp("code", to: nil)
        XCTAssertNil(desk.workspaces.appRules["code"])
        XCTAssertEqual(desk.workspaces.windows[1], second)
    }

    func testRuleBeatsARememberedTabAfterRestart() {
        let mac = mac()
        var (desk, first, second) = desk(mac)
        desk.assignApp("code", to: first)
        desk.workspaces.setAppRule("code", tab: second)
        XCTAssertEqual(desk.workspaces.windows[1], first)
        let again = start(mac, [external], saved: desk.saved)
        XCTAssertEqual(again.workspaces.windows[1], second)
        XCTAssertEqual(again.workspaces.windows[3], first)
    }
}

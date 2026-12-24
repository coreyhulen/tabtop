// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

class PlacementTestCase: DeskTestCase {
    let finder = Workspaces.finder

    func launch(_ id: WindowID, _ bundle: String, at frame: CGRect? = nil, title: String? = nil, _ mac: FakeMac, _ desk: inout Desk,
              now: TimeInterval = 10) {
        mac.add(id, bundle, frame ?? small)
        mac.titles[id] = title
        _ = observe(&desk, mac, .opened, now: now)
        mac.run(&desk, now: now)
    }

    func close(_ id: WindowID, _ mac: FakeMac, _ desk: inout Desk, now: TimeInterval = 11) {
        mac.frames[id] = nil
        _ = desk.remove([id], now: now)
        mac.run(&desk, now: now)
    }

    func restart(_ mac: FakeMac, _ desk: Desk) throws -> Desk {
        start(mac, [external], saved: try JSONDecoder().decode(SavedDesk.self, from: JSONEncoder().encode(desk.saved)))
    }

    func twoTabs(_ displays: [DisplayArea]? = nil) -> (mac: FakeMac, desk: Desk, first: TabID, second: TabID) {
        let displays = displays ?? [external]
        let mac = FakeMac(displays)
        mac.add(1, "a", small)
        mac.add(2, "b", small.offsetBy(dx: 40, dy: 40))
        var desk = start(mac, displays)
        let first = desk.workspaces.strips[0].tabs[0].id
        let second = desk.addFreeTab(on: "ext")
        desk.moveByHand(2, to: second)
        desk.workspaces.select(first)
        mac.run(&desk, now: 1)
        return (mac, desk, first, second)
    }
}

final class FullLayoutTests: PlacementTestCase {
    private func full() -> (mac: FakeMac, desk: Desk, first: TabID, second: TabID) {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        desk.setLayout(.halves, of: first)
        desk.assignApp("c", to: first)
        launch(3, "c", mac, &desk)
        XCTAssertEqual(slots(desk, first), [[1], [3]])
        return (mac, desk, first, second)
    }

    private func slots(_ desk: Desk, _ tab: TabID) -> [[WindowID]] { desk.workspaces.layout(of: tab).slots }

    func testAWindowThatOpensInAFullLayoutFloatsInFrontAndKeepsItsSize() throws {
        let (mac, start, first, _) = full()
        var desk = start
        let before = mac.frames
        launch(4, "c", mac, &desk)
        XCTAssertEqual(slots(desk, first), [[1], [3]])
        XCTAssertTrue(desk.isFloating(4))
        XCTAssertEqual(mac.frames[1], before[1])
        XCTAssertEqual(mac.frames[3], before[3])
        XCTAssertEqual(mac.frames[4]?.size, small.size)
        check(desk, mac)
        let again = try restart(mac, desk)
        XCTAssertEqual(slots(again, first), [[1], [3]])
        XCTAssertTrue(again.isFloating(4))
    }

    func testAWindowDraggedOntoATabWithAFullLayoutFloatsThere() throws {
        let (mac, start, first, second) = full()
        var desk = start
        try desk.perform(.dropWindow(2, .tab(first)))
        mac.run(&desk, now: 12)
        XCTAssertEqual(slots(desk, first), [[1], [3]])
        XCTAssertEqual(desk.workspaces.windows[2], first)
        XCTAssertTrue(desk.isFloating(2))
        XCTAssertEqual(slots(desk, second), [])
        check(desk, mac)
    }

    func testAWindowDroppedOnAPlaceReplacesWhatIsThere() throws {
        let (mac, start, first, _) = full()
        var desk = start
        try desk.perform(.dropWindow(2, .dock(first, slot: 0)))
        mac.run(&desk, now: 12)
        XCTAssertEqual(slots(desk, first), [[2], [3]])
        XCTAssertTrue(desk.isFloating(1))
        check(desk, mac)
    }

    func testPickingASmallerLayoutFloatsTheExtraWindowsAndALargerOneTakesThemBack() throws {
        let (mac, start, first, _) = full()
        var desk = start
        try desk.perform(.setLayout(first, .even))
        launch(4, "c", mac, &desk)
        launch(5, "c", mac, &desk)
        let before = mac.frames
        let order = slots(desk, first)
        XCTAssertEqual(order.map(\.count), [1, 1, 1, 1])
        try desk.perform(.setLayout(first, .rows))
        mac.run(&desk, now: 12)
        XCTAssertEqual(slots(desk, first), Array(order.prefix(2)))
        XCTAssertEqual(desk.workspaces.layout(of: first).floating, Set(order.suffix(2).joined()))
        check(desk, mac)
        var again = try restart(mac, desk)
        try again.perform(.setLayout(first, .even))
        mac.run(&again, now: 13)
        XCTAssertEqual(slots(again, first), order)
        XCTAssertEqual(mac.frames, before)
        check(again, mac)
    }

    func testAWindowFloatedByHandStaysFloatingInALargerLayout() throws {
        let (mac, start, first, _) = full()
        var desk = start
        try desk.perform(.floatWindow(3, true))
        try desk.perform(.setLayout(first, .even))
        mac.run(&desk, now: 12)
        XCTAssertEqual(slots(desk, first), [[1]])
        launch(4, "c", mac, &desk)
        try desk.perform(.setLayout(first, .halves))
        launch(5, "c", mac, &desk)
        try desk.perform(.floatWindow(5, true))
        try desk.perform(.setLayout(first, .grid))
        mac.run(&desk, now: 13)
        XCTAssertEqual(slots(desk, first), [[1], [4]])
    }

    func testPickingASmallerLayoutKeepsAPinnedWindowInTheLayout() throws {
        let (mac, start, first, _) = full()
        var desk = start
        try desk.perform(.setLayout(first, .thirds))
        try desk.perform(.addWindowRule("web", to: first, number: 1))
        try desk.perform(.setRuleArea(.window("web", number: 1), 3))
        launch(11, "web", mac, &desk)
        XCTAssertEqual(slots(desk, first), [[1], [3], [11]])
        try desk.perform(.setLayout(first, .halves))
        mac.run(&desk, now: 12)
        XCTAssertEqual(slots(desk, first), [[1], [11]])
        XCTAssertTrue(desk.isFloating(3))
    }

    func testTilingAFloatingWindowInAFullLayoutReplacesTheOneUsedLast() throws {
        let (mac, start, first, _) = full()
        var desk = start
        launch(4, "c", mac, &desk)
        try desk.perform(.focusWindow(1))
        try desk.perform(.floatWindow(4, false))
        mac.run(&desk, now: 12)
        XCTAssertEqual(slots(desk, first), [[4], [3]])
        XCTAssertTrue(desk.isFloating(1))
        check(desk, mac)
    }

    func testHidingAndMinimizingNeverFloatsAWindow() throws {
        let (mac, start, first, _) = full()
        var desk = start
        var info = desk.records[3]!.info
        info.isMinimized = true
        _ = desk.observe([info], arrival: .existing, versions: [:], now: 12)
        mac.run(&desk, now: 12)
        XCTAssertEqual(slots(desk, first), [[1]])
        info.isMinimized = false
        _ = desk.observe([info], arrival: .existing, versions: [:], now: 13)
        mac.run(&desk, now: 13)
        XCTAssertEqual(slots(desk, first), [[1], [3]])
        XCTAssertFalse(desk.isFloating(3))
    }

    func testTheEditorKeepsTheDraggedOrderAndBringsWindowsBack() throws {
        let (mac, start, first, _) = full()
        var desk = start
        try desk.perform(.setLayout(first, .even))
        launch(4, "c", mac, &desk)
        XCTAssertEqual(slots(desk, first), [[1], [3], [4]])
        var draft = LayoutDraft(tab: first)
        func shown() -> LayoutPreview { draft.applied(to: desk).desk.preview(of: first)! }
        draft.tile(4, .insert(at: 0), from: shown())
        draft.choose(.halves, from: shown())
        XCTAssertEqual(shown().places, [[4], [1]])
        XCTAssertEqual(shown().floating, [3])
        draft.choose(.free, from: shown())
        draft.choose(.thirds, from: shown())
        XCTAssertEqual(shown().places, [[4], [1], [3]])
        XCTAssertEqual(shown().floating, [])
    }

    func testLayoutsSavedWithAStackStillLoad() throws {
        let old = #"{"kind":"halves","gap":0,"tilesNewWindows":true,"slots":[[1],[2,3]],"floating":[],"seats":[],"shares":{}}"#
        let layout = try JSONDecoder().decode(TabLayout.self, from: Data(old.utf8))
        XCTAssertEqual(layout.slots, [[1], [2, 3]])
        XCTAssertNil(layout.crowdedOut)
        XCTAssertNil(layout.stacked)
    }
}

final class OtherTabTests: PlacementTestCase {
    func testUnassignedAppOpensInOtherAndOtherLeavesWhenEmpty() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        XCTAssertFalse(desk.workspaces.showsOther(on: "ext"))
        desk.workspaces.select(second)
        launch(9, "new", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[9], desk.other())
        XCTAssertEqual(desk.active(), desk.other())
        XCTAssertTrue(desk.workspaces.showsOther(on: "ext"))
        XCTAssertEqual(mac.focused, 9)
        check(desk, mac)
        close(9, mac, &desk)
        XCTAssertFalse(desk.workspaces.showsOther(on: "ext"))
        XCTAssertEqual(desk.active(), second)
        XCTAssertNotEqual(desk.active(), first)
        XCTAssertEqual(mac.focused, 2)
        check(desk, mac)
    }

    func testOtherLeavesToANeighborWhenThePreviousTabWasClosed() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        desk.workspaces.select(second)
        launch(9, "new", mac, &desk)
        desk.workspaces.close(second)
        XCTAssertEqual(desk.active(), desk.other())
        close(9, mac, &desk)
        XCTAssertEqual(desk.active(), first)
        check(desk, mac)
    }

    func testFirstLaunchShowsWindowsInOtherInsteadOfHidingThem() {
        let mac = FakeMac([external])
        mac.add(1, finder, small)
        mac.add(2, "a", small)
        let before = mac.frames
        let desk = start(mac, [external], grouped: false)
        XCTAssertEqual(desk.workspaces.windows[2], desk.other())
        XCTAssertEqual(desk.active(), desk.other())
        XCTAssertNotEqual(desk.workspaces.windows[1], desk.other())
        XCTAssertEqual(mac.frames, before)
    }

    func testRestartSortsUnassignedWindowsButKeepsHandPlacedOnes() throws {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        desk.assignApp("b", to: second)
        desk.assignApp("b", to: nil)
        XCTAssertEqual(desk.workspaces.windows[2], second)
        let again = try restart(mac, desk)
        XCTAssertEqual(again.workspaces.windows, [1: first, 2: again.other()])
        XCTAssertEqual(again.active(), first)
        check(again, mac)
    }

    func testRestartWithOtherActiveKeepsItActive() throws {
        let (mac, start, _, _) = twoTabs()
        var desk = start
        launch(9, "new", mac, &desk)
        let again = try restart(mac, desk)
        XCTAssertEqual(again.active(), again.other())
        XCTAssertEqual(again.workspaces.windows[9], again.other())
        check(again, mac)
    }

    func testHandMoveStaysAndAssigningEmptiesOther() throws {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        launch(8, "new", mac, &desk)
        launch(9, "new", mac, &desk)
        desk.moveByHand(8, to: first)
        XCTAssertEqual(try restart(mac, desk).workspaces.windows[8], first)
        desk.assignApp("new", to: second)
        XCTAssertTrue(desk.leaveEmptyOthers())
        mac.run(&desk, now: 12)
        XCTAssertEqual(desk.workspaces.windows(in: second), [2, 8, 9])
        XCTAssertFalse(desk.workspaces.showsOther(on: "ext"))
        desk.assignApp("new", to: nil)
        XCTAssertEqual(desk.workspaces.windows(in: second), [2, 8, 9])
        launch(10, "new", mac, &desk, now: 13)
        XCTAssertEqual(desk.workspaces.windows[10], desk.other())
        check(desk, mac)
    }

    func testOtherCannotBeClosedMovedRenamedOrDuplicated() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        launch(9, "new", mac, &desk)
        let other = desk.other()
        XCTAssertFalse(desk.workspaces.close(other))
        XCTAssertFalse(desk.workspaces.canClose(other))
        desk.workspaces.nudge(other, by: -1)
        desk.workspaces.reorder(other, to: 0)
        desk.workspaces.rename(other, to: "x")
        desk.workspaces.closeOthers(keeping: other)
        desk.workspaces.setAppRule("z", tab: other)
        XCTAssertNil(desk.workspaces.appRules["z"])
        XCTAssertEqual(desk.workspaces.tab(other)?.name, "Other")
        XCTAssertEqual(desk.workspaces.strips[0].tabs.map(\.id), [first, second])
        desk.workspaces.closeToRight(of: first)
        XCTAssertEqual(desk.workspaces.windows[2], first)
        XCTAssertEqual(desk.workspaces.windows[9], other)
        XCTAssertEqual(desk.workspaces.layout(of: other).kind, .free)
    }

    func testShortcutsReachOtherOnlyByLastNextAndPrevious() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        XCTAssertEqual(desk.workspaces.lastTab, second)
        XCTAssertEqual(desk.workspaces.tab(offsetFromActive: -1), second)
        launch(9, "new", mac, &desk)
        XCTAssertEqual(desk.workspaces.lastTab, desk.other())
        XCTAssertNil(desk.workspaces.tabAt(position: 3))
        XCTAssertEqual(desk.workspaces.tab(offsetFromActive: 1), first)
        XCTAssertEqual(desk.workspaces.tab(offsetFromActive: -1), second)
    }

    func testEachDisplayHasItsOwnOtherAndUnpluggingKeepsThemApart() {
        let (mac, start, first, _) = twoTabs([external, laptopRight])
        var desk = start
        launch(8, "x", mac, &desk)
        launch(9, "y", at: CGRect(x: 2700, y: 700, width: 800, height: 600), mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[8], desk.other())
        XCTAssertEqual(desk.workspaces.windows[9], desk.other(on: "lap"))
        XCTAssertEqual(desk.active(on: "lap"), desk.other(on: "lap"))
        desk.workspaces.select(first)
        mac.run(&desk, now: 12)
        let before = mac.frames
        for (step, setup) in [[external], [laptopAlone], [external], [external, laptopRight]].enumerated() {
            mac.displays = setup.map(\.bounds)
            desk.displaysChanged(to: setup)
            mac.run(&desk, now: 20 + Double(step))
            XCTAssertEqual(desk.workspaces.windows.count, 4)
            check(desk, mac, "step \(step)")
            if step == 0 { XCTAssertEqual(desk.workspaces.windows[9], desk.other()) }
        }
        XCTAssertEqual(desk.workspaces.windows[8], desk.other())
        XCTAssertEqual(desk.workspaces.windows[9], desk.other(on: "lap"))
        XCTAssertEqual(desk.active(), first)
        XCTAssertEqual(desk.active(on: "lap"), desk.other(on: "lap"))
        XCTAssertEqual(mac.frames, before)
    }

    func testPickerAssignsAnUnassignedAppAndLeavesOtherRulesAlone() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        launch(9, "new", mac, &desk)
        let third = desk.addFreeTab()
        XCTAssertEqual(desk.pick("new", now: 12), .moved)
        mac.run(&desk, now: 12)
        XCTAssertEqual(desk.workspaces.appRules["new"], third)
        XCTAssertEqual(mac.focused, 9)
        XCTAssertFalse(desk.workspaces.showsOther(on: "ext"))
        XCTAssertEqual(desk.pick("closed", now: 13), .launch)
        XCTAssertEqual(desk.workspaces.appRules["closed"], third)

        desk.workspaces.select(first)
        XCTAssertEqual(desk.pick("new", now: 14), .openWindow)
        XCTAssertTrue(desk.isExpecting("new"))
        XCTAssertTrue(desk.bringLastUsed("new"))
        XCTAssertFalse(desk.isExpecting("new"))
        XCTAssertEqual(desk.workspaces.windows[9], first)
        XCTAssertEqual(desk.workspaces.appRules["new"], third)

        desk.workspaces.select(second)
        XCTAssertEqual(desk.pick("new", now: 15), .openWindow)
        launch(10, "new", mac, &desk, now: 16)
        XCTAssertEqual(desk.workspaces.windows[10], second)
        XCTAssertFalse(desk.isExpecting("new"))
        XCTAssertEqual(desk.pick("new", now: 17), .openWindow)
        mac.add(11, "new", small)
        XCTAssertTrue(observe(&desk, mac, .opened, now: 18).refocus)
    }

    func testStateFromTheCurrentVersionLoads() throws {
        let (mac, desk, first, second) = twoTabs()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(desk.saved)) as? [String: Any])
        var workspaces = try XCTUnwrap(json["workspaces"] as? [String: Any])
        let known = ["strips", "focusedDisplay", "windows", "recent", "appRules", "titleRules", "stayPut", "closed"]
        workspaces = workspaces.filter { known.contains($0.key) }
        json["workspaces"] = workspaces
        let old = try JSONDecoder().decode(SavedDesk.self, from: JSONSerialization.data(withJSONObject: json))
        let again = start(mac, [external], saved: old)
        XCTAssertEqual(again.workspaces.windows, [1: first, 2: second])
        XCTAssertNotNil(again.workspaces.other(on: "ext"))
        check(again, mac)
    }
}

final class DesktopTests: PlacementTestCase {
    func testDesktopHidesEverythingOnThatDisplayAndBringsItBack() {
        let (mac, start, _, _) = twoTabs([external, laptopRight])
        var desk = start
        launch(9, "lap app", at: CGRect(x: 2700, y: 700, width: 800, height: 600), mac, &desk)
        launch(3, finder, mac, &desk)
        _ = desk.focusChanged(to: 3, previousIsGone: false, now: 12)
        let before = mac.frames
        let strips = desk.workspaces.strips
        desk.toggleDesktop(on: "ext")
        let plan = desk.plan(focusing: true, now: 13)
        XCTAssertTrue(plan.focusesDesktop)
        XCTAssertNil(plan.focus)
        for order in plan.parks { _ = desk.confirm(order, landed: mac.apply(order), asShown: false) }
        XCTAssertEqual(Set(plan.parks.map(\.window)), [1, 3])
        XCTAssertEqual(mac.frames[9], before[9])
        XCTAssertNil(desk.emptyFocusedTab)
        check(desk, mac)
        desk.toggleDesktop(on: "ext")
        mac.run(&desk, now: 14)
        XCTAssertEqual(mac.frames, before)
        XCTAssertEqual(desk.workspaces.strips, strips)
        XCTAssertEqual(mac.focused, 3)
    }

    func testAnyTabEndsDesktopView() {
        let (mac, start, first, second) = twoTabs()
        for tab in [first, second] {
            var desk = start
            desk.toggleDesktop(on: "ext")
            mac.run(&desk, now: 2)
            desk.workspaces.select(tab)
            mac.run(&desk, now: 3)
            XCTAssertTrue(desk.workspaces.desktops.isEmpty)
            check(desk, mac)
            desk.workspaces.select(first)
            mac.run(&desk, now: 4)
        }
    }

    func testOpeningAFileShowsTheTabItOpensIn() {
        for app in ["a", "b", "new"] {
            let (mac, start, _, second) = twoTabs()
            var desk = start
            desk.assignApp("b", to: second)
            desk.toggleDesktop(on: "ext")
            mac.run(&desk, now: 2)
            launch(9, app, mac, &desk)
            XCTAssertTrue(desk.workspaces.desktops.isEmpty, app)
            XCTAssertTrue(desk.workspaces.isVisible(9), app)
            check(desk, mac)
        }
    }

    func testFileOpeningInAnExistingWindowShowsItsTab() {
        let (mac, start, first, second) = twoTabs()
        for (window, tab) in [(WindowID(1), first), (2, second)] {
            var desk = start
            desk.toggleDesktop(on: "ext")
            mac.run(&desk, now: 2)
            XCTAssertTrue(desk.focusChanged(to: window, previousIsGone: false, now: 5).needsPlan)
            XCTAssertEqual(desk.active(), tab)
            XCTAssertTrue(desk.workspaces.desktops.isEmpty)
            mac.run(&desk, now: 5)
            check(desk, mac)
        }
    }

    func testOpeningAFolderKeepsTheDesktopWithTheFinderWindowShown() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        desk.toggleDesktop(on: "ext")
        mac.run(&desk, now: 2)
        launch(9, finder, mac, &desk)
        XCTAssertEqual(desk.workspaces.desktops, ["ext"])
        XCTAssertEqual(desk.workspaces.windows[9], first)
        XCTAssertTrue(desk.workspaces.isVisible(9))
        XCTAssertFalse(desk.workspaces.isVisible(1))
        check(desk, mac)
        desk.workspaces.select(second)
        mac.run(&desk, now: 12)
        XCTAssertFalse(desk.workspaces.isVisible(9))
        check(desk, mac)
        desk.workspaces.select(first)
        mac.run(&desk, now: 13)
        XCTAssertTrue(desk.workspaces.isVisible(9))
        desk.toggleDesktop(on: "ext")
        mac.run(&desk, now: 14)
        XCTAssertFalse(desk.workspaces.isVisible(9))
        check(desk, mac)
    }

    func testReachingAHiddenFinderWindowKeepsTheDesktop() {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        launch(9, finder, mac, &desk)
        desk.toggleDesktop(on: "ext")
        mac.run(&desk, now: 12)
        XCTAssertEqual(desk.focusChanged(to: 9, previousIsGone: false, now: 12.1), Outcome())
        XCTAssertFalse(desk.workspaces.isVisible(9))
        XCTAssertTrue(desk.focusChanged(to: 9, previousIsGone: false, now: 15).needsPlan)
        mac.run(&desk, now: 15)
        XCTAssertTrue(desk.workspaces.isVisible(9))
        XCTAssertEqual(desk.workspaces.desktops, ["ext"])
        XCTAssertEqual(desk.workspaces.windows[9], first)
        check(desk, mac)
    }

    func testQuitAndCrashRecoveryCoverHiddenWindows() throws {
        let (mac, start, _, _) = twoTabs()
        var desk = start
        let original = mac.frames[1]
        desk.toggleDesktop(on: "ext")
        mac.run(&desk, now: 2)
        XCTAssertTrue(Parking.isParked(mac.frames[1]!, displays: [external.bounds]))
        let journal = desk.journal()
        XCTAssertEqual(journal.entries.count, 2)
        let parked = mac.frames
        for order in desk.restoreOrders() { _ = mac.apply(order) }
        XCTAssertEqual(mac.frames[1], original)
        mac.frames = parked
        let saved = try JSONDecoder().decode(SavedDesk.self, from: JSONEncoder().encode(desk.saved))
        let recovered = self.start(mac, [external], saved: saved, journal: journal)
        XCTAssertTrue(recovered.workspaces.desktops.isEmpty)
        XCTAssertEqual(mac.frames[1], original)
        check(recovered, mac)
    }

    func testDisplayChangesDuringDesktopView() {
        let (mac, start, _, _) = twoTabs([external, laptopRight])
        var desk = start
        let before = mac.frames
        desk.toggleDesktop(on: "ext")
        mac.run(&desk, now: 2)
        mac.displays = [external.bounds]
        desk.displaysChanged(to: [external])
        mac.run(&desk, now: 3)
        XCTAssertEqual(desk.workspaces.desktops, ["ext"])
        check(desk, mac)
        mac.displays = [laptopAlone.bounds]
        desk.displaysChanged(to: [laptopAlone])
        mac.run(&desk, now: 4)
        XCTAssertTrue(desk.workspaces.desktops.isEmpty)
        check(desk, mac)
        mac.displays = [external.bounds, laptopRight.bounds]
        desk.displaysChanged(to: [external, laptopRight])
        mac.run(&desk, now: 5)
        XCTAssertEqual(mac.frames[1], before[1])
        check(desk, mac)
    }

    func testWindowDraggedOntoAShownDesktopStaysInView() {
        let (mac, start, _, _) = twoTabs([external, laptopRight])
        var desk = start
        desk.toggleDesktop(on: "lap")
        mac.run(&desk, now: 2)
        mac.frames[1] = CGRect(x: 2700, y: 700, width: 800, height: 600)
        _ = observe(&desk, mac, byUser: true, now: 3)
        mac.run(&desk, now: 3)
        XCTAssertTrue(desk.workspaces.isVisible(1))
        XCTAssertEqual(desk.workspaces.desktops, ["lap"])
        check(desk, mac)
    }
}

final class FinderTests: PlacementTestCase {
    func testFinderOpensOnTheCurrentTabAndIsNeverTiled() {
        let (mac, start, _, second) = twoTabs()
        var desk = start
        desk.setLayout(.even, of: second)
        desk.workspaces.select(second)
        launch(9, finder, mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[9], second)
        XCTAssertEqual(mac.frames[9], small)
        XCTAssertEqual(mac.frames[2], external.usable)
        _ = desk.focusChanged(to: 9, previousIsGone: false, now: 12)
        desk.toggleFloating()
        XCTAssertFalse(desk.workspaces.layout(of: second).floating.contains(9))
        desk.setLayout(.free, of: second)
        check(desk, mac)
    }

    func testFinderOverOtherBelongsToTheTabBefore() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        launch(8, "new", mac, &desk)
        launch(9, finder, mac, &desk)
        XCTAssertEqual(desk.active(), desk.other())
        XCTAssertEqual(desk.workspaces.windows[9], first)
        XCTAssertTrue(desk.workspaces.isVisible(9))
        XCTAssertTrue(desk.workspaces.isVisible(8))
        check(desk, mac)
        desk.workspaces.select(second)
        mac.run(&desk, now: 12)
        XCTAssertFalse(desk.workspaces.isVisible(9))
        check(desk, mac)
        desk.workspaces.select(second)
        launch(8, "new", mac, &desk, now: 13)
    }

    func testReachingFinderBringsItsWindowHere() {
        let (mac, start, _, second) = twoTabs()
        var desk = start
        launch(9, finder, mac, &desk)
        desk.workspaces.select(second)
        mac.run(&desk, now: 12)
        XCTAssertFalse(desk.workspaces.isVisible(9))
        XCTAssertTrue(desk.focusChanged(to: 9, previousIsGone: false, now: 15).needsPlan)
        mac.run(&desk, now: 15)
        XCTAssertEqual(desk.active(), second)
        XCTAssertEqual(desk.workspaces.windows[9], second)
        XCTAssertEqual(mac.focused, 9)
        check(desk, mac)
    }

    func testClickingTheDesktopChangesNothing() {
        let (mac, start, _, second) = twoTabs()
        var desk = start
        launch(9, finder, mac, &desk)
        desk.workspaces.select(second)
        mac.run(&desk, now: 12)
        let before = desk.workspaces
        XCTAssertEqual(desk.focusChanged(to: 9, previousIsGone: false, byDesktopClick: true, now: 15), Outcome())
        XCTAssertEqual(desk.workspaces, before)
        XCTAssertTrue(desk.plan(focusing: false, now: 15).isEmpty)
    }

    func testClosingAWindowDoesNotPullFinderOver() {
        let (mac, start, _, second) = twoTabs()
        var desk = start
        launch(9, finder, mac, &desk)
        desk.workspaces.select(second)
        mac.run(&desk, now: 12)
        XCTAssertTrue(desk.focusChanged(to: 9, previousIsGone: true, now: 15).refocus)
        XCTAssertNotEqual(desk.workspaces.windows[9], second)
    }

    func testFinderTakesNoRules() throws {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        launch(9, finder, mac, &desk)
        desk.assignApp(finder, to: second)
        desk.assignWindow(9, to: second)
        desk.workspaces.addTitleRule(bundleID: finder, contains: "x", tab: second)
        XCTAssertFalse(desk.workspaces.isAssigned(finder))
        XCTAssertTrue(desk.workspaces.titleRules.isEmpty)
        XCTAssertEqual(desk.workspaces.windows[9], first)
        XCTAssertEqual(try restart(mac, desk).workspaces.windows[9], first)
        desk.workspaces.select(second)
        XCTAssertEqual(desk.pick(finder, now: 12), .moved)
        XCTAssertEqual(desk.workspaces.windows[9], second)
        desk.workspaces.close(second)
        XCTAssertEqual(desk.workspaces.windows[9], first)
    }
}

final class WindowSlotTests: PlacementTestCase {
    private func numbers(_ desk: Desk, _ bundle: String = "web") -> [Int: WindowID] {
        Dictionary(uniqueKeysWithValues: desk.workspaces.slots(for: bundle).compactMap { slot in slot.window.map { (slot.number, $0) } })
    }

    private func slotted() -> (mac: FakeMac, desk: Desk, first: TabID, second: TabID) {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        for id: WindowID in [11, 12] { launch(id, "web", at: small.offsetBy(dx: CGFloat(id) * 10, dy: 0), title: "page \(id)", mac, &desk) }
        desk.assignWindow(11, to: first)
        desk.assignWindow(12, to: second)
        mac.run(&desk, now: 12)
        return (mac, desk, first, second)
    }

    private func relaunch(_ mac: FakeMac, _ desk: inout Desk, _ windows: [(WindowID, String?, CGRect)]) {
        let old = mac.owners.filter { $0.value.bundle == "web" && mac.frames[$0.key] != nil }.map(\.key)
        old.forEach { mac.frames[$0] = nil }
        _ = desk.remove(old.sorted(), now: 100)
        for (id, title, frame) in windows {
            mac.add(id, "web", frame)
            mac.titles[id] = title
        }
        desk.appLaunched(pid: mac.owners[windows[0].0]!.pid, bundleID: "web", now: 101)
    }

    private func settle(_ mac: FakeMac, _ desk: inout Desk) {
        let web = mac.infos().filter { $0.bundleID == "web" }
        XCTAssertTrue(desk.observe(web, arrival: .opened, versions: [:], now: 102).isWaiting)
        XCTAssertTrue(web.allSatisfy { desk.records[$0.id] == nil })
        XCTAssertFalse(desk.observe(web, arrival: .opened, versions: [:], now: 103.1).isWaiting)
        mac.run(&desk, now: 103.1)
        check(desk, mac)
    }

    func testAssigningAWindowMovesItAtOnceAndNumbersIt() {
        let (mac, desk, first, second) = slotted()
        XCTAssertEqual(numbers(desk), [1: 11, 2: 12])
        XCTAssertEqual(desk.workspaces.windows[11], first)
        XCTAssertEqual(desk.workspaces.windows[12], second)
        XCTAssertFalse(desk.workspaces.showsOther(on: "ext"))
        check(desk, mac)
    }

    func testClosingFreesASlotAndTheNextWindowTakesTheLowest() {
        let (mac, start, first, second) = slotted()
        var desk = start
        close(11, mac, &desk)
        XCTAssertEqual(numbers(desk), [2: 12])
        XCTAssertEqual(desk.workspaces.windows[12], second)
        close(12, mac, &desk)
        launch(13, "web", title: "page 12", mac, &desk, now: 60)
        XCTAssertEqual(numbers(desk), [1: 13])
        XCTAssertEqual(desk.workspaces.windows[13], first)
        XCTAssertEqual(desk.active(), first)
        launch(14, "web", mac, &desk, now: 61)
        XCTAssertEqual(numbers(desk), [1: 13, 2: 14])
        XCTAssertEqual(desk.active(), second)
        check(desk, mac)
    }

    func testOverflowUsesTheAllRuleElseTheCurrentTab() {
        let (mac, start, first, _) = slotted()
        var desk = start
        desk.workspaces.select(first)
        launch(13, "web", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[13], first)
        let third = desk.addFreeTab()
        desk.workspaces.setAppRule("web", tab: third)
        desk.workspaces.select(first)
        launch(14, "web", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[14], third)
        XCTAssertEqual(desk.active(), third)
    }

    func testOverflowNeverLandsInOther() {
        let (mac, start, first, _) = slotted()
        var desk = start
        desk.workspaces.select(first)
        launch(20, "stranger", mac, &desk)
        XCTAssertEqual(desk.active(), desk.other())
        launch(13, "web", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[13], first)
        XCTAssertEqual(desk.active(), first)
        check(desk, mac)
    }

    func testTitleRuleBeatsSlotsAndTakesNone() {
        let (mac, start, _, second) = slotted()
        var desk = start
        let third = desk.addFreeTab()
        desk.workspaces.addTitleRule(bundleID: "web", contains: "docs", tab: third)
        close(11, mac, &desk)
        launch(13, "web", title: "my docs", mac, &desk, now: 60)
        XCTAssertEqual(desk.workspaces.windows[13], third)
        XCTAssertEqual(numbers(desk), [2: 12])
        launch(14, "web", title: "news", mac, &desk, now: 61)
        XCTAssertEqual(numbers(desk), [1: 14, 2: 12])
        desk.assignApp("web", to: third)
        XCTAssertEqual(desk.workspaces.windows[12], second)
        XCTAssertEqual(desk.workspaces.windows[13], third)
    }

    func testAssigningAllMovesOnlyWindowsWithoutASlot() {
        let (mac, start, first, second) = slotted()
        var desk = start
        desk.workspaces.select(second)
        launch(13, "web", mac, &desk)
        desk.assignApp("web", to: first)
        XCTAssertEqual(desk.workspaces.windows[13], first)
        XCTAssertEqual(desk.workspaces.windows[12], second)
    }

    func testMovingByHandLeavesTheSlotAlone() {
        let (mac, start, first, second) = slotted()
        var desk = start
        desk.moveByHand(12, to: first)
        XCTAssertEqual(numbers(desk), [1: 11, 2: 12])
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [first, second])
        close(12, mac, &desk)
        launch(13, "web", mac, &desk, now: 60)
        XCTAssertEqual(desk.workspaces.windows[13], second)
        desk.assignWindow(13, to: first)
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [first, first])
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.number), [1, 2])
    }

    func testRemovingASlotKeepsNumbersAndWindows() {
        let (mac, start, _, second) = slotted()
        var desk = start
        desk.workspaces.removeSlot(1, of: "web")
        XCTAssertEqual(numbers(desk), [2: 12])
        XCTAssertNotNil(desk.workspaces.windows[11])
        desk.assignWindow(11, to: second)
        XCTAssertEqual(numbers(desk), [1: 11, 2: 12])
        desk.workspaces.removeSlot(1, of: "web")
        desk.workspaces.removeSlot(2, of: "web")
        XCTAssertFalse(desk.workspaces.isAssigned("web"))
        launch(13, "web", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[13], desk.other())
    }

    func testClosingAndReopeningTabsMovesSlots() {
        let (_, start, first, second) = slotted()
        var desk = start
        let third = desk.addFreeTab()
        desk.workspaces.close(second, into: third)
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [first, third])
        XCTAssertEqual(desk.workspaces.windows[12], third)
        desk.workspaces.close(third, into: first)
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [first, first])
        desk.workspaces.reopen()
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [first, third])
        desk.workspaces.reopen()
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [first, second])
        XCTAssertEqual(desk.workspaces.windows[12], second)
        desk.workspaces.close(second, into: first)
        desk.assignWindow(12, to: third)
        desk.workspaces.reopen()
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [first, third])
    }

    func testSeveralWindowsAtOnceFillInOrderAndOnlyOneTabIsShown() {
        let (mac, start, first, second) = slotted()
        var desk = start
        close(11, mac, &desk)
        close(12, mac, &desk)
        for id: WindowID in [15, 13, 14] { mac.add(id, "web", small) }
        _ = observe(&desk, mac, .opened, now: 60)
        mac.run(&desk, now: 60)
        XCTAssertEqual(numbers(desk), [1: 13, 2: 14])
        XCTAssertEqual(desk.active(), first)
        XCTAssertEqual(desk.workspaces.windows[14], second)
        check(desk, mac)
    }

    func testTabtopRestartKeepsSlotsExactly() throws {
        let (mac, start, first, second) = slotted()
        var desk = start
        desk.workspaces.select(second)
        launch(13, "web", title: "page 13", mac, &desk)
        close(11, mac, &desk)
        mac.titles[12] = "changed"
        let again = try restart(mac, desk)
        XCTAssertEqual(numbers(again), [2: 12])
        XCTAssertEqual(again.workspaces.windows[13], second)
        XCTAssertEqual(again.workspaces.slots(for: "web").map(\.tab), [first, second])
    }

    func testAppRestartMatchesByTitle() {
        let (mac, start, first, second) = slotted()
        var desk = start
        _ = observe(&desk, mac, now: 20)
        relaunch(mac, &desk, [(21, "page 12", small), (22, "page 11", small)])
        settle(mac, &desk)
        XCTAssertEqual(numbers(desk), [1: 22, 2: 21])
        XCTAssertEqual(desk.workspaces.windows[22], first)
        XCTAssertEqual(desk.workspaces.windows[21], second)
    }

    func testAppRestartWithIdenticalTitlesMatchesByFrame() {
        let (mac, start, _, _) = slotted()
        var desk = start
        mac.titles[11] = "New Tab"
        mac.titles[12] = "New Tab"
        _ = observe(&desk, mac, now: 20)
        let homes = [desk.records[11]!.home, desk.records[12]!.home]
        relaunch(mac, &desk, [(21, "New Tab", homes[1]), (22, "New Tab", homes[0])])
        settle(mac, &desk)
        XCTAssertEqual(numbers(desk), [1: 22, 2: 21])
    }

    func testAppRestartWithChangedTitlesMatchesByFrameThenOrder() {
        let (mac, start, _, _) = slotted()
        var desk = start
        let home = desk.records[12]!.home
        relaunch(mac, &desk, [(21, "x", home), (22, "y", small.insetBy(dx: 100, dy: 50))])
        settle(mac, &desk)
        XCTAssertEqual(numbers(desk), [1: 22, 2: 21])
        let odd = CGRect(x: 5, y: 300, width: 333, height: 222)
        relaunch(mac, &desk, [(32, nil, odd), (31, nil, odd)])
        settle(mac, &desk)
        XCTAssertEqual(numbers(desk), [1: 31, 2: 32])
    }

    func testMacRestartMatchesFromDiskWithoutStoringTitles() throws {
        let (mac, start, _, _) = slotted()
        var desk = start
        _ = observe(&desk, mac, now: 20)
        let data = try JSONEncoder().encode(desk.saved)
        XCTAssertFalse(try XCTUnwrap(String(data: data, encoding: .utf8)).contains("page"))
        let fresh = FakeMac([external])
        fresh.add(3, "web", small)
        fresh.add(4, "web", small)
        fresh.titles = [3: "page 12", 4: "page 11"]
        let again = self.start(fresh, [external], saved: try JSONDecoder().decode(SavedDesk.self, from: data).keeping(windowsOwnedBy: [:]))
        XCTAssertEqual(numbers(again), [1: 4, 2: 3])
        check(again, fresh)
    }

    func testSettlingEndsEvenIfWindowsKeepComing() {
        let (mac, start, _, _) = slotted()
        var desk = start
        relaunch(mac, &desk, [(21, nil, small)])
        var waited = 0
        for step in 0..<20 {
            mac.add(WindowID(30 + step), "web", small)
            let web = mac.infos().filter { $0.bundleID == "web" }
            if desk.observe(web, arrival: .opened, versions: [:], now: 102 + Double(step) * 0.9).isWaiting { waited += 1 }
        }
        XCTAssertLessThan(waited, 9)
        XCTAssertGreaterThan(waited, 3)
        XCTAssertNotNil(desk.records[21])
    }

    func testAppsWithoutSlotsDoNotWait() {
        let (mac, start, _, _) = twoTabs()
        var desk = start
        mac.add(9, "new", small)
        desk.appLaunched(pid: mac.owners[9]!.pid, bundleID: "new", now: 9)
        XCTAssertFalse(observe(&desk, mac, .opened, now: 10).isWaiting)
        XCTAssertNotNil(desk.records[9])
    }
}

final class TabNameTests: PlacementTestCase {
    func testShortensMakersOnly() {
        XCTAssertEqual(["Google Chrome", "Microsoft Word", "Google ", "iTerm2", "My Google App"].map(TabName.short),
                       ["Chrome", "Word", "Google ", "iTerm2", "My Google App"])
    }

    func testFullNames() {
        XCTAssertEqual(TabName.full([]), "New Tab")
        XCTAssertEqual(TabName.full(["Chrome", "iTerm2", "Obsidian"]), "Chrome / iTerm2 / Obsidian")
    }

    func testFittingCutsAtAWholeName() {
        let apps = ["Chrome", "iTerm2", "Obsidian", "Mail"]
        func fitting(_ length: Int) -> String { TabName.fitting(apps) { $0.count <= length } }
        XCTAssertEqual(fitting(100), "Chrome / iTerm2 / Obsidian / Mail")
        XCTAssertEqual(fitting(30), "Chrome / iTerm2 / Obsidian +1")
        XCTAssertEqual(fitting(20), "Chrome / iTerm2 +2")
        XCTAssertEqual(fitting(10), "Chrome +3")
        XCTAssertEqual(fitting(1), "Chrome +3")
        XCTAssertEqual(TabName.fitting(["Chrome"]) { _ in false }, "Chrome")
    }

    func testOrderFollowsTheLayoutNotFocus() {
        let mac = FakeMac([external])
        for (id, app) in [(WindowID(1), "c"), (2, "a"), (3, "b"), (4, "a")] {
            mac.add(id, app, CGRect(x: CGFloat(id) * 100, y: 200, width: 900, height: 700))
        }
        var desk = start(mac, [external])
        let tab = desk.active()
        for id: WindowID in [1, 2, 3, 4] { desk.moveByHand(id, to: tab) }
        XCTAssertEqual(desk.apps(in: tab), ["c", "a", "b"])
        desk.setLayout(.even, of: tab)
        mac.run(&desk, now: 1)
        let names = desk.apps(in: tab)
        for id: WindowID in [3, 1, 4] {
            _ = desk.focusChanged(to: id, previousIsGone: false, now: 2)
            XCTAssertEqual(desk.apps(in: tab), names)
        }
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 3)
        desk.toggleMaximized()
        mac.run(&desk, now: 3)
        XCTAssertEqual(desk.apps(in: tab), names)
        desk.toggleMaximized()
        mac.run(&desk, now: 3.5)
        desk.swapNeighbor(on: .right)
        XCTAssertEqual(desk.apps(in: tab), ["a", "c", "b"])
        desk.setLayout(.grid, of: tab)
        mac.run(&desk, now: 4)
        XCTAssertEqual(desk.apps(in: tab), ["a", "b", "c"])
    }

    func testJoinOrderSurvivesARestart() throws {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        launch(9, "0 early name", mac, &desk)
        desk.moveByHand(9, to: first)
        desk.moveByHand(2, to: first)
        XCTAssertEqual(desk.apps(in: first), ["a", "0 early name", "b"])
        XCTAssertEqual(try restart(mac, desk).apps(in: first), ["a", "0 early name", "b"])
    }

    func testFinderCountsOnlyWhenAloneAndMinimizedWindowsCount() {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        launch(9, finder, mac, &desk)
        XCTAssertEqual(desk.apps(in: first), ["a"])
        mac.minimized = [1]
        _ = observe(&desk, mac, now: 12)
        XCTAssertEqual(desk.apps(in: first), ["a"])
        desk.moveByHand(1, to: second)
        XCTAssertEqual(desk.apps(in: first), [finder])
    }

    func testEmptyTabUsesAssignedApps() {
        let (_, start, _, _) = twoTabs()
        var desk = start
        let third = desk.addFreeTab()
        XCTAssertEqual(desk.workspaces.assignedApps(to: third), [])
        desk.workspaces.setAppRule("z", tab: third)
        desk.workspaces.addTitleRule(bundleID: "y", contains: "t", tab: third)
        XCTAssertEqual(desk.workspaces.assignedApps(to: third), ["y", "z"])
    }

    func testReopeningAndDuplicatingKeepTheKindOfName() {
        let (_, start, first, second) = twoTabs()
        var desk = start
        desk.workspaces.rename(first, to: "Mine")
        let copies = [first, second].map { desk.workspaces.addTab(after: $0, copying: $0)! }
        XCTAssertEqual(copies.map { desk.workspaces.tab($0)!.hasOwnName }, [true, false])
        for id in [first, second] { desk.workspaces.close(id) }
        desk.workspaces.reopen()
        desk.workspaces.reopen()
        XCTAssertEqual([first, second].map { desk.workspaces.tab($0)!.hasOwnName }, [true, false])
    }
}

final class RandomUseTests: PlacementTestCase {
    func testNewRulesNeverLoseAWindowOrLoop() {
        let setups = [[external, laptopRight], [external], [laptopAlone]]
        for round in 0..<8 {
            let mac = FakeMac(setups[0])
            let apps = ["web", "term", "mail", finder, "new"]
            for id: WindowID in 1...9 {
                mac.add(id, apps[Int(id) % 5], CGRect(x: CGFloat(id) * 380, y: 600, width: 900, height: 700))
            }
            var desk = start(mac, setups[0], grouped: false)
            var next: WindowID = 20
            for step in 0..<150 {
                let now = Double(step) * 3
                let window = mac.frames.keys.randomElement()!
                let tab = desk.workspaces.strips.flatMap(\.tabs).randomElement()!.id
                switch Int.random(in: 0..<28) {
                case 0: desk.workspaces.select(desk.workspaces.allTabs.filter { !desk.workspaces.isOther($0) || !desk.workspaces.windows(in: $0).isEmpty }.randomElement()!)
                case 1: desk.workspaces.addTab()
                case 2: desk.workspaces.close(tab)
                case 3: desk.workspaces.reopen()
                case 4: desk.toggleDesktop(on: desk.displays.randomElement()!.id)
                case 5: desk.assignWindow(window, to: tab)
                case 6: desk.assignApp(apps.randomElement()!, to: Bool.random() ? tab : nil)
                case 7: desk.moveByHand(window, to: tab)
                case 8: _ = desk.focusChanged(to: window, previousIsGone: false, now: now)
                case 9: _ = desk.pick(apps.randomElement()!, now: now)
                case 10:
                    let setup = setups.randomElement()!
                    mac.displays = setup.map(\.bounds)
                    desk.displaysChanged(to: desk.workspaces.settings.usesTallStrip ? setup.map { $0.reservingStrip(6) } : setup)
                case 11:
                    mac.frames[window] = nil
                    _ = desk.remove([window], now: now)
                case 12: desk.setLayout(LayoutKind.allCases.randomElement()!, of: tab)
                case 13: desk.setFloating(window, Bool.random())
                case 14: if let rule = desk.rule(of: window) { desk.setFloats(rule, Bool.random()) }
                case 15: desk.alwaysFloat(window, Bool.random())
                case 16: desk.changeSettings { $0.usesTallStrip.toggle() }
                case 17: if let rule = desk.workspaces.rules.randomElement()?.rule { desk.removeRule(rule) }
                case 18, 19:
                    var drag = WindowDrag(window: window)
                    let area = desk.displays.randomElement()!
                    let point = CGPoint(x: .random(in: area.bounds.minX..<area.bounds.maxX), y: area.usable.minY + .random(in: -20..<20))
                    drag.update(pointer: point, desk: desk, now: now)
                    drag.update(pointer: point, desk: desk, now: now + 1)
                    if let target = drag.target { desk.drop(window, on: target) }
                case 21: desk.workspaces.addToNewGroup(tab)
                case 22:
                    if let group = desk.workspaces.allGroups.randomElement()?.id { desk.workspaces.add(tab, to: group) }
                case 23:
                    if let group = desk.workspaces.allGroups.randomElement()?.id { desk.workspaces.setCollapsed(Bool.random(), group) }
                case 24:
                    if let group = desk.workspaces.allGroups.randomElement()?.id {
                        desk.workspaces.moveGroup(group, toDisplay: desk.displays.randomElement()!.id)
                        desk.workspaces.moveGroup(group, to: .random(in: 0..<6))
                    }
                case 25:
                    let group = desk.workspaces.allGroups.randomElement()?.id
                    desk.workspaces.place(tab, at: TabSpot(index: .random(in: 0..<6), group: Bool.random() ? group : nil))
                case 26:
                    if let group = desk.workspaces.allGroups.randomElement()?.id {
                        if Bool.random() { desk.workspaces.closeGroup(group) } else { desk.workspaces.ungroup(group) }
                    }
                case 27: desk.workspaces.nudge(tab, by: Bool.random() ? 1 : -1)
                default: break
                }
                if mac.frames.count < 9 {
                    next += 1
                    mac.add(next, apps.randomElement()!, small)
                }
                _ = observe(&desk, mac, .opened, now: now)
                mac.run(&desk, now: now, dropping: 0.2)
                XCTAssertEqual(Set(desk.workspaces.windows.keys), Set(mac.frames.keys))
                for (id, home) in desk.workspaces.windows {
                    XCTAssertNotNil(desk.workspaces.tab(home), "\(round) \(step)")
                    if mac.owners[id]!.bundle == finder { XCTAssertFalse(desk.workspaces.isOther(home)) }
                }
                for strip in desk.workspaces.strips { XCTAssertNotNil(desk.workspaces.tab(strip.activeID)) }
                assertGroupsAreTidy(desk.workspaces)
            }
            for step in 0..<4 { mac.run(&desk, now: 1000 + Double(step)) }
            XCTAssertFalse(desk.hasUnfinishedMoves)
            check(desk, mac)
            XCTAssertTrue(desk.plan(focusing: false, now: 2000).isEmpty)
        }
    }
}

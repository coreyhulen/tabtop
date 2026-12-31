// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class OtherIsUnmanagedTests: DeskTestCase {
    private func showingOther(_ frames: [CGRect], saved: SavedDesk? = nil) -> (FakeMac, Desk) {
        let mac = FakeMac([external])
        for (index, frame) in frames.enumerated() { mac.add(WindowID(index + 1), "app\(index + 1)", frame) }
        let desk = start(mac, [external], saved: saved, grouped: false)
        return (mac, desk)
    }

    func testWindowsStayExactlyWhereTheyAre() {
        let frames = [CGRect(x: 10, y: 300, width: 900, height: 500), CGRect(x: 40, y: 320, width: 900, height: 500)]
        let (mac, start) = showingOther(frames)
        var desk = start
        XCTAssertTrue(desk.workspaces.isOther(desk.active()))
        XCTAssertEqual(mac.frames, [1: frames[0], 2: frames[1]])
        let moves = mac.moves
        let other = desk.active()
        desk.setLayout(.grid, of: other)
        desk.setGap(12, of: other)
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 1)
        desk.toggleMaximized()
        desk.toggleFloating()
        desk.evenOut(other)
        desk.focusNeighbor(on: .right)
        desk.swapNeighbor(on: .right)
        desk.alwaysFloat(1, true)
        desk.setFloating(1, true)
        desk.applyDefaultsToEveryTab()
        mac.run(&desk, focusing: false, now: 2)
        XCTAssertEqual(desk.workspaces.layout(of: other).kind, .free)
        XCTAssertEqual(mac.moves, moves)
        XCTAssertEqual(desk.workspaces.recent.first, 1)
    }

    func testAWindowUnderTheStripMovesDownWithoutShrinking() {
        let (mac, _) = showingOther([CGRect(x: 0, y: 30, width: 900, height: 600), big])
        XCTAssertEqual(mac.frames[1], CGRect(x: 0, y: external.usable.minY, width: 900, height: 600))
        XCTAssertEqual(mac.frames[2], external.usable)
    }

    func testReturnsExactlyWhereItWasLeft() {
        let (mac, start) = showingOther([CGRect(x: 10, y: 300, width: 900, height: 500)])
        var desk = start
        let other = desk.active()
        mac.frames[1] = CGRect(x: 777, y: 401, width: 903, height: 511)
        _ = observe(&desk, mac, byUser: true, now: 1)
        desk.workspaces.select(desk.workspaces.strips[0].tabs[0].id)
        mac.run(&desk, now: 2)
        desk.workspaces.select(other)
        mac.run(&desk, now: 3)
        XCTAssertEqual(mac.frames[1], CGRect(x: 777, y: 401, width: 903, height: 511))
    }

    func testColumnsFromAnEarlierBuildAreUndoneOnce() throws {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        mac.add(2, "b", small.offsetBy(dx: 50, dy: 50))
        var old = start(mac, [external], grouped: false)
        let other = old.other()
        let journal = old.journal()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(old.saved)) as? [String: Any])
        var workspaces = try XCTUnwrap(json["workspaces"] as? [String: Any])
        var layout = TabLayout(kind: .even)
        layout.slots = [[1], [2]]
        workspaces["layouts"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode([other: layout]))
        json["workspaces"] = workspaces
        let saved = try JSONDecoder().decode(SavedDesk.self, from: JSONSerialization.data(withJSONObject: json))
        mac.frames[1] = CGRect(x: 0, y: 51, width: 1280, height: 1389)
        mac.frames[2] = CGRect(x: 1280, y: 51, width: 1280, height: 1389)

        var desk = start(mac, [external], saved: saved, journal: journal)
        XCTAssertEqual(mac.frames[1], small)
        XCTAssertEqual(mac.frames[2], small.offsetBy(dx: 50, dy: 50))
        mac.frames[1] = small.offsetBy(dx: 300, dy: 0)
        _ = observe(&desk, mac, byUser: true, now: 1)
        _ = start(mac, [external], saved: desk.saved, journal: desk.journal())
        XCTAssertEqual(mac.frames[1], small.offsetBy(dx: 300, dy: 0))
    }

    func testAssigningFromOtherJoinsTheLayout() {
        let (mac, start) = showingOther([small, small])
        var desk = start
        let tab = desk.workspaces.strips[0].tabs[0].id
        desk.setLayout(.even, of: tab)
        desk.assignApp("app1", to: tab)
        desk.moveByHand(2, to: tab)
        desk.workspaces.select(tab)
        mac.run(&desk, now: 1)
        XCTAssertEqual(Set(mac.frames.values.map(\.width)), [1280])
    }
}

final class FloatRuleTests: DeskTestCase {
    private let place = CGRect(x: 1700, y: 700, width: 540, height: 542)

    private func parallels() -> (FakeMac, Desk, TabID) {
        let mac = FakeMac([external])
        mac.add(1, "vm", big)
        mac.add(2, "parallels", CGRect(x: 100, y: 200, width: 540, height: 542))
        var desk = start(mac, [external])
        let tab = desk.active()
        desk.setLayout(.even, of: tab)
        mac.run(&desk, now: 1)
        return (mac, desk, tab)
    }

    func testOnlyTheFloatedWindowLeavesTheLayout() {
        let (mac, start, _) = parallels()
        var desk = start
        desk.setFloating(2, true)
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[1], external.usable)
        XCTAssertEqual(mac.frames[2]?.size, CGSize(width: 540, height: 542))
        desk.setFloating(2, false)
        mac.run(&desk, now: 3)
        XCTAssertEqual(mac.frames[2]?.width, 1280)
    }

    func testPlacesSavedUnderTheOneRowStripMoveClearOfTheSecondRow() throws {
        let oneRow = DisplayArea(id: external.id, bounds: external.bounds, usable: CGRect(x: 0, y: 51, width: 2560, height: 1389))
        let high = CGRect(x: 500, y: 51, width: 700, height: 500)
        let mac = FakeMac([oneRow])
        mac.add(1, "a", small)
        mac.add(2, "parallels", small)
        var desk = start(mac, [oneRow])
        desk.setLayout(.even, of: desk.active())
        desk.setFloating(1, true)
        desk.assignApp("parallels", to: desk.active())
        desk.setFloats(.all("parallels"), true)
        mac.run(&desk, now: 1)
        for id: WindowID in [1, 2] { mac.frames[id] = high.offsetBy(dx: CGFloat(id) * 100, dy: 0) }
        _ = observe(&desk, mac, byUser: true, now: 2)
        mac.run(&desk, focusing: false, now: 2)
        XCTAssertEqual(desk.records[1]?.home.minY, 51)
        mac.frames[2] = nil
        _ = desk.remove([2], now: 3)
        let saved = try JSONDecoder().decode(SavedDesk.self, from: JSONEncoder().encode(desk.saved))

        var again = start(mac, [external], saved: saved)
        mac.add(22, "parallels", small)
        _ = observe(&again, mac, .opened, now: 40)
        mac.run(&again, now: 40)
        for id: WindowID in [1, 22] {
            XCTAssertEqual(mac.frames[id]?.minY, external.usable.minY, "\(id)")
            XCTAssertEqual(mac.frames[id]?.size, high.size, "\(id)")
        }
        XCTAssertEqual(mac.frames[22]?.minX, 700)
        check(again, mac)
    }

    func testAlwaysFloatSurvivesRestartsAtTheLastPlace() throws {
        for rule in [AppRule.all("parallels"), .window("parallels", number: 1), .title("parallels", contains: "Control")] {
            let (mac, start, tab) = parallels()
            var desk = start
            mac.titles[2] = "Control Center"
            _ = observe(&desk, mac, now: 1)
            if case .title = rule { desk.workspaces.addTitleRule(bundleID: "parallels", contains: "Control", tab: tab) }
            if rule == .all("parallels") {
                desk.assignApp("parallels", to: tab)
                desk.setFloats(rule, true)
            } else {
                desk.alwaysFloat(2, true)
            }
            XCTAssertEqual(desk.rule(of: 2), rule)
            mac.run(&desk, now: 2)
            mac.frames[2] = place
            _ = observe(&desk, mac, byUser: true, now: 3)
            mac.run(&desk, focusing: false, now: 3)

            mac.frames[2] = nil
            _ = desk.remove([2], now: 4)
            let saved = try JSONDecoder().decode(SavedDesk.self, from: JSONEncoder().encode(desk.saved))
            var again = self.start(mac, [external], saved: saved)
            mac.add(22, "parallels", small)
            mac.titles[22] = "Control Center"
            _ = observe(&again, mac, .opened, now: 40)
            mac.run(&again, now: 40)
            XCTAssertTrue(again.isFloating(22), "\(rule)")
            XCTAssertEqual(mac.frames[22], place, "\(rule)")
            XCTAssertEqual(mac.frames[1], external.usable, "\(rule)")
        }
    }

    func testFloatingWorksWithoutATabRule() {
        let (mac, start, _) = parallels()
        var desk = start
        desk.setFloats(.all("parallels"), true)
        XCTAssertNil(desk.workspaces.appRules["parallels"])
        XCTAssertEqual(desk.workspaces.rules.map(\.tab), [nil])
        mac.run(&desk, now: 2)
        XCTAssertTrue(desk.isFloating(2))
        desk.removeRule(.all("parallels"))
        mac.run(&desk, now: 3)
        XCTAssertFalse(desk.isFloating(2))
        XCTAssertEqual(desk.workspaces.rules, [])
    }

    func testEachRuleHasItsOwnChoice() {
        let (mac, start, tab) = parallels()
        var desk = start
        mac.add(3, "parallels", small)
        _ = observe(&desk, mac, .opened, now: 1)
        desk.assignWindow(2, to: tab)
        desk.assignWindow(3, to: tab)
        desk.setFloats(.all("parallels"), true)
        XCTAssertTrue(desk.isFloating(2) && desk.isFloating(3))
        desk.setFloats(.window("parallels", number: 2), false)
        XCTAssertTrue(desk.isFloating(2))
        XCTAssertFalse(desk.isFloating(3))
        desk.setFloats(.window("parallels", number: 1), false)
        XCTAssertFalse(desk.isFloating(2))
    }

    func testTilingByHandLastsUntilTheWindowCloses() {
        let (mac, start, _) = parallels()
        var desk = start
        desk.alwaysFloat(2, true)
        mac.run(&desk, now: 2)
        desk.setFloating(2, false)
        mac.run(&desk, now: 3)
        XCTAssertFalse(desk.isFloating(2))
        XCTAssertTrue(desk.alwaysFloats(2))
        var again = self.start(mac, [external], saved: desk.saved)
        mac.run(&again, now: 4)
        XCTAssertFalse(again.isFloating(2))
    }

    func testTheVMFillsTheTabWhileParallelsFloats() {
        let (mac, start, tab) = parallels()
        var desk = start
        desk.setGap(8, of: tab)
        desk.setFloating(2, true)
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[1], external.usable.insetBy(dx: 8, dy: 8))
        XCTAssertEqual(desk.workspaces.layout(of: tab).slots.flatMap { $0 }, [1])
        mac.add(3, "mail", small)
        _ = observe(&desk, mac, .opened, now: 3)
        desk.moveByHand(3, to: tab)
        desk.workspaces.select(tab)
        mac.run(&desk, now: 4)
        XCTAssertEqual(mac.frames[1]?.width, 1268)
        XCTAssertEqual(mac.frames[3]?.width, 1268)
        XCTAssertEqual(mac.frames[2]?.size, CGSize(width: 540, height: 542))
    }

    func testAWindowThatRefusesItsSizeStaysAtTheTopLeftOfItsSlot() {
        let (mac, start, _) = parallels()
        var desk = start
        let kept = CGSize(width: 1000, height: 700)
        mac.frames[1]!.size = kept
        mac.refusesSizes = [1]
        desk.setFloating(2, true)
        mac.run(&desk, now: 2)
        XCTAssertEqual(mac.frames[1], CGRect(origin: external.usable.origin, size: kept))
        let moves = mac.moves
        for time in 3..<8 {
            _ = observe(&desk, mac, now: Double(time))
            mac.run(&desk, focusing: false, now: Double(time))
        }
        XCTAssertEqual(mac.moves, moves)
        XCTAssertFalse(desk.hasUnfinishedMoves)
    }

    func testFloatersComeForwardOnceWhenFloatedAndWhenTheirTabIsShown() {
        let (mac, start, tab) = parallels()
        var desk = start
        XCTAssertEqual(desk.plan(focusing: false, now: 2).raises, [])
        desk.setFloating(2, true)
        XCTAssertEqual(desk.plan(focusing: false, now: 2).raises, [2])
        for time in 3..<6 {
            _ = desk.focusChanged(to: WindowID(time % 2 + 1), previousIsGone: false, now: Double(time))
            XCTAssertEqual(desk.plan(focusing: false, now: Double(time)).raises, [])
            XCTAssertEqual(desk.plan(focusing: true, now: Double(time)).raises, [])
        }
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 7)
        let away = desk.workspaces.addTab()!
        XCTAssertEqual(desk.plan(focusing: true, now: 8).raises, [])
        desk.workspaces.select(tab)
        let back = desk.plan(focusing: true, now: 9)
        XCTAssertEqual(back.focus, 1)
        XCTAssertEqual(back.raises, [2])
        desk.workspaces.select(away)
        mac.run(&desk, now: 10)
        desk.workspaces.select(tab)
        desk.workspaces.touch(2)
        let floating = desk.plan(focusing: true, now: 11)
        XCTAssertEqual(floating.focus, 2)
        XCTAssertEqual(floating.raises, [])
    }

    func testAFloatingFinderWindowComesForwardOnce() {
        let (mac, start, tab) = parallels()
        var desk = start
        desk.assignApp(Workspaces.finder, to: tab)
        desk.setFloats(.all(Workspaces.finder), true)
        mac.add(9, Workspaces.finder, small)
        _ = observe(&desk, mac, .opened, now: 2)
        mac.run(&desk, now: 2)
        _ = desk.focusChanged(to: 9, previousIsGone: false, now: 3)
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 4)
        XCTAssertEqual(desk.plan(focusing: true, now: 5).raises, [])
        desk.workspaces.addTab()
        mac.run(&desk, now: 6)
        desk.workspaces.select(tab)
        let plan = desk.plan(focusing: true, now: 7)
        XCTAssertEqual(plan.focus, 1)
        XCTAssertEqual(plan.raises, [9])
    }

    func testPickingAWindowShowsItsTabAndFocusesIt() {
        let (mac, start, tab) = parallels()
        var desk = start
        desk.setFloating(2, true)
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 2)
        mac.run(&desk, now: 2)
        desk.bringToFront(2)
        XCTAssertEqual(desk.plan(focusing: true, now: 3).focus, 2)
        desk.workspaces.addTab()
        mac.run(&desk, now: 4)
        desk.bringToFront(1)
        mac.run(&desk, now: 5)
        XCTAssertEqual(desk.active(), tab)
        XCTAssertEqual(mac.focused, 1)
    }
}

final class WindowDragTests: DeskTestCase {
    private var mac = FakeMac([])
    private var desk = Desk(displays: [])
    private var tab = TabID()
    private var second = TabID()

    override func setUp() {
        mac = FakeMac([external, laptopRight])
        mac.add(1, "a", small)
        mac.add(2, "b", small)
        mac.add(3, "c", small)
        desk = start(mac, [external, laptopRight])
        tab = desk.active()
        second = desk.workspaces.addTab(selecting: false)!
        desk.setLayout(.even, of: tab)
        desk.setLayout(.even, of: desk.active(on: "lap"))
        desk.setFloating(3, true)
        mac.run(&desk, now: 1)
    }

    private func strip(_ display: DisplayArea = DisplayArea(bounds: .zero, usable: .zero), _ x: (StripLayout) -> CGFloat) -> CGPoint {
        let area = display.bounds == .zero ? external : display
        return CGPoint(x: area.bounds.minX + x(desk.stripLayout(on: area)), y: area.usable.minY - 10 - StripLayout.rowHeight)
    }

    private func end(of display: DisplayID = "ext") -> DropTarget {
        .newTab(display, at: TabSpot(index: desk.workspaces.strip(on: display)!.tabs.count))
    }

    private func target(_ window: WindowID, _ point: CGPoint, after wait: TimeInterval = 0) -> WindowDrag {
        var drag = WindowDrag(window: window)
        drag.update(pointer: point, desk: desk, now: 5)
        if wait > 0 { drag.update(pointer: point, desk: desk, now: 5 + wait) }
        return drag
    }

    func testDroppingOnATabMovesTheWindowAndStaysHere() {
        for window in [WindowID(1), 3] {
            let drag = target(window, strip { $0.entry(1).midX })
            XCTAssertEqual(drag.target, .tab(second))
            mac.frames[window]!.origin = CGPoint(x: 900, y: 60)
            XCTAssertTrue(desk.drop(window, on: drag.target!))
            mac.run(&desk, now: 6)
            XCTAssertEqual(desk.active(), tab)
            XCTAssertEqual(desk.workspaces.windows[window], second)
            XCTAssertFalse(desk.isFloating(window))
            XCTAssertNil(desk.workspaces.appRules[desk.records[window]!.info.bundleID])
            check(desk, mac)
        }
        XCTAssertEqual(mac.frames[2], external.usable)
    }

    func testPlusMakesATabAndIconsDoNothing() {
        XCTAssertNil(target(1, strip { $0.desktop.midX }).target)
        XCTAssertNil(target(1, strip { $0.settings.midX }).target)
        let drag = target(1, strip { $0.topPlus.midX })
        XCTAssertEqual(drag.target, end())
        desk.drop(1, on: drag.target!)
        XCTAssertEqual(desk.workspaces.strip(on: "ext")!.tabs.count, 3)
        XCTAssertEqual(desk.active(), tab)
        XCTAssertEqual(desk.workspaces.windows[1], desk.workspaces.strip(on: "ext")!.tabs[2].id)
    }

    func testTheEmptyStripRightOfPlusMakesATabAtTheEndAndStaysHere() {
        for window in [WindowID(1), 3] {
            for wait in [0, 0.5] {
                XCTAssertEqual(target(window, strip { $0.topPlus.maxX + 6 }, after: wait).target, end())
                XCTAssertEqual(target(window, strip { $0.settingsArea.minX - 1 }, after: wait).target, end())
            }
            let drag = target(window, strip { ($0.topPlus.maxX + $0.settingsArea.minX) / 2 })
            XCTAssertTrue(desk.drop(window, on: drag.target!))
            mac.run(&desk, now: 6)
            XCTAssertEqual(desk.active(), tab)
            XCTAssertEqual(desk.workspaces.windows[window], desk.workspaces.strip(on: "ext")!.tabs.last!.id)
            XCTAssertEqual(desk.workspaces.windows(in: desk.workspaces.windows[window]!), [window])
            XCTAssertFalse(desk.isFloating(window))
            check(desk, mac)
        }
        XCTAssertEqual(desk.workspaces.strip(on: "ext")!.tabs.count, 4)
    }

    func testTheEmptyStripOfAnotherDisplayMakesATabThere() {
        let drag = target(1, strip(laptopRight) { $0.settingsArea.minX - 1 })
        XCTAssertEqual(drag.target, end(of: "lap"))
        desk.drop(1, on: drag.target!)
        mac.run(&desk, now: 6)
        XCTAssertEqual(desk.workspaces.windows[1], desk.workspaces.strip(on: "lap")!.tabs.last!.id)
        check(desk, mac)
    }

    func testDroppingBetweenTabsMakesATabThere() {
        for x in [strip { $0.entry(0).maxX - 4 }, strip { $0.entry(1).minX + 4 }] {
            let drag = target(3, x)
            XCTAssertEqual(drag.target, .newTab("ext", at: TabSpot(index: 1)))
        }
        XCTAssertEqual(target(3, strip { $0.entry(0).minX + 2 }).target, .newTab("ext", at: TabSpot(index: 0)))
        XCTAssertEqual(target(3, strip { $0.entry(1).maxX - 2 }).target, .newTab("ext", at: TabSpot(index: 2)))
        XCTAssertTrue(desk.drop(3, on: .newTab("ext", at: TabSpot(index: 1))))
        mac.run(&desk, now: 6)
        let tabs = desk.workspaces.strip(on: "ext")!.tabs.map(\.id)
        XCTAssertEqual(tabs.count, 3)
        XCTAssertEqual([tabs[0], tabs[2]], [tab, second])
        XCTAssertEqual(desk.workspaces.windows[3], tabs[1])
        XCTAssertFalse(desk.isFloating(3))
        XCTAssertEqual(desk.records[3]?.tile, external.usable)
        XCTAssertEqual(desk.active(), tab)
        check(desk, mac)
    }

    func testAFloatingWindowDroppedOnANewTabTakesAnEmptyArea() {
        desk.changeSettings { $0.defaultLayout = .grid }
        XCTAssertTrue(desk.isFloating(3))
        XCTAssertTrue(desk.drop(3, on: end()))
        mac.run(&desk, now: 6)
        XCTAssertEqual(desk.workspaces.layout(of: desk.workspaces.windows[3]!).slots, [[3], [], [], []])
        XCTAssertFalse(desk.isFloating(3))
        check(desk, mac)
    }

    func testAFloatingWindowDroppedOnATabTakesAnEmptyAreaAndFloatsWhenThereIsNone() {
        desk.setLayout(.halves, of: second)
        desk.drop(1, on: .tab(second))
        mac.run(&desk, now: 6)
        desk.drop(3, on: .tab(second))
        mac.run(&desk, now: 7)
        XCTAssertEqual(desk.workspaces.layout(of: second).slots, [[1], [3]])
        XCTAssertFalse(desk.isFloating(3))
        desk.setFloating(2, true)
        mac.run(&desk, now: 8)
        desk.drop(2, on: .tab(second))
        mac.run(&desk, now: 9)
        XCTAssertEqual(desk.workspaces.layout(of: second).slots, [[1], [3]])
        XCTAssertTrue(desk.isFloating(2))
        check(desk, mac)
    }

    func testAWindowThatAlwaysFloatsKeepsFloatingInANewTab() {
        desk.alwaysFloat(3, true)
        mac.run(&desk, now: 2)
        desk.drop(3, on: end())
        mac.run(&desk, now: 6)
        XCTAssertTrue(desk.isFloating(3))
        XCTAssertEqual(desk.workspaces.layout(of: desk.workspaces.windows[3]!).slots.flatMap { $0 }, [])
        check(desk, mac)
    }

    func testTheGapSticksDuringADrag() {
        var drag = target(3, strip { $0.entry(1).minX + 2 })
        drag.update(pointer: strip { $0.entry(1).minX + TabLook(width: $0.topTabWidth).gapReach + 2 }, desk: desk, now: 6)
        XCTAssertEqual(drag.target, .newTab("ext", at: TabSpot(index: 1)))
        drag.update(pointer: strip { $0.entry(1).midX }, desk: desk, now: 7)
        XCTAssertEqual(drag.target, .tab(second))
        drag.update(pointer: strip { $0.entry(1).minX + TabLook(width: $0.topTabWidth).gapReach + 2 }, desk: desk, now: 8)
        XCTAssertEqual(drag.target, .tab(second))
    }

    func testTheOnlyWindowLeavesAnEmptyTabAndKeepsItsRule() {
        desk.assignApp("a", to: second)
        mac.run(&desk, now: 2)
        desk.drop(1, on: .newTab("ext", at: TabSpot(index: 1)))
        mac.run(&desk, now: 3)
        XCTAssertEqual(desk.workspaces.windows(in: second), [])
        XCTAssertNotNil(desk.workspaces.tab(second))
        XCTAssertEqual(desk.workspaces.appRules["a"], second)
        XCTAssertEqual(desk.workspaces.layout(of: desk.workspaces.windows[1]!).kind, .even)
        XCTAssertFalse(desk.workspaces.tab(desk.workspaces.windows[1]!)!.hasOwnName)
        check(desk, mac)
    }

    func testDroppingBetweenTabsOnAnotherDisplay() {
        let drag = target(1, strip(laptopRight) { $0.entry(0).minX + 2 })
        XCTAssertEqual(drag.target, .newTab("lap", at: TabSpot(index: 0)))
        desk.drop(1, on: drag.target!)
        mac.run(&desk, now: 6)
        XCTAssertEqual(desk.workspaces.windows[1], desk.workspaces.strip(on: "lap")!.tabs[0].id)
        check(desk, mac)
    }

    func testDroppingBetweenTabsAfterTheStripChanged() {
        let group = desk.workspaces.addToNewGroup(second)!
        desk.workspaces.ungroup(group)
        XCTAssertTrue(desk.drop(1, on: .newTab("ext", at: TabSpot(index: 9, group: group))))
        let made = desk.workspaces.windows[1]!
        XCTAssertEqual(desk.workspaces.strip(on: "ext")!.tabs.last?.id, made)
        XCTAssertNil(desk.workspaces.group(of: made))
        assertGroupsAreTidy(desk.workspaces)
    }

    func testDroppingOnOtherHandsItOver() {
        mac.add(4, "d", small)
        _ = observe(&desk, mac, now: 2)
        desk.workspaces.select(tab)
        mac.run(&desk, now: 2)
        let drag = target(1, strip { $0.other!.midX })
        XCTAssertEqual(drag.target, .tab(desk.other()))
        desk.drop(1, on: drag.target!)
        mac.run(&desk, now: 6)
        XCTAssertEqual(desk.workspaces.windows[1], desk.other())
        XCTAssertNil(desk.records[1]?.tile)
        check(desk, mac)
    }

    func testDockingWaitsForTheHoverAndFollowsThePointer() {
        let left = CGPoint(x: 100, y: external.usable.minY + 10)
        XCTAssertNil(target(3, left).target)
        XCTAssertNil(target(3, left, after: 0.2).target)
        XCTAssertNotNil(target(3, left).nextCheck)
        var drag = target(3, left, after: 0.4)
        XCTAssertEqual(drag.target, .dock(tab, slot: 0))
        XCTAssertEqual(drag.preview?.minX, 0)
        XCTAssertNil(drag.nextCheck)
        drag.update(pointer: CGPoint(x: 2500, y: left.y), desk: desk, now: 5.41)
        XCTAssertEqual(drag.target, .dock(tab, slot: 2))
        let preview = drag.preview
        drag.update(pointer: CGPoint(x: 2500, y: 700), desk: desk, now: 5.5)
        XCTAssertNil(drag.target)
        XCTAssertNil(drag.preview)
        drag.update(pointer: CGPoint(x: 2500, y: left.y), desk: desk, now: 5.6)
        XCTAssertNil(drag.target)
        drag.update(pointer: CGPoint(x: 2500, y: left.y), desk: desk, now: 6)
        desk.drop(3, on: drag.target!)
        mac.run(&desk, now: 7)
        XCTAssertFalse(desk.isFloating(3))
        XCTAssertEqual(mac.frames[3], preview)
    }

    func testTheCurrentTabAlsoDocks() {
        let point = strip { $0.entry(0).midX }
        if case .dock = target(3, point, after: 0.5).target {} else { XCTFail("\(point)") }
        XCTAssertNil(target(1, point, after: 0.5).target)
    }

    func testAFullLayoutStacksOnTheSlotUnderThePointer() {
        for id in WindowID(10)...11 {
            mac.add(id, "x\(id)", small)
            _ = observe(&desk, mac, now: 2)
            desk.moveByHand(id, to: tab)
        }
        desk.workspaces.select(tab)
        mac.run(&desk, now: 3)
        let drag = target(3, CGPoint(x: 700, y: external.usable.minY + 5), after: 0.5)
        XCTAssertEqual(drag.target, .dock(tab, slot: 1))
        XCTAssertEqual(drag.preview?.width, 640)
    }

    func testNoDockingInFreeTabsOrOther() {
        desk.setLayout(.free, of: tab)
        XCTAssertNil(target(3, CGPoint(x: 100, y: external.usable.minY + 5), after: 1).target)
        desk.moveByHand(3, to: desk.other())
        desk.workspaces.select(desk.other())
        XCTAssertNil(target(3, CGPoint(x: 100, y: external.usable.minY + 5), after: 1).target)
    }

    func testAcrossDisplays() {
        let point = strip(laptopRight) { $0.entry(0).midX }
        let there = desk.active(on: "lap")
        XCTAssertEqual(target(1, point).target, .tab(there))
        desk.drop(1, on: .tab(there))
        mac.run(&desk, now: 6)
        XCTAssertEqual(mac.frames[1], laptopRight.usable)
    }

    func testAlwaysFloatRuleStaysAfterDocking() {
        desk.alwaysFloat(3, true)
        mac.run(&desk, now: 2)
        desk.drop(3, on: .dock(tab, slot: 0))
        mac.run(&desk, now: 3)
        XCTAssertFalse(desk.isFloating(3))
        XCTAssertTrue(desk.alwaysFloats(3))
    }

    func testTabWindowOrDisplayGoneMidDrag() {
        let drag = target(1, strip { $0.entry(1).midX })
        desk.workspaces.close(second)
        let before = desk.workspaces.windows
        XCTAssertFalse(desk.drop(1, on: drag.target!))
        XCTAssertEqual(desk.workspaces.windows, before)

        var far = target(3, CGPoint(x: 2700, y: laptopRight.usable.minY + 5), after: 0.5)
        XCTAssertNotNil(far.target)
        desk.displaysChanged(to: [external])
        far.update(pointer: CGPoint(x: 2700, y: laptopRight.usable.minY + 5), desk: desk, now: 6)
        XCTAssertNil(far.target)

        _ = desk.remove([1], now: 7)
        XCTAssertFalse(desk.drop(1, on: end()))
        XCTAssertNil(target(1, strip { $0.topPlus.midX }).target)
    }

    func testOnlyAMoveStartsADrag() {
        let record = desk.records[1]!
        XCTAssertFalse(desk.isBeingMoved(1, at: record.home, version: record.version))
        XCTAssertTrue(desk.isBeingMoved(1, at: record.home.offsetBy(dx: 9, dy: 0), version: record.version))
        XCTAssertFalse(desk.isBeingMoved(1, at: record.home.insetBy(dx: 9, dy: 0), version: record.version))
        XCTAssertFalse(desk.isBeingMoved(1, at: record.home.offsetBy(dx: 9, dy: 0), version: record.version - 1))
    }
}

final class PreferencesTests: DeskTestCase {
    func testOldFilesLoadWithDefaultsAndChangesAreKept() throws {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(desk.saved)) as? [String: Any])
        var workspaces = try XCTUnwrap(json["workspaces"] as? [String: Any])
        for key in ["savedSettings", "floatingApps", "floatPlaces"] { workspaces[key] = nil }
        json["workspaces"] = workspaces
        let old = try JSONDecoder().decode(SavedDesk.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.settings, Preferences())
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)), Preferences())

        desk.changeSettings {
            $0.flashesShortcuts = false
            $0.defaultLayout = .grid
            $0.shortcuts.clear(.float)
        }
        let saved = try JSONDecoder().decode(SavedDesk.self, from: JSONEncoder().encode(desk.saved))
        XCTAssertEqual(saved.settings, desk.workspaces.settings)
        XCTAssertNil(saved.settings.shortcuts[.float])
    }

    func testDefaultsAffectOnlyNewTabsUntilApplied() {
        var desk = Desk(displays: [external])
        let first = desk.active()
        desk.changeSettings {
            $0.defaultLayout = .grid
            $0.defaultGap = 8
        }
        let new = desk.workspaces.addTab()!
        XCTAssertEqual(desk.workspaces.layout(of: first).kind, .even)
        XCTAssertEqual(desk.workspaces.layout(of: first).gap, 0)
        XCTAssertEqual(desk.workspaces.layout(of: new).kind, .grid)
        XCTAssertEqual(desk.workspaces.layout(of: new).gap, 8)
        desk.applyDefaultsToEveryTab()
        XCTAssertEqual(desk.workspaces.layout(of: first).kind, .grid)
        XCTAssertEqual(desk.workspaces.layout(of: first).gap, 8)
        XCTAssertEqual(desk.workspaces.layout(of: desk.other()).kind, .free)
    }

    func testSetupsSavedWithATallStripLoad() throws {
        var desk = Desk(displays: [external])
        desk.changeSettings { $0.defaultGap = 8 }
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(desk.workspaces.settings)) as? [String: Any])
        XCTAssertNil(json["usesTallStrip"])
        json["usesTallStrip"] = true
        XCTAssertEqual(try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: json)), desk.workspaces.settings)
    }

    func testSwitchingToOpenedAppsCanBeTurnedOff() {
        for switches in [true, false] {
            let mac = FakeMac([external])
            mac.add(1, "a", small)
            var desk = start(mac, [external])
            let home = desk.active()
            let away = desk.workspaces.addTab(selecting: false)!
            desk.assignApp("b", to: away)
            desk.changeSettings { $0.switchesToOpenedApps = switches }
            mac.add(2, "b", small)
            _ = observe(&desk, mac, .opened, now: 5)
            XCTAssertEqual(desk.active(), switches ? away : home)
            mac.add(3, "c", small)
            _ = observe(&desk, mac, .opened, now: 6)
            XCTAssertEqual(desk.active(), desk.other())
        }
    }

    func testRulesWithoutAnOpenWindow() {
        var desk = Desk(displays: [external])
        let first = desk.active()
        let second = desk.workspaces.addTab()!
        desk.addWindowRule("iterm", to: first)
        desk.setTab(second, for: .window("iterm", number: 1))
        XCTAssertEqual(desk.workspaces.slots(for: "iterm").map(\.tab), [second])
        desk.setTab(desk.other(), for: .window("iterm", number: 1))
        XCTAssertEqual(desk.workspaces.slots(for: "iterm").map(\.tab), [second])
        desk.removeRule(.window("iterm", number: 1))
        XCTAssertEqual(desk.workspaces.rules, [])
    }
}

final class ShortcutRuleTests: XCTestCase {
    func testDuplicatesAndPlainKeysAreRejected() {
        var shortcuts = Shortcuts()
        XCTAssertThrowsError(try shortcuts.set(Shortcuts()[.newTab]!, for: .closeTab)) {
            XCTAssertEqual($0 as? Shortcuts.Problem, .used(by: .newTab))
        }
        for plain in [Shortcut(8, []), Shortcut(8, .command), Shortcut(8, .control), Shortcut(8, [.option, .shift])] {
            XCTAssertThrowsError(try shortcuts.set(plain, for: .closeTab)) { XCTAssertEqual($0 as? Shortcuts.Problem, .tooPlain) }
        }
        XCTAssertTrue(shortcuts.areStandard)
        shortcuts.clear(.newTab)
        XCTAssertNoThrow(try shortcuts.set(Shortcuts()[.newTab]!, for: .closeTab))
        XCTAssertEqual(shortcuts.all.count, 38)
        XCTAssertNoThrow(try shortcuts.set(Shortcut(122, []), for: .newTab))
        XCTAssertEqual(shortcuts[.newTab]?.label, "F1")
    }

    func testOnlyNumbersMayUseOptionAlone() throws {
        XCTAssertEqual(ShortcutAction.numbers.map { Shortcuts()[.goTo($0)]?.text }, (1...9).map { "opt+\($0)" })
        XCTAssertEqual(Shortcuts()[.last]?.text, "ctrl+cmd+9")
        for text in ["opt+0", "opt+t", "opt+shift+1", "1", "shift+1"] { XCTAssertFalse(try XCTUnwrap(Shortcut(text: text)).isSafe, text) }
        var shortcuts = Shortcuts()
        try shortcuts.set(XCTUnwrap(Shortcut(text: "ctrl+cmd+1")), for: .goTo(1))
        try shortcuts.set(XCTUnwrap(Shortcut(text: "opt+1")), for: .goTo(1))
        XCTAssertTrue(shortcuts.areStandard)
    }

    func testNamesAreUniqueAndReadable() {
        XCTAssertEqual(Set(ShortcutAction.allCases.map(\.id)).count, ShortcutAction.allCases.count)
        XCTAssertEqual(Set(ShortcutAction.allCases.map(\.title)).count, ShortcutAction.allCases.count)
        XCTAssertEqual(Shortcuts()[.send(3)]?.label, "⌃⌥⌘3")
        XCTAssertFalse(Shortcuts().all.contains { $0.shortcut.label.contains("Key") })
    }
}

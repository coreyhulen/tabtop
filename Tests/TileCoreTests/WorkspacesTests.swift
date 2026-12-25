// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class WorkspacesTests: XCTestCase {
    private func make(_ names: [String], on display: String = "A") -> Workspaces {
        var w = Workspaces(displays: [display])
        w.rename(w.strips[0].tabs[0].id, to: names[0])
        for name in names.dropFirst() { w.rename(w.addTab()!, to: name) }
        return w
    }
    private func names(_ w: Workspaces, _ display: String = "A") -> [String] {
        w.strip(on: display)?.tabs.map(\.name) ?? []
    }
    private func id(_ w: Workspaces, _ name: String) -> TabID {
        w.strips.flatMap(\.tabs).first { $0.name == name }!.id
    }
    private func active(_ w: Workspaces, _ display: String = "A") -> String {
        w.tab(w.strip(on: display)!.activeID)!.name
    }

    func testStartsWithOneTabThatCannotClose() {
        var w = Workspaces(displays: ["A"])
        XCTAssertEqual(w.strips[0].tabs.count, 1)
        XCTAssertFalse(w.close(w.strips[0].tabs[0].id))
    }

    func testNewTabGoesLastOrRightOfNeighbor() {
        var w = make(["1", "2"])
        w.rename(w.addTab(after: id(w, "1"))!, to: "between")
        XCTAssertEqual(names(w), ["1", "between", "2"])
        XCTAssertEqual(active(w), "between")
    }

    func testDuplicateCopiesOnlyTheLook() {
        var w = make(["1", "2"])
        w.setColor(.rust, for: id(w, "1"))
        w.setIcon("star", for: id(w, "1"))
        w.assign(7, to: id(w, "1"))
        w.setAppRule("app", tab: id(w, "1"))
        let copy = w.addTab(after: id(w, "1"), copying: id(w, "1"))!
        XCTAssertEqual(w.tab(copy)?.color, .rust)
        XCTAssertEqual(w.tab(copy)?.icon, "star")
        XCTAssertEqual(w.tab(copy)?.name, "1")
        XCTAssertTrue(w.windows(in: copy).isEmpty)
        XCTAssertNotEqual(w.appRules["app"], copy)
    }

    func testBlankRenameReturnsToTheAutomaticName() {
        var w = make(["1"])
        XCTAssertEqual(w.tab(id(w, "1"))?.hasOwnName, true)
        w.rename(id(w, "1"), to: "  ")
        XCTAssertEqual(w.strips[0].tabs[0].hasOwnName, false)
    }

    func testNumbersAndWraparound() {
        var w = make(["1", "2", "3"])
        XCTAssertEqual(w.tabAt(position: 1), id(w, "1"))
        XCTAssertNil(w.tabAt(position: 4))
        XCTAssertNil(w.tabAt(position: 0))
        XCTAssertEqual(w.lastTab, id(w, "3"))
        XCTAssertEqual(w.tab(offsetFromActive: 1), id(w, "1"))
        w.select(id(w, "1"))
        XCTAssertEqual(w.tab(offsetFromActive: -1), id(w, "3"))
    }

    func testReorderAndNudgeStopAtTheEnds() {
        var w = make(["1", "2", "3"])
        w.reorder(id(w, "1"), to: 2)
        XCTAssertEqual(names(w), ["2", "3", "1"])
        w.nudge(id(w, "1"), by: 1)
        w.nudge(id(w, "2"), by: -1)
        XCTAssertEqual(names(w), ["2", "3", "1"])
        w.nudge(id(w, "1"), by: -1)
        XCTAssertEqual(names(w), ["2", "1", "3"])
    }

    func testClosingMovesWindowsToRightNeighborThenLeft() {
        var w = make(["1", "2", "3"])
        w.assign(5, to: id(w, "2"))
        w.select(id(w, "2"))
        w.close(id(w, "2"))
        XCTAssertEqual(w.windows[5], id(w, "3"))
        XCTAssertEqual(active(w), "3")
        w.close(id(w, "3"))
        XCTAssertEqual(w.windows[5], id(w, "1"))
        XCTAssertEqual(active(w), "1")
    }

    func testReopenRestoresPlaceWindowsAndRules() {
        var w = make(["1", "2", "3"])
        for window: WindowID in [5, 6, 7] { w.assign(window, to: id(w, "2")) }
        w.setAppRule("mail", tab: id(w, "2"))
        w.addTitleRule(bundleID: "web", contains: "docs", tab: id(w, "2"))
        w.close(id(w, "2"))
        XCTAssertNil(w.appRules["mail"])
        w.forget(6)
        w.moveByHand(7, to: id(w, "1"))
        w.reopen()
        XCTAssertEqual(names(w), ["1", "2", "3"])
        XCTAssertEqual(active(w), "2")
        XCTAssertEqual(w.windows(in: id(w, "2")), [5])
        XCTAssertEqual(w.windows[7], id(w, "1"))
        XCTAssertEqual(w.appRules["mail"], id(w, "2"))
        XCTAssertEqual(w.titleRules.count, 1)
        XCTAssertNil(w.reopen())
    }

    func testReopenDoesNotStealAReassignedApp() {
        var w = make(["1", "2"])
        w.setAppRule("mail", tab: id(w, "2"))
        w.close(id(w, "2"))
        w.setAppRule("mail", tab: id(w, "1"))
        w.reopen()
        XCTAssertEqual(w.appRules["mail"], id(w, "1"))
    }

    func testCloseOthersAndUndoOneByOne() {
        var w = make(["1", "2", "3", "4"])
        w.assign(9, to: id(w, "4"))
        w.closeOthers(keeping: id(w, "2"))
        XCTAssertEqual(names(w), ["2"])
        XCTAssertEqual(active(w), "2")
        XCTAssertEqual(w.windows[9], id(w, "2"))
        for _ in 0..<3 { w.reopen() }
        XCTAssertEqual(names(w), ["1", "2", "3", "4"])
        XCTAssertEqual(w.windows[9], id(w, "4"))
    }

    func testCloseToTheRight() {
        var w = make(["1", "2", "3", "4"])
        w.closeToRight(of: id(w, "2"))
        XCTAssertEqual(names(w), ["1", "2"])
        XCTAssertEqual(active(w), "2")
    }

    func testOneHomePerAppAndTitleRuleWins() {
        var w = make(["1", "2", "3"])
        w.setAppRule("web", tab: id(w, "1"))
        w.setAppRule("web", tab: id(w, "2"))
        w.addTitleRule(bundleID: "web", contains: " Docs ", tab: id(w, "3"))
        XCTAssertEqual(w.home(for: "web", title: "News"), id(w, "2"))
        XCTAssertEqual(w.home(for: "web", title: "my docs page"), id(w, "3"))
        XCTAssertNil(w.home(for: "other", title: "docs"))
        w.addTitleRule(bundleID: "web", contains: "", tab: id(w, "1"))
        w.addTitleRule(bundleID: "web", contains: "DOCS", tab: id(w, "1"))
        XCTAssertEqual(w.titleRules.count, 1)
        XCTAssertEqual(w.home(for: "web", title: "docs"), id(w, "1"))
    }

    func testMostRecentWindow() {
        var w = make(["1", "2"])
        for window: WindowID in [1, 2, 3] { w.assign(window, to: id(w, "1")) }
        w.touch(1)
        w.touch(3)
        XCTAssertEqual(w.mostRecent(in: id(w, "1")), 3)
        XCTAssertEqual(w.mostRecent(in: id(w, "1"), where: { $0 != 3 }), 1)
        XCTAssertNil(w.mostRecent(in: id(w, "2")))
    }

    func testSurvivesEncoding() throws {
        var w = make(["1", "2", "3"])
        w.assign(4, to: id(w, "2"))
        w.setStayPut("x", true)
        w.close(id(w, "1"))
        XCTAssertEqual(try JSONDecoder().decode(Workspaces.self, from: JSONEncoder().encode(w)), w)
    }

    func testUnplugMovesTabsToTheEndAndReplugReturnsThem() {
        var w = make(["a1", "a2"], on: "A")
        w.showDisplays(["A", "B"])
        w.rename(w.strip(on: "B")!.tabs[0].id, to: "b1")
        w.rename(w.addTab(on: "B")!, to: "b2")
        w.rename(w.addTab(on: "B")!, to: "b3")
        w.select(id(w, "b2"))
        w.assign(1, to: id(w, "b2"))
        let before = w
        w.showDisplays(["A"])
        XCTAssertEqual(names(w), ["a1", "a2", "b1", "b2", "b3"])
        XCTAssertEqual(active(w), "a2")
        XCTAssertEqual(w.windows[1], id(w, "b2"))
        XCTAssertEqual(w.focusedDisplay, "A")
        w.showDisplays(["A", "B"])
        XCTAssertEqual(w.strips, before.strips)
    }

    func testTabMovedByHandDoesNotReturn() {
        var w = make(["a1"], on: "A")
        w.showDisplays(["A", "B", "C"])
        w.rename(w.strip(on: "B")!.tabs[0].id, to: "b1")
        w.rename(w.addTab(on: "B")!, to: "b2")
        w.showDisplays(["A", "C"])
        w.moveTab(id(w, "b1"), toDisplay: "C")
        w.showDisplays(["A", "B", "C"])
        XCTAssertEqual(names(w, "B"), ["b2"])
        XCTAssertTrue(names(w, "C").contains("b1"))
    }

    func testLaptopClosedThenExternalSwappedForLaptop() {
        var w = make(["e1", "e2"], on: "ext")
        w.showDisplays(["ext", "lap"])
        w.rename(w.strip(on: "lap")!.tabs[0].id, to: "l1")
        w.showDisplays(["ext"])
        XCTAssertEqual(names(w, "ext"), ["e1", "e2", "l1"])
        w.showDisplays(["lap"])
        XCTAssertEqual(names(w, "lap"), ["l1", "e1", "e2"])
        w.showDisplays(["ext", "lap"])
        XCTAssertEqual(names(w, "ext"), ["e1", "e2"])
        XCTAssertEqual(names(w, "lap"), ["l1"])
    }

    func testQuickDisplayChangesNeverLoseOrRepeatATab() {
        var w = make(["1", "2", "3"], on: "A")
        w.showDisplays(["A", "B", "C"])
        for display in ["B", "C"] { w.rename(w.strip(on: display)!.tabs[0].id, to: display) }
        let all = Set(w.strips.flatMap(\.tabs).map(\.id))
        var random = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let present = ["A", "B", "C"].shuffled(using: &random).prefix(Int.random(in: 0...3))
            w.showDisplays(Array(present))
            let now = w.strips.flatMap(\.tabs).map(\.id)
            XCTAssertEqual(now.count, Set(now).count)
            XCTAssertTrue(all.isSubset(of: now))
            XCTAssertTrue(w.strips.allSatisfy { $0.index(of: $0.activeID) != nil })
        }
        w.showDisplays(["A", "B", "C"])
        XCTAssertEqual(names(w, "A"), ["1", "2", "3"])
        XCTAssertEqual(names(w, "B"), ["B"])
        XCTAssertEqual(names(w, "C"), ["C"])
    }

    func testUntouchedTabOfABorrowedDisplayIsNotKept() {
        var w = make(["1"], on: "A")
        w.showDisplays(["A", "projector"])
        w.showDisplays(["A"])
        XCTAssertEqual(names(w), ["1"])
    }

    func testMovingTheOnlyTabLeavesAFreshOne() {
        var w = make(["1"], on: "A")
        w.showDisplays(["A", "B"])
        w.moveTab(id(w, "1"), toDisplay: "B")
        XCTAssertEqual(names(w, "A"), ["New Tab"])
        XCTAssertEqual(names(w, "B"), ["New Tab", "1"])
        XCTAssertEqual(w.focusedDisplay, "B")
    }
}

final class StripLayoutTests: XCTestCase {
    private func strip(_ count: Int, width: CGFloat = 2560) -> StripLayout {
        StripLayout(width: width, entries: (0..<count).map { StripEntry(tabs: $0..<($0 + 1)) }, shown: nil)
    }

    func testTabsShrinkAndNeverOverflow() {
        for width: CGFloat in [1280, 1512, 2560] {
            for count in [1, 5, 20, 40] {
                let layout = strip(count, width: width)
                XCTAssertLessThanOrEqual(layout.topPlus.maxX, width)
                XCTAssertGreaterThan(layout.topTabWidth, 24, "\(count) tabs in \(width)")
            }
        }
        XCTAssertEqual(strip(1).topTabWidth, 220)
    }

    func testPlusSitsRightAfterTheLastTab() {
        let layout = strip(3)
        XCTAssertEqual(layout.topPlus.minX, layout.entry(2).maxX + 6)
    }

    func testHits() {
        let layout = strip(3)
        XCTAssertEqual(layout.hit(CGPoint(x: layout.entry(1).midX, y: 11), activeIndex: 0), .tab(1))
        XCTAssertEqual(layout.hit(CGPoint(x: TabLook(width: layout.topTabWidth).closeButton(in: layout.entry(2)).midX, y: 11), activeIndex: 0), .close(2))
        XCTAssertEqual(layout.hit(CGPoint(x: layout.topPlus.midX, y: 11), activeIndex: 0), .topPlus)
        XCTAssertEqual(layout.hit(CGPoint(x: 2000, y: 11), activeIndex: 0), .emptyTop)
        XCTAssertEqual(layout.hit(CGPoint(x: 2, y: 20), activeIndex: 0), .desktop)
        XCTAssertEqual(layout.hit(CGPoint(x: 2555, y: 0), activeIndex: 0), .settings)
    }

    func testTinyTabsHaveNoCloseButtonToHitByAccident() {
        let layout = strip(40, width: 1280)
        XCTAssertEqual(layout.hit(CGPoint(x: layout.entry(5).maxX - 8, y: 11), activeIndex: 5), .tab(5))
    }

    func testDropPlaceStaysInRange() {
        let group = TabGroup(color: .olive)
        let layout = StripLayout(width: 1512, entries: [StripEntry(group: group, tabs: 0..<3)], shown: group.id)
        XCTAssertEqual(layout.place(moving: 1, midX: -50), 0)
        XCTAssertEqual(layout.place(moving: 1, midX: 5000), 2)
        XCTAssertEqual(layout.place(moving: 0, midX: layout.slot(1).midX), 1)
    }
}

final class LimiterTests: XCTestCase {
    func testStopsRepeatsUntilThePeriodPasses() {
        var limiter = Limiter<Int>(limit: 2, period: 10)
        XCTAssertTrue(limiter.allow(1, now: 0))
        XCTAssertTrue(limiter.allow(1, now: 1))
        XCTAssertFalse(limiter.allow(1, now: 2))
        XCTAssertTrue(limiter.allow(2, now: 2))
        XCTAssertTrue(limiter.allow(1, now: 10.5))
    }
}

// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class DialogTests: PlacementTestCase {
    private let alert = CGRect(x: 1000, y: 500, width: 400, height: 200)

    private func openDialog(_ id: WindowID, _ app: String, _ mac: FakeMac, _ desk: inout Desk, frame: CGRect? = nil, now: TimeInterval = 10) {
        mac.dialogs.insert(id)
        mac.add(id, app, frame ?? alert)
        _ = observe(&desk, mac, .opened, now: now)
        mac.run(&desk, now: now)
    }

    func testADialogHidesAndReturnsWithTheTabOfItsWindow() {
        var (mac, desk, first, second) = twoTabs()
        openDialog(9, "a", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[9], first)
        XCTAssertEqual(mac.frames[9], alert)
        desk.workspaces.select(second)
        mac.run(&desk, now: 11)
        XCTAssertFalse(desk.workspaces.isVisible(9))
        check(desk, mac)
        desk.workspaces.select(first)
        mac.run(&desk, now: 12)
        XCTAssertEqual(mac.frames[9], alert)
        check(desk, mac)
    }

    func testADialogOfAnotherTabSwitchesThereUnlessItsAppStaysPut() {
        for stays in [false, true] {
            var (mac, desk, first, second) = twoTabs()
            desk.workspaces.setStayPut("b", stays)
            openDialog(9, "b", mac, &desk)
            XCTAssertEqual(desk.workspaces.windows[9], second)
            XCTAssertEqual(desk.active(), stays ? first : second)
            XCTAssertEqual(mac.focused, stays ? 1 : 9)
            check(desk, mac)
        }
    }

    func testADialogBelongsToTheLastUsedWindowOfItsApp() {
        var (mac, desk, first, second) = twoTabs()
        launch(3, "a", mac, &desk, now: 5)
        desk.moveByHand(3, to: second)
        desk.workspaces.select(second)
        _ = desk.focusChanged(to: 3, previousIsGone: false, now: 6)
        mac.run(&desk, now: 6)
        openDialog(9, "a", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[9], second)
        close(9, mac, &desk)
        desk.workspaces.select(first)
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 12)
        mac.run(&desk, now: 12)
        openDialog(10, "a", mac, &desk, now: 13)
        XCTAssertEqual(desk.workspaces.windows[10], first)
    }

    func testADialogFollowsItsWindowUntilItIsMovedByHand() {
        var (mac, desk, first, second) = twoTabs()
        openDialog(9, "a", mac, &desk)
        desk.moveByHand(1, to: second)
        mac.run(&desk, now: 11)
        XCTAssertEqual(desk.workspaces.windows[9], second)
        check(desk, mac)
        desk.moveByHand(9, to: first)
        mac.run(&desk, now: 12)
        XCTAssertEqual(desk.workspaces.windows[9], first)
        check(desk, mac)
    }

    func testADialogStaysInItsTabWhenItsWindowCloses() {
        var (mac, desk, first, _) = twoTabs()
        openDialog(9, "a", mac, &desk)
        close(1, mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[9], first)
        check(desk, mac)
    }

    func testClosingADialogFocusesTheWindowUsedBefore() {
        var (mac, desk, _, _) = twoTabs()
        _ = desk.focusChanged(to: 1, previousIsGone: false, now: 5)
        openDialog(9, "a", mac, &desk)
        _ = desk.focusChanged(to: 9, previousIsGone: false, now: 10.1)
        close(9, mac, &desk)
        XCTAssertEqual(mac.focused, 1)
    }

    func testADialogWithoutAWindowIsLeftAlone() {
        var (mac, desk, first, second) = twoTabs()
        openDialog(9, "new", mac, &desk)
        XCTAssertNil(desk.records[9])
        mac.minimized.insert(2)
        openDialog(10, "b", mac, &desk)
        XCTAssertNil(desk.records[10])
        desk.workspaces.select(second)
        mac.run(&desk, now: 11)
        XCTAssertEqual(mac.frames[9], alert)
        XCTAssertEqual(mac.frames[10], alert)
        XCTAssertNotEqual(first, second)
    }

    func testRulesAndLayoutsLeaveDialogsAlone() throws {
        var (mac, desk, first, second) = twoTabs()
        desk.setLayout(.thirds, of: first)
        desk.workspaces.addTitleRule(bundleID: "a", contains: "Save", tab: second)
        desk.setFloats(.all("a"), true)
        mac.run(&desk, now: 5)
        mac.titles[9] = "Save"
        openDialog(9, "a", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[9], first)
        XCTAssertEqual(mac.frames[9], alert)
        XCTAssertNil(desk.records[9]!.tile)
        XCTAssertNil(desk.rule(of: 9))
        XCTAssertFalse(desk.alwaysFloats(9))
        XCTAssertEqual(desk.lastUsed("a"), 1)
        XCTAssertFalse(desk.preview(of: first)!.floating.contains(9))
        _ = desk.observe(mac.infos(), arrival: .existing, versions: [:], sortsTitles: true, now: 11)
        XCTAssertEqual(desk.workspaces.windows[9], first)
        XCTAssertThrowsError(try desk.perform(.assignWindow(9, to: second)))
        XCTAssertThrowsError(try desk.perform(.alwaysFloatWindow(9, true)))
        XCTAssertThrowsError(try desk.perform(.floatWindow(9, false)))
    }

    func testADialogTakesNoWindowNumber() {
        var (mac, desk, first, second) = twoTabs()
        desk.assignWindow(1, to: first)
        _ = desk.workspaces.addSlot(of: "a", to: second)
        openDialog(9, "a", mac, &desk)
        XCTAssertNil(desk.workspaces.slot(of: 9))
        XCTAssertEqual(desk.workspaces.windows[9], first)
    }

    func testADialogUnderTheStripMovesDownAndKeepsItsSize() {
        var (mac, desk, _, _) = twoTabs()
        openDialog(9, "a", mac, &desk, frame: CGRect(x: 1000, y: 25, width: 400, height: 200))
        XCTAssertEqual(mac.frames[9], CGRect(x: 1000, y: external.usable.minY, width: 400, height: 200))
    }

    func testADialogThatBecomesANormalWindowFollowsTheRules() {
        var (mac, desk, _, second) = twoTabs()
        desk.workspaces.setAppRule("a", tab: second)
        openDialog(9, "a", mac, &desk)
        mac.dialogs = []
        _ = observe(&desk, mac, .opened, now: 11)
        mac.run(&desk, now: 11)
        XCTAssertFalse(desk.isDialog(9))
        XCTAssertEqual(desk.workspaces.windows[9], second)
        check(desk, mac)
    }

    func testDialogsKeepTheirTabAndPlaceAfterARestart() {
        var (mac, desk, first, second) = twoTabs()
        openDialog(9, "a", mac, &desk)
        desk.workspaces.select(second)
        mac.run(&desk, now: 11)
        var next = start(mac, [external], saved: desk.saved, journal: desk.journal())
        XCTAssertEqual(next.workspaces.windows[9], first)
        next.workspaces.select(first)
        mac.run(&next, now: 1)
        XCTAssertEqual(mac.frames[9], alert)
        check(next, mac)
        XCTAssertEqual(next.restoreOrders().first { $0.window == 9 }?.origin, alert.origin)
    }

    func testADialogOpenAtLaunchDoesNotSwitchTabs() {
        var (mac, desk, first, second) = twoTabs()
        mac.dialogs.insert(9)
        mac.add(9, "b", alert)
        _ = observe(&desk, mac, now: 10)
        mac.run(&desk, now: 10)
        XCTAssertEqual(desk.workspaces.windows[9], second)
        XCTAssertEqual(desk.active(), first)
        check(desk, mac)
    }

    func testADialogKeepsItsSizeOnASmallerDisplayAndOnQuit() {
        var (mac, desk, _, _) = twoTabs([external, laptopRight])
        let size = CGSize(width: 1800, height: 1200)
        openDialog(9, "a", mac, &desk, frame: CGRect(origin: CGPoint(x: 100, y: 100), size: size))
        desk.moveByHand(1, to: desk.active(on: "lap"))
        mac.run(&desk, now: 11)
        XCTAssertEqual(desk.workspaces.display(of: 9), "lap")
        XCTAssertEqual(mac.frames[9]?.origin, laptopRight.usable.origin)
        XCTAssertEqual(mac.frames[9]?.size, size)
        _ = observe(&desk, mac, now: 12)
        XCTAssertEqual(desk.records[9]?.home, mac.frames[9])
        XCTAssertTrue(desk.plan(focusing: false, now: 12).isEmpty)
        for order in desk.restoreOrders() { _ = mac.apply(order) }
        XCTAssertEqual(mac.frames[9]?.size, size)
    }
}

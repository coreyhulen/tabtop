// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class FullScreenTests: DeskTestCase {
    private let vm: WindowID = 1
    private let controlCenter: WindowID = 2
    private let browser: WindowID = 3

    private func info(_ mac: FakeMac, _ id: WindowID, isUnread: Bool = false) -> WindowInfo {
        WindowInfo(id: id, pid: mac.owners[id]!.pid, bundleID: mac.owners[id]!.bundle, frame: external.bounds,
                   isFullScreen: true, isUnread: isUnread)
    }

    private func setUpDesk() -> (mac: FakeMac, desk: Desk, vmTab: TabID, browserTab: TabID) {
        let mac = FakeMac([external])
        mac.add(vm, "vm", small)
        mac.add(controlCenter, "console", small)
        mac.add(browser, "browser", small)
        var desk = start(mac, [external])
        let vmTab = desk.workspaces.strips[0].activeID
        let browserTab = desk.workspaces.addTab(on: "ext")!
        desk.setLayout(.even, of: vmTab)
        desk.setLayout(.even, of: browserTab)
        desk.moveByHand(browser, to: browserTab)
        desk.assignApp("vm", to: vmTab)
        desk.workspaces.select(vmTab)
        desk.setFloating(controlCenter, true)
        mac.run(&desk, now: 1)
        _ = desk.observe([info(mac, vm)], arrival: .existing, versions: [:], now: 2)
        mac.run(&desk, focusing: false, now: 2)
        return (mac, desk, vmTab, browserTab)
    }

    private func switchTo(_ tab: TabID, _ desk: inout Desk, now: TimeInterval) -> Plan {
        desk.workspaces.select(tab)
        let plan = desk.plan(focusing: true, now: now)
        for order in plan.shows { _ = desk.confirm(order, landed: nil, asShown: true) }
        for order in plan.parks { _ = desk.confirm(order, landed: nil, asShown: false) }
        if let focus = plan.focus { _ = desk.focusChanged(to: focus, previousIsGone: false, now: now) }
        return plan
    }

    private func restartedWithoutReadingTheVM() throws -> (mac: FakeMac, desk: Desk, vmTab: TabID, browserTab: TabID) {
        var (mac, desk, vmTab, browserTab) = setUpDesk()
        _ = switchTo(browserTab, &desk, now: 3)
        let saved = try JSONDecoder().decode(SavedDesk.self, from: JSONEncoder().encode(desk.saved))
        let visible = mac.infos().filter { $0.id != vm }
        desk = Desk(displays: [external], saved: saved)
        _ = desk.observe(visible, arrival: .existing, versions: [:], now: 10)
        mac.run(&desk, focusing: false, now: 10)
        return (mac, desk, vmTab, browserTab)
    }

    func testAFullScreenWindowOnAnotherSpaceKeepsItsTabAfterARestart() throws {
        var (mac, desk, vmTab, browserTab) = try restartedWithoutReadingTheVM()
        let pid = mac.owners[vm]!.pid
        XCTAssertEqual(desk.unseenWindows(pid: pid), [vm])
        _ = desk.observe([info(mac, vm, isUnread: true)], arrival: .existing, versions: [:], now: 11)
        XCTAssertEqual(desk.unseenWindows(pid: pid), [])
        XCTAssertEqual(desk.workspaces.windows[vm], vmTab)
        XCTAssertEqual(desk.active(), browserTab)
        XCTAssertEqual(switchTo(vmTab, &desk, now: 12).focus, vm)
    }

    func testAnUnreadWindowKeepsItsTabWhenNoRulePlacesIt() throws {
        var (mac, desk, vmTab, _) = try restartedWithoutReadingTheVM()
        desk.workspaces.setAppRule("vm", tab: nil)
        _ = desk.observe([info(mac, vm, isUnread: true)], arrival: .existing, versions: [:], now: 11)
        XCTAssertEqual(desk.workspaces.windows[vm], vmTab)
    }

    func testSelectingATabPrefersItsFullScreenWindowOverALaterUsedFloatingOne() {
        var (_, desk, vmTab, browserTab) = setUpDesk()
        _ = desk.focusChanged(to: controlCenter, previousIsGone: false, now: 3)
        _ = switchTo(browserTab, &desk, now: 4)
        let plan = switchTo(vmTab, &desk, now: 5)
        XCTAssertEqual(plan.focus, vm)
        XCTAssertEqual(plan.raises, [])
        XCTAssertFalse(plan.shows.contains { $0.window == vm })
    }

    func testAFloatingWindowThatWasPickedIsStillFocused() {
        var (_, desk, _, browserTab) = setUpDesk()
        _ = switchTo(browserTab, &desk, now: 4)
        desk.bringToFront(controlCenter)
        XCTAssertEqual(desk.plan(focusing: true, now: 5).focus, controlCenter)
    }

    func testAFloatingWindowKeepsFocusWhileItsTabStays() {
        var (_, desk, _, _) = setUpDesk()
        _ = desk.focusChanged(to: vm, previousIsGone: false, now: 3)
        _ = desk.focusChanged(to: controlCenter, previousIsGone: false, now: 4)
        XCTAssertEqual(desk.plan(focusing: true, now: 5).focus, controlCenter)
    }

    func testLeavingAFullScreenWindowFocusesTheOtherTabAtOnce() {
        var (_, desk, vmTab, browserTab) = setUpDesk()
        _ = switchTo(vmTab, &desk, now: 3)
        let plan = switchTo(browserTab, &desk, now: 4)
        XCTAssertEqual(plan.focus, browser)
        XCTAssertFalse(plan.parks.contains { $0.window == vm })
    }

    func testAnAppWithoutAWindowInTheCurrentTabIsOutOfView() {
        var (mac, desk, vmTab, browserTab) = setUpDesk()
        _ = switchTo(browserTab, &desk, now: 3)
        XCTAssertFalse(desk.isInView(pid: mac.owners[vm]!.pid))
        XCTAssertFalse(desk.isInView(pid: 31_999))
        XCTAssertTrue(desk.isInView(pid: mac.owners[browser]!.pid))
        _ = switchTo(vmTab, &desk, now: 4)
        XCTAssertTrue(desk.isInView(pid: mac.owners[vm]!.pid))
    }
}

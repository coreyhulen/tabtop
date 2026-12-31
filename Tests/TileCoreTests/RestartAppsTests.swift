// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class RestartAppsTests: PlacementTestCase {
    private func choose(_ app: String, _ desk: inout Desk, _ value: Bool = true) throws { try desk.perform(.openAfterRestart(app, value)) }

    func testOnlyAppsWithATabAreChosenAndTheyFollowTheOrderOfTheTabs() throws {
        let (_, start, first, second) = twoTabs()
        var desk = start
        XCTAssertThrowsError(try choose("mail", &desk))
        XCTAssertThrowsError(try desk.perform(.openChosenApps()))
        try desk.perform(.floatRule(.all("mail"), true))
        XCTAssertThrowsError(try choose("mail", &desk))
        try desk.perform(.assignApp("mail", to: second))
        try desk.perform(.addWindowRule("web", to: first))
        try desk.perform(.addWindowRule("web", to: second))
        try desk.perform(.addTitleRule("notes", contains: "Plan", to: first))
        for app in ["mail", "web", "notes"] { try choose(app, &desk) }
        XCTAssertEqual(desk.workspaces.appsToOpenAfterRestart, ["notes", "web", "mail"])
        XCTAssertTrue(desk.workspaces.rules.allSatisfy(\.opensAfterRestart))
        try choose("web", &desk, false)
        XCTAssertEqual(desk.workspaces.appsToOpenAfterRestart, ["notes", "mail"])
        try desk.perform(.removeRule(.title("notes", contains: "Plan")))
        XCTAssertEqual(desk.workspaces.appsToOpenAfterRestart, ["mail"])
        XCTAssertEqual(desk.config.openAfterRestart, ["mail"])
    }

    func testTheChoiceIsSavedAndTabsSavedBeforeItExistedLoad() throws {
        let (mac, start, _, second) = twoTabs()
        var desk = start
        try desk.perform(.assignApp("mail", to: second))
        try choose("mail", &desk)
        XCTAssertEqual(try restart(mac, desk).workspaces.appsToOpenAfterRestart, ["mail"])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(desk.saved)) as? [String: Any])
        var workspaces = try XCTUnwrap(json["workspaces"] as? [String: Any])
        XCTAssertNotNil(workspaces.removeValue(forKey: "restartApps"))
        json["workspaces"] = workspaces
        let old = try JSONDecoder().decode(SavedDesk.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.workspaces.appsToOpenAfterRestart, [])
        XCTAssertEqual(old.workspaces.assignedApps(to: second), ["mail"])
    }

    func testAppsThatOpenAgainGoToTheirTabsWithoutSwitchingToThem() throws {
        for opensQuietly in [true, false] {
            let (mac, start, first, second) = twoTabs()
            var desk = start
            try desk.perform(.assignApp("mail", to: second))
            try choose("mail", &desk)
            if opensQuietly { try desk.perform(.openChosenApps()) }
            mac.add(9, "mail", small)
            desk.appLaunched(pid: mac.owners[9]!.pid, bundleID: "mail", now: 9)
            _ = observe(&desk, mac, .opened, now: 12)
            mac.run(&desk, now: 12)
            XCTAssertEqual(desk.workspaces.windows[9], second)
            XCTAssertEqual(desk.workspaces.strips[0].activeID, opensQuietly ? first : second)
            check(desk, mac)
            guard opensQuietly else { continue }
            launch(10, "mail", mac, &desk, now: 9 + Desk.quietLaunchPeriod + 1)
            XCTAssertEqual(desk.workspaces.strips[0].activeID, second)
        }
    }

    func testAnAppThatRunsWithoutAWindowIsNotTreatedAsOpenedAgain() throws {
        let (mac, start, _, second) = twoTabs()
        var desk = start
        try desk.perform(.assignApp("mail", to: second))
        try desk.perform(.assignApp("web", to: second))
        try choose("mail", &desk)
        try choose("web", &desk)
        try desk.perform(.openChosenApps(only: ["web"]))
        mac.add(9, "mail", small)
        desk.appLaunched(pid: mac.owners[9]!.pid, bundleID: "mail", now: 9)
        _ = observe(&desk, mac, .opened, now: 10)
        XCTAssertEqual(desk.workspaces.strips[0].activeID, second)
    }

    func testOpeningAnAppByHandAfterItWasOpenAlreadyStillSwitches() throws {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        try desk.perform(.assignApp("b", to: second))
        try choose("b", &desk)
        try desk.perform(.openChosenApps())
        XCTAssertEqual(desk.workspaces.strips[0].activeID, first)
        desk.appLaunched(pid: mac.owners[2]!.pid, bundleID: "b", now: 9)
        launch(9, "b", mac, &desk)
        XCTAssertEqual(desk.workspaces.strips[0].activeID, second)
    }

    private func numbered(quietly: Bool = true, titleRule: Bool = false) throws -> (mac: FakeMac, desk: Desk, tabs: [TabID]) {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        let tabs = [second] + (0..<4).map { _ in desk.addFreeTab(on: "ext") }
        for (index, tab) in tabs.enumerated() { try desk.perform(.addWindowRule("term", to: tab, number: index + 1)) }
        if titleRule { try desk.perform(.addTitleRule("term", contains: "logs", to: first)) }
        try choose("term", &desk)
        desk.workspaces.select(first)
        if quietly { try desk.perform(.openChosenApps()) }
        return (mac, desk, tabs)
    }

    private func comeBack(_ ids: ClosedRange<WindowID>, title: String? = nil, _ mac: FakeMac, _ desk: inout Desk) -> Int32 {
        for id in ids {
            mac.add(id, "term", small)
            mac.titles[id] = title
        }
        let pid = mac.owners[ids.lowerBound]!.pid
        desk.appLaunched(pid: pid, bundleID: "term", now: 9)
        let windows = mac.infos().filter { $0.pid == pid }
        XCTAssertTrue(desk.observe(windows, arrival: .opened, versions: [:], now: 10).isWaiting)
        XCTAssertEqual(desk.missingWindows(pid: pid, now: 10), 0)
        XCTAssertFalse(desk.observe(windows, arrival: .opened, versions: [:], now: 12).isWaiting)
        mac.run(&desk, now: 12)
        return pid
    }

    func testEachMissingWindowOpensInItsTabWithoutSwitchingToIt() throws {
        let (mac, start, tabs) = try numbered()
        var desk = start
        let shown = desk.active()
        let pid = comeBack(11...11, mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[11], tabs[0])
        for index in 1...4 {
            XCTAssertEqual(desk.missingWindows(pid: pid, now: 20), 5 - index)
            launch(WindowID(11 + index), "term", mac, &desk, now: 20)
            XCTAssertEqual(desk.workspaces.windows[WindowID(11 + index)], tabs[index])
            XCTAssertEqual(desk.active(), shown)
        }
        XCTAssertEqual(desk.missingWindows(pid: pid, now: 20), 0)
        check(desk, mac)
    }

    func testNothingIsMissingWhenEveryWindowCameBackOrTheAppWasOpenedByHandOrTooLate() throws {
        let (mac, start, _) = try numbered()
        var desk = start
        XCTAssertEqual(desk.missingWindows(pid: comeBack(11...15, mac, &desk), now: 20), 0)

        let (otherMac, byHand, _) = try numbered(quietly: false)
        desk = byHand
        XCTAssertEqual(desk.missingWindows(pid: comeBack(11...11, otherMac, &desk), now: 20), 0)

        let (lateMac, late, _) = try numbered()
        desk = late
        let pid = comeBack(11...11, lateMac, &desk)
        XCTAssertEqual(desk.missingWindows(pid: pid, now: 9 + Desk.quietLaunchPeriod - 1), 4)
        XCTAssertEqual(desk.missingWindows(pid: pid, now: 9 + Desk.quietLaunchPeriod), 0)
    }

    func testAWindowWithATitleRuleTakesNoNumber() throws {
        let (mac, start, _) = try numbered(titleRule: true)
        var desk = start
        let pid = comeBack(11...11, title: "logs", mac, &desk)
        XCTAssertEqual(desk.workspaces.windows[11], desk.active())
        XCTAssertEqual(desk.missingWindows(pid: pid, now: 20), 5)
    }

    func testItWaitsForSlowWindowsAndThenOpensOneAtATime() {
        var refill = WindowRefill(missing: 4, now: 10)
        XCTAssertEqual(refill.next(missing: 4, now: 10), .wait(5))
        refill.windowArrived(now: 14)
        XCTAssertEqual(refill.next(missing: 3, now: 15), .wait(4))
        XCTAssertEqual(refill.next(missing: 3, now: 19), .open)
        XCTAssertEqual(refill.next(missing: 3, now: 19), .wait(5))
        refill.windowArrived(now: 20)
        XCTAssertEqual(refill.next(missing: 2, now: 20), .wait(0.5))
        XCTAssertEqual(refill.next(missing: 2, now: 20.5), .open)
        refill.windowArrived(now: 21)
        XCTAssertEqual(refill.next(missing: 1, now: 21.5), .open)
        refill.windowArrived(now: 22)
        XCTAssertEqual(refill.next(missing: 0, now: 22.5), .done)
    }

    func testItNeverOpensMoreThanWereMissingAtFirst() {
        var refill = WindowRefill(missing: 2, now: 0)
        var opened = 0
        for second in stride(from: 5.0, to: 60, by: 1) where refill.next(missing: 5, now: second) == .open {
            opened += 1
            refill.windowArrived(now: second + 0.1)
        }
        XCTAssertEqual(opened, 2)
    }

    func testItStopsForGoodWhenNoWindowAnswersOrOneIsClosedOrTheMenuFails() {
        var unanswered = WindowRefill(missing: 3, now: 0)
        XCTAssertEqual(unanswered.next(missing: 3, now: 5), .open)
        XCTAssertEqual(unanswered.next(missing: 3, now: 10), .done)
        unanswered.windowArrived(now: 11)
        XCTAssertEqual(unanswered.next(missing: 2, now: 12), .done)

        var closed = WindowRefill(missing: 3, now: 0)
        XCTAssertEqual(closed.next(missing: 3, now: 5), .open)
        closed.windowArrived(now: 6)
        XCTAssertEqual(closed.next(missing: 4, now: 7), .done)

        var failed = WindowRefill(missing: 3, now: 0)
        XCTAssertEqual(failed.next(missing: 3, now: 5), .open)
        failed.stop()
        XCTAssertEqual(failed.next(missing: 3, now: 6), .done)
    }
}

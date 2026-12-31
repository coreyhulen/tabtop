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
}

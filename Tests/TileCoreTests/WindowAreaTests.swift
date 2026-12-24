// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class WindowAreaTests: PlacementTestCase {
    private func planned(_ kind: LayoutKind = .halves) throws -> (mac: FakeMac, desk: Desk, first: TabID, second: TabID) {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        for tab in [first, second] { desk.setLayout(kind, of: tab) }
        try reserve(1, first, 1, &desk)
        try reserve(2, second, 2, &desk)
        mac.run(&desk, now: 5)
        return (mac, desk, first, second)
    }

    private func reserve(_ number: Int, _ tab: TabID, _ area: Int?, _ desk: inout Desk) throws {
        try desk.perform(.addWindowRule("web", to: tab, number: number))
        try desk.perform(.setRuleArea(.window("web", number: number), area))
    }

    private func places(_ desk: Desk, _ tab: TabID) -> [[WindowID]] { desk.preview(of: tab)!.places }

    private func relaunch(_ ids: [WindowID], _ mac: FakeMac, _ desk: inout Desk, now: TimeInterval = 100) {
        desk.appLaunched(pid: 77, bundleID: "web", now: now)
        for id in ids {
            mac.add(id, "web", small)
            mac.owners[id]!.pid = 77
        }
        let web = mac.infos().filter { $0.bundleID == "web" }
        XCTAssertTrue(desk.observe(web, arrival: .opened, versions: [:], now: now + 1).isWaiting)
        XCTAssertFalse(desk.observe(web, arrival: .opened, versions: [:], now: now + 2.1).isWaiting)
        mac.run(&desk, now: now + 2.1)
    }

    func testFirstWindowTakesTheLeftOfOneTabAndTheSecondTheRightOfAnother() throws {
        let (mac, start, first, second) = try planned()
        var desk = start
        launch(11, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [[11], [1]])
        XCTAssertEqual(desk.active(), first)
        launch(12, "web", mac, &desk)
        XCTAssertEqual(places(desk, second), [[2], [12]])
        XCTAssertEqual(desk.active(), second)
        check(desk, mac)
    }

    func testWindowsThatOpenTogetherAreCountedByAgeNotByTheOrderTheyAreReported() throws {
        let (mac, start, first, second) = try planned()
        var desk = start
        relaunch([32, 31], mac, &desk)
        XCTAssertEqual(places(desk, first), [[31], [1]])
        XCTAssertEqual(places(desk, second), [[2], [32]])
        check(desk, mac)
    }

    func testALaunchWithFewerWindowsFillsTheFirstPlacesEvenIfOneLooksLikeTheSecond() throws {
        let (mac, start, first, second) = try planned()
        var desk = start
        launch(11, "web", title: "Docs", mac, &desk)
        launch(12, "web", title: "New Tab", mac, &desk)
        close(11, mac, &desk)
        close(12, mac, &desk)
        mac.titles[21] = "New Tab"
        relaunch([21], mac, &desk)
        XCTAssertEqual(places(desk, first), [[21], [1]])
        XCTAssertEqual(places(desk, second), [[2]])
    }

    func testANewWindowTakesThePlaceOfTheOneThatClosed() throws {
        let (mac, start, first, second) = try planned()
        var desk = start
        launch(11, "web", mac, &desk)
        launch(12, "web", mac, &desk)
        close(11, mac, &desk)
        XCTAssertEqual(places(desk, second), [[2], [12]])
        launch(13, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [[13], [1]])
        XCTAssertEqual(places(desk, second), [[2], [12]])
        check(desk, mac)
    }

    func testAReservedAreaHoldsWhileOtherWindowsComeAndGo() throws {
        let (mac, start, _, second) = twoTabs()
        var desk = start
        desk.setLayout(.thirds, of: second)
        desk.assignApp("c", to: second)
        try reserve(1, second, 3, &desk)
        launch(12, "web", mac, &desk)
        XCTAssertEqual(places(desk, second), [[2], [12]])
        launch(13, "c", mac, &desk)
        XCTAssertEqual(places(desk, second), [[2], [13], [12]])
        close(2, mac, &desk)
        XCTAssertEqual(places(desk, second), [[13], [12]])
        launch(14, "c", mac, &desk)
        XCTAssertEqual(places(desk, second), [[14], [13], [12]])
        check(desk, mac)
    }

    func testAWindowAloneInItsTabStaysInItsArea() throws {
        let (mac, start, _, second) = try planned()
        var desk = start
        close(2, mac, &desk)
        launch(11, "web", mac, &desk)
        launch(12, "web", mac, &desk)
        XCTAssertEqual(places(desk, second), [[12]])
        XCTAssertEqual(mac.frames[12], external.usable.divided(atDistance: external.usable.width / 2, from: .minXEdge).remainder)
    }

    func testAWindowReplacesWhatIsInItsAreaWhenEveryAreaIsTakenAndThatFloats() throws {
        let (mac, start, first, _) = try planned()
        var desk = start
        desk.assignApp("c", to: first)
        launch(5, "c", mac, &desk)
        XCTAssertEqual(places(desk, first), [[5], [1]])
        launch(11, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [[11], [1]])
        XCTAssertEqual(desk.preview(of: first)?.floating, [5])
        XCTAssertTrue(desk.isFloating(5))
        check(desk, mac)
        let again = try restart(mac, desk)
        XCTAssertEqual(places(again, first), [[11], [1]])
        XCTAssertTrue(again.isFloating(5))
        close(1, mac, &desk)
        XCTAssertEqual(places(desk, first), [[11]])
        XCTAssertTrue(desk.isFloating(5))
        check(desk, mac)
    }

    func testAWholeStackFloatsWhenItsAreaIsTakenOver() throws {
        let (mac, start, first, _) = try planned()
        var desk = start
        desk.assignApp("c", to: first)
        for id in [5, 6] as [WindowID] { launch(id, "c", mac, &desk) }
        desk.editLayout(of: first) { $0.order([[1, 6], [5]]) }
        mac.run(&desk, now: 11)
        launch(11, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [[11], [5]])
        XCTAssertTrue(desk.isFloating(1) && desk.isFloating(6))
        check(desk, mac)
    }

    func testTheNewestOfTwoWindowsWithTheSameAreaGetsItAndNeitherStacks() throws {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        desk.setLayout(.thirds, of: first)
        try reserve(1, first, 3, &desk)
        try reserve(2, first, 3, &desk)
        launch(11, "web", mac, &desk)
        launch(12, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [[1], [11], [12]])
        mac.run(&desk, now: 20)
        XCTAssertEqual(places(desk, first), [[1], [11], [12]])
        try reserve(3, first, 3, &desk)
        launch(13, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [[1], [11], [13]])
        XCTAssertTrue(desk.isFloating(12))
        check(desk, mac)
    }

    func testMovingItByHandLastsUntilItCloses() throws {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        desk.setLayout(.thirds, of: first)
        desk.assignApp("c", to: first)
        try reserve(1, first, 1, &desk)
        launch(11, "web", mac, &desk)
        try desk.perform(.orderWindows(first, [[1], [11]]))
        mac.run(&desk, now: 12)
        XCTAssertEqual(places(desk, first), [[1], [11]])
        launch(5, "c", mac, &desk)
        XCTAssertEqual(places(desk, first), [[1], [11], [5]])
        close(11, mac, &desk)
        launch(12, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [[12], [1], [5]])
    }

    func testMinimizingAndTabtopRestartingKeepTheArea() throws {
        let (mac, start, _, second) = try planned()
        var desk = start
        launch(11, "web", mac, &desk)
        launch(12, "web", mac, &desk)
        var info = desk.records[12]!.info
        info.isMinimized = true
        _ = desk.observe([info], arrival: .existing, versions: [:], now: 13)
        mac.run(&desk, now: 13)
        XCTAssertEqual(places(desk, second), [[2]])
        info.isMinimized = false
        _ = desk.observe([info], arrival: .existing, versions: [:], now: 14)
        mac.run(&desk, now: 14)
        XCTAssertEqual(places(desk, second), [[2], [12]])
        let again = try restart(mac, desk)
        XCTAssertEqual(places(again, second), [[2], [12]])
        XCTAssertEqual(again.workspaces.slots(for: "web").map(\.area), [1, 2])
    }

    func testChoosingAnAreaMovesTheOpenWindow() throws {
        let (mac, start, first, _) = try planned()
        var desk = start
        launch(11, "web", mac, &desk)
        try desk.perform(.setRuleArea(.window("web", number: 1), 2))
        mac.run(&desk, now: 12)
        XCTAssertEqual(places(desk, first), [[1], [11]])
        try desk.perform(.setRuleArea(.window("web", number: 1), nil))
        mac.run(&desk, now: 13)
        XCTAssertEqual(places(desk, first), [[1], [11]])
        check(desk, mac)
    }

    func testAnAreaBeyondTheLayoutIsTheLastOneAndFreeLayoutsIgnoreIt() throws {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        desk.setLayout(.halves, of: first)
        try reserve(1, first, 4, &desk)
        launch(11, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [[1], [11]])
        desk.setLayout(.free, of: first)
        close(11, mac, &desk)
        launch(12, "web", mac, &desk)
        XCTAssertEqual(places(desk, first), [])
        XCTAssertEqual(desk.workspaces.windows[12], first)
        check(desk, mac)
    }

    func testAnAreaTilesTheWindowWhereNewWindowsFloatButAlwaysFloatWins() throws {
        let (mac, start, first, _) = try planned()
        var desk = start
        desk.setTilesNewWindows(false, of: first)
        launch(11, "web", mac, &desk)
        XCTAssertFalse(desk.isFloating(11))
        close(11, mac, &desk)
        desk.setFloats(.window("web", number: 1), true)
        launch(12, "web", mac, &desk)
        XCTAssertTrue(desk.isFloating(12))
    }

    func testMovingARuleToAnotherTabForgetsItsAreaAndReopeningATabBringsItBack() throws {
        let (_, start, first, second) = try planned()
        var desk = start
        try desk.perform(.moveRule(.window("web", number: 1), to: second))
        XCTAssertNil(desk.workspaces.slots(for: "web")[0].area)
        try desk.perform(.closeTab(second))
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.area), [nil, nil])
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [first, first])
        try desk.perform(.reopenTab)
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.area), [nil, 2])
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.tab), [second, second])
    }

    func testNumberedRulesTakeTheOldestOpenWindowFirst() throws {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        launch(11, "web", mac, &desk)
        launch(12, "web", mac, &desk)
        try reserve(1, first, 1, &desk)
        try reserve(2, second, 2, &desk)
        XCTAssertEqual(desk.workspaces.windows[11], first)
        XCTAssertEqual(desk.workspaces.windows[12], second)
        XCTAssertThrowsError(try desk.perform(.addWindowRule("web", to: first, number: 2)))
        XCTAssertThrowsError(try desk.perform(.addWindowRule("web", to: first, number: 0)))
        XCTAssertThrowsError(try desk.perform(.setRuleArea(.window("web", number: 1), 5)))
        XCTAssertThrowsError(try desk.perform(.setRuleArea(.window("web", number: 9), 1)))
        XCTAssertThrowsError(try desk.perform(.setRuleArea(.all("web"), 1)))
    }

    func testSetupsFromBeforeAreasLoadAndNewOnesKeepTheirAreas() throws {
        let (mac, start, first, _) = try planned()
        var desk = start
        let config = desk.config
        XCTAssertEqual(config.rules?.map(\.area), [1, 2])
        try desk.perform(.applyConfig(try Config.decode(config.encoded())))
        XCTAssertEqual(desk.config, config)
        let old = try Config.decode(config.encoded().replacingOccurrences(of: "\"area\" : [12],\n", with: "", options: .regularExpression))
        XCTAssertEqual(old.rules?.map(\.area), [nil, nil])
        try desk.perform(.applyConfig(old))
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.area), [nil, nil])
        var bad = config
        bad.rules![0].area = 7
        XCTAssertThrowsError(try desk.perform(.applyConfig(bad)))
        bad.rules![0].area = 1
        bad.rules![0].window = nil
        XCTAssertThrowsError(try desk.perform(.applyConfig(bad)))

        let saved = try JSONEncoder().encode(start.saved)
        let text = String(decoding: saved, as: UTF8.self)
        XCTAssertTrue(text.contains("\"area\""))
        let before = text.replacingOccurrences(of: "\"area\":[12],", with: "", options: .regularExpression).replacingOccurrences(of: ",\"area\":[12]", with: "", options: .regularExpression)
        XCTAssertFalse(before.contains("\"area\""))
        let again = self.start(mac, [external], saved: try JSONDecoder().decode(SavedDesk.self, from: Data(before.utf8)))
        XCTAssertEqual(again.workspaces.slots(for: "web").map(\.number), [1, 2])
        XCTAssertEqual(again.workspaces.layout(of: first).kind, .halves)
    }

    func testEveryLayoutNamesAsManyAreasAsItHas() {
        for kind in LayoutKind.allCases {
            XCTAssertEqual(kind.areaNames.count, kind.capacity)
            XCTAssertEqual(Set(kind.areaNames).count, kind.capacity)
            XCTAssertLessThanOrEqual(kind.capacity, LayoutKind.mostAreas)
            let frames = kind.picture(in: CGRect(x: 0, y: 0, width: 1200, height: 800), gap: 0)
            for (name, frame) in zip(kind.areaNames, frames) {
                if name.contains("left") { XCTAssertEqual(frame.minX, 0) }
                if name.contains("right") { XCTAssertEqual(frame.maxX, 1200) }
                if name.contains("top") { XCTAssertEqual(frame.minY, 0) }
                if name.contains("bottom") { XCTAssertEqual(frame.maxY, 800) }
            }
        }
    }

    private func readTitles(_ mac: FakeMac, _ desk: inout Desk, now: TimeInterval) {
        _ = desk.observe(mac.infos().filter { $0.bundleID == "web" }, arrival: .existing, versions: [:], sortsTitles: true, now: now)
        mac.run(&desk, now: now)
    }

    private func reserveTitle(_ text: String, _ tab: TabID, _ area: Int?, _ desk: inout Desk) throws {
        try desk.perform(.addTitleRule("web", contains: text, to: tab))
        try desk.perform(.setRuleArea(.title("web", contains: text), area))
    }

    func testAWindowWithAPinnedTitleOpensInItsArea() throws {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        desk.setLayout(.halves, of: first)
        try reserveTitle("Inbox", first, 1, &desk)
        launch(11, "web", title: "My inbox", mac, &desk)
        XCTAssertEqual(places(desk, first), [[11], [1]])
        launch(12, "web", title: "Inbox again", mac, &desk)
        XCTAssertEqual(places(desk, first).filter { $0.contains(12) }, [[12]])
        XCTAssertTrue(places(desk, first).allSatisfy { $0.count == 1 })
        XCTAssertEqual(places(desk, first)[0], [12])
        check(desk, mac)
    }

    func testATitleThatComesLateStillTakesItsArea() throws {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        desk.setLayout(.halves, of: first)
        desk.assignApp("web", to: first)
        try reserveTitle("Inbox", first, 1, &desk)
        launch(11, "web", title: "New Tab", mac, &desk)
        XCTAssertEqual(places(desk, first), [[11], [1]])
        try desk.perform(.orderWindows(first, [[1], [11]]))
        mac.run(&desk, now: 11)
        XCTAssertEqual(places(desk, first), [[1], [11]])
        mac.titles[11] = "Inbox"
        _ = observe(&desk, mac, now: 12)
        mac.run(&desk, now: 12)
        XCTAssertEqual(places(desk, first), [[11], [1]])
        check(desk, mac)
        mac.titles[11] = "Something else"
        _ = observe(&desk, mac, now: 13)
        mac.run(&desk, now: 13)
        XCTAssertEqual(places(desk, first), [[11], [1]])
    }

    func testPinningAnOpenWindowByTitleLeavesOthersWithThatTitleAlone() throws {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        desk.setLayout(.thirds, of: first)
        desk.assignApp("web", to: first)
        launch(11, "web", title: "Inbox", mac, &desk)
        launch(12, "web", title: "Inbox", mac, &desk)
        XCTAssertEqual(places(desk, first), [[1], [11], [12]])
        try reserveTitle("Inbox", first, 3, &desk)
        readTitles(mac, &desk, now: 20)
        XCTAssertEqual(places(desk, first), [[1], [11], [12]])
        XCTAssertEqual(desk.records[12]!.areaTitle, "Inbox")
        XCTAssertNil(desk.records[11]!.areaTitle)
        try desk.perform(.setRuleArea(.title("web", contains: "Inbox"), 1))
        mac.run(&desk, now: 21)
        XCTAssertEqual(places(desk, first)[0], [12])
        check(desk, mac)
    }

    func testAnOpenWindowMovesToTheAreaOfANewTitleRule() throws {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        desk.setLayout(.halves, of: second)
        desk.assignApp("web", to: first)
        launch(11, "web", title: "Inbox", mac, &desk)
        try reserveTitle("Inbox", second, 1, &desk)
        readTitles(mac, &desk, now: 20)
        XCTAssertEqual(places(desk, second), [[11], [2]])
    }

    func testAnOpenWindowTakesTheChosenNumberAndOneWindowHasOneNumber() throws {
        let (mac, start, first, second) = try planned()
        var desk = start
        launch(11, "web", mac, &desk)
        launch(12, "web", mac, &desk)
        try desk.perform(.assignWindow(11, to: first, number: 4))
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.number), [2, 4])
        XCTAssertEqual(desk.workspaces.slot(of: 11)?.slot.number, 4)
        try desk.perform(.assignWindow(11, to: first, number: 2))
        XCTAssertEqual(desk.workspaces.slots(for: "web").map(\.number), [2])
        XCTAssertEqual(desk.workspaces.slot(of: 11)?.slot.number, 2)
        XCTAssertEqual(desk.workspaces.slots(for: "web")[0].tab, first)
        XCTAssertNil(desk.workspaces.slot(of: 12))
        XCTAssertEqual(desk.workspaces.windows[12], second)
        XCTAssertThrowsError(try desk.perform(.assignWindow(11, to: first, number: 0)))
    }

    func testTitleAreasAreSavedAndExportedAndOldTitleRulesLoad() throws {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        try reserveTitle("Inbox", first, 2, &desk)
        let rule = AppRule.title("web", contains: "Inbox")
        let config = desk.config
        XCTAssertEqual(config.rules?.first { $0.titleContains == "Inbox" }?.area, 2)
        var other = self.start(mac, [external], saved: desk.saved)
        XCTAssertEqual(other.workspaces.rules.first { $0.rule == rule }?.area, 2)
        try other.perform(.applyConfig(Config.decode(config.encoded())))
        XCTAssertEqual(other.config, config)
        let text = String(decoding: try JSONEncoder().encode(desk.saved), as: UTF8.self)
        let old = text.replacingOccurrences(of: "\"area\":2,", with: "").replacingOccurrences(of: ",\"area\":2", with: "")
        XCTAssertFalse(old.contains("\"area\""))
        let again = self.start(mac, [external], saved: try JSONDecoder().decode(SavedDesk.self, from: Data(old.utf8)))
        XCTAssertEqual(again.workspaces.rules.first { $0.rule == rule }?.tab, first)
        XCTAssertNil(again.workspaces.rules.first { $0.rule == rule }?.area)
        try desk.perform(.addTitleRule("web", contains: "inbox", to: first))
        XCTAssertEqual(desk.workspaces.titleRules.map(\.area), [2])
        try desk.perform(.moveRule(.title("web", contains: "inbox"), to: second))
        XCTAssertEqual(desk.workspaces.titleRules.map(\.area), [nil])
    }

    func testPinsFollowTheWindowsDraggedInTheEditor() throws {
        let (mac, start, first, _) = twoTabs()
        var desk = start
        desk.setLayout(.thirds, of: first)
        desk.assignApp("web", to: first)
        launch(11, "web", mac, &desk)
        launch(12, "web", mac, &desk)
        try desk.perform(.assignWindow(11, to: first, number: 1))
        try desk.perform(.setRuleArea(.window("web", number: 1), 2))
        mac.run(&desk, now: 12)
        XCTAssertEqual(places(desk, first), [[1], [11], [12]])
        var draft = LayoutDraft(tab: first)
        draft.pin(12, "web", title: "Docs", area: 3)
        draft.tile(12, .replace(1), from: draft.applied(to: desk).desk.preview(of: first)!)
        let result = draft.applied(to: desk).desk
        XCTAssertEqual(places(result, first), [[1], [12], [11]])
        XCTAssertEqual(result.workspaces.slots(for: "web").map(\.area), [3])
        XCTAssertEqual(result.workspaces.titleRules.map(\.area), [2])
        var renamed = LayoutDraft(tab: first)
        renamed.name = "Only a name"
        XCTAssertEqual(renamed.applied(to: desk).desk.workspaces.slots(for: "web").map(\.area), [2])
    }

    func testDraftKeepsDragsAndReservesAreasTogether() throws {
        let (mac, start, first, _) = try planned(.thirds)
        var desk = start
        launch(11, "web", mac, &desk)
        var draft = LayoutDraft(tab: first)
        draft.tile(11, .swap(with: 1), from: desk.preview(of: first)!)
        XCTAssertEqual(places(draft.applied(to: desk).desk, first), [[1], [11]])
        draft.reserve(1, for: .window("web", number: 1), window: 11, from: draft.applied(to: desk).desk.preview(of: first)!)
        XCTAssertEqual(places(draft.applied(to: desk).desk, first), [[11], [1]])
    }
}

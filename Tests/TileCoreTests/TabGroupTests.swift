// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

func assertGroupsAreTidy(_ w: Workspaces, file: StaticString = #filePath, line: UInt = #line) {
    var seen: Set<GroupID> = []
    for strip in w.strips {
        var last: GroupID?
        for tab in strip.tabs {
            if let group = tab.group, group != last {
                XCTAssertTrue(seen.insert(group).inserted, "split group", file: file, line: line)
                XCTAssertNotNil(w.group(group), file: file, line: line)
            }
            last = tab.group
        }
        let layout = StripLayout(width: 1512, entries: w.stripEntries(on: strip.display), shown: w.shownGroup(on: strip.display))
        XCTAssertEqual(layout.entries.flatMap { Array($0.tabs) }, Array(strip.tabs.indices), "a tab without a place", file: file, line: line)
        XCTAssertEqual(layout.shown == nil, w.groups(on: strip.display).isEmpty, file: file, line: line)
        if let index = strip.activeIndex { XCTAssertNotNil(layout.tab(index), "active tab hidden", file: file, line: line) }
        XCTAssertNil(w.other(on: strip.display)?.group, file: file, line: line)
    }
    XCTAssertEqual(Set(w.allGroups.map(\.id)), seen, "empty group", file: file, line: line)
}

final class TabGroupTests: XCTestCase {
    private func make(_ count: Int, on displays: [DisplayID] = ["A"]) -> Workspaces {
        var w = Workspaces(displays: displays)
        w.rename(w.strips[0].tabs[0].id, to: "1")
        for name in 2...count { w.rename(w.addTab(on: "A")!, to: "\(name)") }
        return w
    }

    private func id(_ w: Workspaces, _ name: String) -> TabID { w.strips.flatMap(\.tabs).first { $0.name == name }!.id }
    private func names(_ w: Workspaces, _ display: DisplayID = "A") -> [String] { w.strip(on: display)!.tabs.map(\.name) }
    private func active(_ w: Workspaces, _ display: DisplayID = "A") -> String { w.tab(w.strip(on: display)!.activeID)!.name }

    private func grouped(_ members: [String], of count: Int, on displays: [DisplayID] = ["A"]) -> (Workspaces, GroupID) {
        var w = make(count, on: displays)
        let group = w.addToNewGroup(id(w, members[0]))!
        for name in members.dropFirst() { w.add(id(w, name), to: group) }
        return (w, group)
    }

    private func members(_ w: Workspaces, _ group: GroupID) -> [String] { w.members(of: group).map { w.tab($0)!.name } }

    func testAddingFromAnywhereKeepsMembersTogether() {
        let (w, group) = grouped(["2", "5", "1"], of: 5)
        XCTAssertEqual(names(w), ["2", "5", "1", "3", "4"])
        XCTAssertEqual(members(w, group), ["2", "5", "1"])
        assertGroupsAreTidy(w)
    }

    func testANewTabInANewGroupGoesToTheEndOfItsDisplayAndIsAloneInTheGroup() throws {
        let area = CGRect(x: 0, y: 0, width: 1000, height: 800)
        var desk = Desk(displays: ["A", "B"].map { DisplayArea(id: $0, bounds: area, usable: area) })
        try desk.perform(.newGroup(desk.workspaces.strips[1].tabs[0].id))
        for selects in [false, true] {
            let before = desk.workspaces.strips[1].activeID
            let made = try desk.perform(.newTabInNewGroup(on: "B", selects: selects))
            let (tab, group) = (try XCTUnwrap(made.tab), try XCTUnwrap(made.group))
            XCTAssertEqual(desk.workspaces.strips[1].tabs.last?.id, tab)
            XCTAssertEqual(desk.workspaces.members(of: group), [tab])
            XCTAssertEqual(desk.workspaces.strips[1].activeID, selects ? tab : before)
            assertGroupsAreTidy(desk.workspaces)
        }
        XCTAssertEqual(desk.workspaces.strips[0].tabs.count, 1)
        XCTAssertThrowsError(try desk.perform(.newTabInNewGroup(on: "nowhere")))
    }

    func testNewGroupsGetDifferentColors() {
        var w = make(7)
        for tab in w.strips[0].tabs { w.addToNewGroup(tab.id) }
        XCTAssertEqual(Set(w.allGroups.map(\.color)).count, 7)
    }

    func testNewGroupsGetDifferentEmojiUntilAllAreUsed() {
        var w = make(GroupEmoji.all.count + 1)
        for tab in w.strips[0].tabs.dropLast() { w.addToNewGroup(tab.id) }
        XCTAssertEqual(Set(w.allGroups.compactMap(\.icon)), Set(GroupEmoji.all))
        let extra = w.addToNewGroup(w.strips[0].tabs.last!.id)!
        XCTAssertTrue(GroupEmoji.all.contains(w.group(extra)?.icon ?? ""))
    }

    func testTheEmojiOfANewGroupCanBeRemoved() {
        var (w, group) = grouped(["1"], of: 2)
        w.setGroupIcon(nil, for: group)
        XCTAssertNil(w.group(group)?.icon)
    }

    func testLeavingAGroupLandsRightAfterItAndEmptyGroupsVanish() {
        var (w, group) = grouped(["2", "3"], of: 4)
        w.removeFromGroup(id(w, "2"))
        XCTAssertEqual(names(w), ["1", "3", "2", "4"])
        w.removeFromGroup(id(w, "3"))
        XCTAssertEqual(names(w), ["1", "3", "2", "4"])
        XCTAssertNil(w.group(group))
        assertGroupsAreTidy(w)
    }

    func testTheTopRowKeepsTheOrderOfTabsAndGroups() {
        var (w, group) = grouped(["2", "3"], of: 5)
        XCTAssertEqual(w.stripEntries(on: "A").map(\.tabs), [0..<1, 1..<3, 3..<4, 4..<5])
        XCTAssertEqual(w.stripEntries(on: "A").map { $0.group?.id }, [nil, group, nil, nil])
        let second = w.addToNewGroup(id(w, "4"))!
        XCTAssertEqual(w.stripEntries(on: "A").map { $0.group?.id }, [nil, group, second, nil])
    }

    func testAGroupWithoutAColorIsSavedSoThatOlderVersionsCanReadIt() throws {
        var (w, group) = grouped(["2", "3"], of: 3)
        w.setGroupColor(nil, for: group)
        let data = try JSONEncoder().encode(w)
        XCTAssertNil(try XCTUnwrap(JSONDecoder().decode(Workspaces.self, from: data).group(group)).color)
        let saved = try JSONEncoder().encode(XCTUnwrap(w.group(group)))
        struct OlderGroup: Decodable { let color: TabColor }
        XCTAssertEqual(try JSONDecoder().decode(OlderGroup.self, from: saved).color, .gunmetal)
        let next = try XCTUnwrap(w.addToNewGroup(id(w, "1")))
        XCTAssertNotNil(w.group(next)?.color)
    }

    func testTheSecondRowShowsTheGroupYouWereInLast() throws {
        var (w, first) = grouped(["2", "3"], of: 5)
        XCTAssertEqual(w.shownGroup(on: "A"), first)
        let second = w.addToNewGroup(id(w, "4"))!
        w.select(id(w, "4"))
        XCTAssertEqual(w.shownGroup(on: "A"), second)
        w.select(id(w, "1"))
        XCTAssertEqual(w.shownGroup(on: "A"), second)
        XCTAssertEqual(try JSONDecoder().decode(Workspaces.self, from: JSONEncoder().encode(w)).shownGroup(on: "A"), second)
        w.ungroup(second)
        XCTAssertEqual(w.shownGroup(on: "A"), first)
        w.select(id(w, "3"))
        w.select(id(w, "1"))
        XCTAssertEqual(w.lastUsedTab(in: first), id(w, "3"))
        w.ungroup(first)
        XCTAssertNil(w.shownGroup(on: "A"))
    }

    func testOtherAndAnotherDisplayLeaveTheSecondRowAsItIs() {
        var (w, group) = grouped(["2", "3"], of: 4, on: ["A", "B"])
        w.select(id(w, "2"))
        w.select(w.strip(on: "B")!.activeID)
        XCTAssertEqual(w.shownGroup(on: "A"), group)
        w.select(w.other(on: "A")!.id)
        XCTAssertEqual(w.shownGroup(on: "A"), group)
        w.leaveOther(on: "A")
        XCTAssertEqual(active(w), "2")
    }

    func testNextAndPreviousVisitTheTabsYouCanSee() {
        var (w, _) = grouped(["2", "3"], of: 5)
        w.addToNewGroup(id(w, "4"))
        func walk(_ step: Int) -> String {
            (0..<4).map { _ in
                w.select(w.tab(offsetFromActive: step)!)
                return active(w)
            }.joined()
        }
        w.select(id(w, "2"))
        XCTAssertEqual(walk(1), "3512")
        XCTAssertEqual(walk(-1), "1532")
        XCTAssertEqual(w.lastTab, id(w, "5"))
    }

    func testSendingToANumberCountsTheRowYouAreIn() {
        var (w, group) = grouped(["2", "3"], of: 5)
        w.select(id(w, "3"))
        XCTAssertEqual(w.tabAt(position: 1), id(w, "2"))
        XCTAssertNil(w.tabAt(position: 3))
        w.select(id(w, "1"))
        XCTAssertEqual((1...4).map { w.tabAt(position: $0) }, ["1", "3", "4", "5"].map { id(w, $0) })
        XCTAssertNil(w.tabAt(position: 5))
        w.ungroup(group)
        XCTAssertEqual(w.tabAt(position: 5), id(w, "5"))
    }

    func testClosingTabsToTheRightStaysInTheGroupOrOutsideGroups() {
        var (w, _) = grouped(["2", "3", "4"], of: 6)
        w.closeToRight(of: id(w, "2"))
        XCTAssertEqual(names(w), ["1", "2", "5", "6"])
        w.closeToRight(of: id(w, "1"))
        XCTAssertEqual(names(w), ["1", "2"])
    }

    func testNewTabsMadeInsideAGroupJoinIt() {
        var (w, group) = grouped(["2", "3"], of: 4)
        let shortcut = w.addTab(in: group)!
        let beside = w.addTab(after: id(w, "2"))!
        XCTAssertEqual(w.members(of: group), [id(w, "2"), beside, id(w, "3"), shortcut])
        XCTAssertNil(w.group(of: w.addTab(on: "A")!))
    }

    func testReopenedTabsReturnToTheirGroupIfItExists() {
        var (w, group) = grouped(["2", "3", "4"], of: 5)
        w.close(id(w, "3"))
        w.reopen()
        XCTAssertEqual(members(w, group), ["2", "3", "4"])
        w.close(id(w, "3"))
        w.ungroup(group)
        w.reopen()
        XCTAssertNil(w.group(of: id(w, "3")))
        XCTAssertEqual(w.allGroups, [])
    }

    func testClosingAGroupMovesWindowsAndRulesOutside() {
        var (w, group) = grouped(["2", "3"], of: 4)
        w.assign(10, to: id(w, "2"))
        w.assign(11, to: id(w, "3"))
        w.select(id(w, "3"))
        w.closeGroup(group)
        XCTAssertEqual(names(w), ["1", "4"])
        XCTAssertEqual(w.windows, [10: id(w, "4"), 11: id(w, "4")])
        XCTAssertEqual(active(w), "4")
        var (all, only) = grouped(["1", "2"], of: 2)
        all.assign(10, to: id(all, "1"))
        all.closeGroup(only)
        XCTAssertEqual(all.strips[0].tabs.count, 1)
        XCTAssertEqual(all.windows[10], all.strips[0].tabs[0].id)
        assertGroupsAreTidy(all)
    }

    func testMovingAGroupPassesTabsAndNeverSplitsAnother() {
        var (w, group) = grouped(["1", "2"], of: 6)
        let other = w.addToNewGroup(id(w, "4"))!
        w.add(id(w, "5"), to: other)
        for (place, order) in [(1, "312456"), (2, "345126"), (0, "123456"), (99, "345612")] {
            w.moveGroup(group, to: place)
            XCTAssertEqual(names(w).joined(), order)
            assertGroupsAreTidy(w)
        }
    }

    func testMovingAGroupToAnotherDisplay() {
        var (w, group) = grouped(["1", "2"], of: 2, on: ["A", "B"])
        w.select(id(w, "2"))
        w.moveGroup(group, toDisplay: "B")
        XCTAssertEqual(names(w, "B"), ["New Tab", "1", "2"])
        XCTAssertEqual(active(w, "B"), "2")
        XCTAssertEqual(w.strip(on: "A")!.tabs.count, 1)
        assertGroupsAreTidy(w)
    }

    func testNudgingPassesWholeGroupsAndNeverLeavesOne() {
        var (w, group) = grouped(["2", "3"], of: 4)
        func walk(_ name: String, _ step: Int) -> [String] {
            (0..<3).map { _ in
                w.nudge(id(w, name), by: step)
                return names(w).joined()
            }
        }
        XCTAssertEqual(walk("1", 1), ["2314", "2341", "2341"])
        XCTAssertEqual(walk("1", -1), ["2314", "1234", "1234"])
        XCTAssertEqual(walk("2", 1), ["1324", "1324", "1324"])
        XCTAssertEqual(members(w, group), ["3", "2"])
        assertGroupsAreTidy(w)
    }

    func testGroupsSurviveUnplugAndReplug() {
        var w = make(3, on: ["A", "B"])
        let first = w.addTab(on: "B")!
        let second = w.addTab(on: "B")!
        let group = w.addToNewGroup(first)!
        w.add(second, to: group)
        w.renameGroup(group, to: "Work")
        let before = w.strip(on: "B")!.tabs.map(\.id)
        w.showDisplays(["A"])
        XCTAssertEqual(w.members(of: group), [first, second])
        assertGroupsAreTidy(w)
        w.showDisplays(["A", "B"])
        XCTAssertEqual(w.strip(on: "B")!.tabs.map(\.id), before)
        XCTAssertEqual(w.group(group)?.name, "Work")
        assertGroupsAreTidy(w)
    }

    func testSavedFilesWithAndWithoutGroups() throws {
        var (w, group) = grouped(["2", "3"], of: 4)
        w.renameGroup(group, to: "  Work ")
        w.setGroupColor(.blaze, for: group)
        w.select(id(w, "1"))
        let data = try JSONEncoder().encode(w)
        let loaded = try JSONDecoder().decode(Workspaces.self, from: data)
        XCTAssertEqual(loaded, w)
        XCTAssertEqual(loaded.group(group)?.name, "Work")
        XCTAssertEqual(loaded.group(group)?.color, .blaze)

        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["groups"] = nil
        var old = try JSONDecoder().decode(Workspaces.self, from: JSONSerialization.data(withJSONObject: json))
        old.showDisplays(["A"])
        XCTAssertEqual(names(old), ["1", "2", "3", "4"])
        assertGroupsAreTidy(old)
    }

    func testAFileFromTheOneRowStripLoadsWithEveryTabGroupAndRule() throws {
        var (w, group) = grouped(["2", "4"], of: 5)
        w.renameGroup(group, to: "Work")
        w.assign(10, to: id(w, "4"))
        w.setAppRule("com.example.mail", tab: id(w, "2"))
        w.select(id(w, "3"))
        let text = try XCTUnwrap(String(data: JSONEncoder().encode(w), encoding: .utf8))
        XCTAssertTrue(text.contains("\"isCollapsed\":false"))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.replacingOccurrences(of: "\"isCollapsed\":false", with: "\"isCollapsed\":true").utf8)) as? [String: Any])
        var strips = try XCTUnwrap(json["strips"] as? [[String: Any]])
        let tabs = try XCTUnwrap(strips[0]["tabs"] as? [[String: Any]])
        func tab(_ name: String) -> [String: Any] { tabs.first { $0["name"] as? String == name }! }
        strips[0]["tabs"] = ["1", "2", "4", "3", "5"].map(tab)
        json["strips"] = strips
        var settings = json["savedSettings"] as? [String: Any] ?? [:]
        settings["autoCollapsesGroups"] = false
        json["savedSettings"] = settings
        json["lastShownGroups"] = nil
        var loaded = try JSONDecoder().decode(Workspaces.self, from: JSONSerialization.data(withJSONObject: json))
        loaded.showDisplays(["A"])
        XCTAssertEqual(names(loaded), ["1", "2", "4", "3", "5"])
        XCTAssertEqual(active(loaded), "3")
        XCTAssertEqual(loaded.shownGroup(on: "A"), group)
        XCTAssertEqual(loaded.group(group)?.name, "Work")
        XCTAssertEqual(loaded.group(group)?.color, w.group(group)?.color)
        XCTAssertEqual(loaded.windows, w.windows)
        XCTAssertEqual(loaded.appRules, w.appRules)
        XCTAssertEqual(loaded.settings, w.settings)
        assertGroupsAreTidy(loaded)
    }

    func testOlderVersionsCanStillReadSavedGroups() throws {
        struct OldGroup: Decodable {
            let id: GroupID
            let name: String
            let color: TabColor
            let icon: String?
            let isCollapsed: Bool
            let lastUsed: TabID?
        }
        let (w, group) = grouped(["2", "3"], of: 4)
        let old = try JSONDecoder().decode(OldGroup.self, from: JSONEncoder().encode(XCTUnwrap(w.group(group))))
        XCTAssertEqual(old.id, group)
        XCTAssertFalse(old.isCollapsed)
    }
}

final class LookTests: XCTestCase {
    private func workspaces() -> (Workspaces, TabID, GroupID) {
        var w = Workspaces(displays: ["A"])
        w.addTab()
        let tab = w.strips[0].tabs[0].id
        let group = w.addToNewGroup(tab)!
        return (w, tab, group)
    }

    private let orange = TabColor(custom: RGB(red: 1, green: 0.5, blue: 0))

    private func reloaded(_ w: Workspaces) throws -> Workspaces { try JSONDecoder().decode(Workspaces.self, from: JSONEncoder().encode(w)) }

    func testIconsAndCustomColorsAreSaved() throws {
        var (w, tab, group) = workspaces()
        w.setGroupIcon("🚀", for: group)
        w.setGroupColor(orange, for: group)
        w.setIcon("bolt.fill", for: tab)
        w.setColor(orange, for: tab)
        w.rememberColor(orange)
        let loaded = try reloaded(w)
        XCTAssertEqual(loaded, w)
        XCTAssertEqual(loaded.group(group)?.icon, "🚀")
        XCTAssertEqual(loaded.group(group)?.color?.custom?.hex, "#FF8000")
        XCTAssertEqual(loaded.settings.recentColors, [orange])
        let copy = w.addTab(after: tab, copying: tab)!
        XCTAssertEqual(w.tab(copy)?.color, orange)
        XCTAssertEqual(w.tab(copy)?.icon, "bolt.fill")
    }

    func testColorsKeepTheFormatOfOlderFiles() throws {
        for color in TabColor.allCases {
            XCTAssertEqual(String(data: try JSONEncoder().encode([color]), encoding: .utf8), "[\"\(color.name)\"]")
        }
        let loaded = try JSONDecoder().decode([TabColor].self, from: Data(##"["blue", "#0a0B0c", "mauve", "#12345", "#+12345"]"##.utf8))
        XCTAssertEqual(loaded.map(\.name), ["steel", "#0A0B0C", "gunmetal", "gunmetal", "gunmetal"])
        let old = try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8))
        XCTAssertEqual(old.recentColors, [])
    }

    func testOldColorNamesBecomeTheNewBuiltIns() throws {
        let names = ["gray": "gunmetal", "blue": "steel", "red": "rust", "yellow": "coyote", "green": "olive", "pink": "blaze", "purple": "dusk", "cyan": "ranger"]
        for (old, new) in names {
            XCTAssertEqual(TabColor(text: old.uppercased())?.name, new)
            XCTAssertEqual(try JSONDecoder().decode([TabColor].self, from: Data("[\"\(old)\"]".utf8)).map(\.name), [new])
        }
        XCTAssertNil(TabColor(text: "mauve"))
    }

    func testASavedGroupWithoutAnIconStaysWithoutOne() throws {
        var (w, _, group) = workspaces()
        w.setGroupIcon(nil, for: group)
        XCTAssertNil(try reloaded(w).group(group)?.icon)
    }

    func testBuiltInColorsAreReadableAndStandOutOnDarkBars() {
        let bar = RGB(red: 0.12, green: 0.12, blue: 0.12)
        for color in TabColor.allCases {
            XCTAssertGreaterThanOrEqual(color.rgb.contrast(with: color.rgb.textColor), 4.5, color.name)
            XCTAssertGreaterThanOrEqual(color.rgb.contrast(with: bar), 2.5, color.name)
        }
    }

    func testAClosedGroupComesBackWithItsLook() throws {
        var (w, tab, group) = workspaces()
        w.renameGroup(group, to: "Work")
        w.setGroupIcon("star", for: group)
        w.setGroupColor(orange, for: group)
        let look = w.group(group)
        XCTAssertEqual(look?.icon, "star")
        w.closeGroup(group)
        XCTAssertNil(w.group(group))
        w = try reloaded(w)
        w.reopen()
        let back = w.group(of: tab)
        XCTAssertEqual(back?.id, look?.id)
        XCTAssertEqual(back?.name, "Work")
        XCTAssertEqual(back?.icon, "star")
        XCTAssertEqual(back?.color, orange)
    }

    func testGroupsSplitAcrossDisplaysKeepTheirLook() {
        var w = Workspaces(displays: ["A", "B"])
        w.addTab(on: "A")
        let tabs = w.strips[0].tabs.map(\.id)
        let group = w.addToNewGroup(tabs[0])!
        w.setGroupIcon("star", for: group)
        w.setGroupColor(orange, for: group)
        w.showDisplays(["B"])
        w.showDisplays(["A", "B"])
        XCTAssertEqual(w.group(of: tabs[0])?.icon, "star")
        XCTAssertEqual(w.group(of: tabs[0])?.color, orange)
    }

    func testRecentColorsAreFewNewestFirstAndOnlyCustom() {
        var settings = Preferences()
        settings.remember(.steel)
        let colors = (0..<8).map { TabColor(custom: RGB(red: Double($0) / 10, green: 0, blue: 0)) }
        colors.forEach { settings.remember($0) }
        settings.remember(colors[5])
        XCTAssertEqual(settings.recentColors, [colors[5], colors[7], colors[6], colors[4], colors[3], colors[2]])
    }

    func testEveryColorIsReadableAndVisible() {
        let backgrounds = [RGB(red: 0.12, green: 0.12, blue: 0.12), RGB(red: 0.25, green: 0.25, blue: 0.25), RGB(red: 0.87, green: 0.88, blue: 0.9), .white]
        let steps = stride(from: 0.0, through: 1, by: 0.125)
        for red in steps { for green in steps { for blue in steps {
            let color = RGB(red: red, green: green, blue: blue)
            XCTAssertGreaterThanOrEqual(color.contrast(with: color.textColor), 4.5, color.hex)
            for background in backgrounds {
                let shown = color.visible(on: background)
                XCTAssertGreaterThanOrEqual(shown.contrast(with: background), 2, "\(color.hex) on \(background.hex)")
                if color.contrast(with: background) >= 2 { XCTAssertEqual(shown, color) }
            }
        } } }
    }

    func testAnIconMakesRoomInTheChipOnlyNextToText() {
        var group = TabGroup(color: .steel)
        XCTAssertEqual(group.chipWidth, 22)
        group.icon = "star"
        XCTAssertEqual(group.chipWidth, 22)
        let plain = { () -> CGFloat in var g = TabGroup(color: .steel); g.name = "Work"; return g.chipWidth }()
        group.name = "Work"
        XCTAssertEqual(group.chipWidth, plain + TabGroup.iconSpace)
    }

}

final class GroupedStripTests: DeskTestCase {
    private func named(_ name: String, icon: String? = nil) -> TabGroup {
        var group = TabGroup(color: .steel)
        group.name = name
        group.icon = icon
        return group
    }

    private func strip(_ groups: [(name: String, count: Int)], loose: Int = 0, shown: Int = 0, icon: String? = nil, width: CGFloat = 1512) -> StripLayout {
        var start = 0
        var entries = groups.map { name, count -> StripEntry in
            defer { start += count }
            return StripEntry(group: named(name, icon: icon), tabs: start..<(start + count))
        }
        entries += (0..<loose).map { StripEntry(tabs: (start + $0)..<(start + $0 + 1)) }
        return StripLayout(width: width, entries: entries, shown: groups.isEmpty ? nil : entries[shown].group?.id, hasOther: true)
    }

    private func mixed(shown: Int = 1) -> StripLayout {
        let entries = [StripEntry(tabs: 0..<1), StripEntry(group: named("Work"), tabs: 1..<3), StripEntry(tabs: 3..<4),
                       StripEntry(group: named("Home"), tabs: 4..<7), StripEntry(tabs: 7..<8)]
        return StripLayout(width: 1512, entries: entries, shown: entries[shown].group?.id, hasOther: true)
    }

    private func top(_ x: CGFloat) -> CGPoint { CGPoint(x: x, y: 11) }
    private func bottom(_ x: CGFloat) -> CGPoint { CGPoint(x: x, y: 35) }

    func testBothRowsAreEquallyTall() {
        let layout = mixed()
        XCTAssertEqual(layout.height, StripLayout.rowHeight * 2)
        XCTAssertEqual(Set([layout.entry(0), layout.entry(1), layout.slot(0), layout.other!].map(\.height)).count, 1)
        XCTAssertEqual(layout.slot(0).minY - layout.entry(0).minY, StripLayout.rowHeight)
    }

    func testNothingOverlapsOrOverflowsInEitherRow() {
        for width: CGFloat in [1280, 1512, 1728, 2560, 3440] {
            for groups in [0, 1, 3, 20, 24] {
                for count in [0, 1, 9, 20, 40] where groups + count > 0 {
                    let layout = strip((0..<groups).map { ("A long group name \($0)", count + 1) }, loose: count, width: width)
                    let name = "\(groups) groups of \(count + 1) and \(count) tabs in \(width)"
                    let bounds = CGRect(x: 0, y: 0, width: width, height: StripLayout.compactHeight)
                    let topRow = [layout.desktopArea] + layout.entries.indices.map(layout.entry) + [layout.topPlus, layout.other!, layout.settingsArea]
                    let secondRow = layout.row.indices.map(layout.slot) + [layout.plus].compactMap { $0 }
                    for row in [topRow, secondRow] {
                        for frame in row { XCTAssertTrue(bounds.contains(frame), name) }
                        for (left, right) in zip(row, row.dropFirst()) { XCTAssertLessThanOrEqual(left.maxX, right.minX, name) }
                    }
                    XCTAssertEqual(secondRow.isEmpty, groups == 0, name)
                    XCTAssertLessThanOrEqual(topRow.map(\.maxY).max()!, secondRow.map(\.minY).min() ?? .infinity, name)
                    XCTAssertEqual(layout.hit(CGPoint(x: width - 1, y: 1), activeIndex: 0), .settings, name)
                    XCTAssertEqual(layout.hit(CGPoint(x: 1, y: 1), activeIndex: 0), .desktop, name)
                }
            }
        }
    }

    func testNamesShowInFullUntilTheTopRowIsFullAndThenOnlyTheLongestShrink() {
        let roomy = strip([("Tabtop Development", 2), ("Work", 2), ("Client projects for the winter season", 2)], loose: 1, icon: "🔥")
        for index in 0..<3 { XCTAssertEqual(roomy.entry(index).width, roomy.entries[index].chipWidth) }
        let full = strip([("Work", 2), (String(repeating: "Tabtop Development ", count: 20), 2), ("Mail", 2)], loose: 3)
        XCTAssertEqual(full.entry(0).width, full.entries[0].chipWidth)
        XCTAssertLessThan(full.entry(1).width, full.entries[1].chipWidth!)
        XCTAssertEqual(full.entry(2).width, full.entries[2].chipWidth)
        XCTAssertGreaterThanOrEqual(full.topTabWidth, TabLook.roomy)
    }

    func testTabsShowInTheTopRowOrInTheShownGroup() {
        let layout = mixed()
        XCTAssertEqual(layout.row, [1, 2])
        XCTAssertEqual((0..<8).map { layout.tab($0) }, [layout.entry(0), layout.slot(0), layout.slot(1), layout.entry(2), nil, nil, nil, layout.entry(4)])
        XCTAssertEqual((0..<8).filter(layout.isOnTop), [0, 3, 7])
    }

    func testHits() {
        let layout = mixed()
        for (entry, hit) in [StripLayout.Hit.tab(0), .group(1), .tab(3), .group(3), .tab(7)].enumerated() {
            for y in [0, StripLayout.rowHeight - 0.5] {
                XCTAssertEqual(layout.hit(CGPoint(x: layout.entry(entry).midX, y: y), activeIndex: 2), hit)
            }
        }
        for place in 0..<2 {
            for y in [StripLayout.rowHeight, StripLayout.compactHeight - 0.5] {
                XCTAssertEqual(layout.hit(CGPoint(x: layout.slot(place).midX, y: y), activeIndex: 2), .tab(place + 1))
            }
        }
        XCTAssertEqual(layout.hit(top(layout.entry(2).maxX - 15), activeIndex: 2), .close(3))
        XCTAssertEqual(layout.hit(top(layout.topPlus.midX), activeIndex: 2), .topPlus)
        XCTAssertEqual(layout.hit(top(layout.topPlus.maxX + 40), activeIndex: 2), .emptyTop)
        XCTAssertEqual(layout.hit(top(layout.other!.midX), activeIndex: 2), .other)
        XCTAssertEqual(layout.hit(bottom(layout.plus!.midX), activeIndex: 2), .plus)
        XCTAssertEqual(layout.hit(bottom(1200), activeIndex: 2), .empty)
        XCTAssertEqual(layout.hit(bottom(layout.other!.midX), activeIndex: 2), .empty)
        XCTAssertEqual(strip([], loose: 2).hit(bottom(40), activeIndex: 0), .empty)
    }

    func testGapsInTheTopRowAreOutsideGroupsAndGapsBelowAreInTheShownGroup() {
        let layout = mixed()
        for (entry, start) in [0, 1, 3, 4, 7].enumerated() {
            XCTAssertEqual(layout.gap(at: top(layout.entry(entry).minX + 2)), TabSpot(index: start))
            XCTAssertNil(layout.gap(at: top(layout.entry(entry).midX)))
        }
        XCTAssertEqual(layout.gap(at: top(layout.entry(3).maxX - 2)), TabSpot(index: 7))
        XCTAssertEqual(layout.endOfTopRow, TabSpot(index: 8))
        XCTAssertEqual(layout.gap(at: bottom(layout.slot(0).minX + 3)), TabSpot(index: 1, group: layout.shown))
        XCTAssertEqual(layout.gap(at: bottom(layout.slot(1).maxX - 3)), TabSpot(index: 3, group: layout.shown))
        XCTAssertEqual(layout.endOfRow, TabSpot(index: 3, group: layout.shown))
        XCTAssertNil(layout.gap(at: bottom(layout.plus!.midX)))
        XCTAssertNil(layout.gap(at: top(layout.other!.midX)))
    }

    func testBothTargetsStayReachableAtEveryTabWidth() {
        for count in [1, 5, 12, 20, 30, 40] {
            for width: CGFloat in [1280, 1512, 2560] {
                let layout = strip([("A", count)], loose: count, width: width)
                for tabWidth in [layout.tabWidth, layout.topTabWidth] {
                    let reach = TabLook(width: tabWidth).gapReach
                    XCTAssertLessThanOrEqual(reach, 24)
                    XCTAssertGreaterThanOrEqual(tabWidth - reach * 2, 7, "\(count) in \(width)")
                }
                for index in 0..<count {
                    for (point, spot) in [(bottom(layout.slot(index).midX), TabSpot(index: index, group: layout.shown)), (top(layout.entry(index + 1).midX), TabSpot(index: count + index))] {
                        XCTAssertNil(layout.gap(at: point), "\(count) in \(width)")
                        XCTAssertNil(layout.gap(at: point, keeping: spot), "\(count) in \(width)")
                    }
                    XCTAssertEqual(layout.gap(at: bottom(layout.slot(index).minX + 1)), TabSpot(index: index, group: layout.shown))
                    XCTAssertEqual(layout.gap(at: top(layout.entry(index + 1).minX + 1)), TabSpot(index: count + index))
                }
            }
        }
    }

    func testAGapIsKeptALittlePastItsEdge() {
        let layout = strip([], loose: 5)
        let spot = TabSpot(index: 2)
        let edge = layout.entry(2).minX + TabLook(width: layout.topTabWidth).gapReach
        XCTAssertNil(layout.gap(at: top(edge + 2)))
        XCTAssertEqual(layout.gap(at: top(edge + 2), keeping: spot), spot)
        XCTAssertNil(layout.gap(at: top(edge + 5), keeping: spot))
        XCTAssertNil(layout.gap(at: top(edge + 2), keeping: TabSpot(index: 3)))
    }

    func testTheOpeningIsBesideTheTabsItSeparates() {
        let layout = mixed()
        func sides(_ index: Int, _ group: GroupID?) -> [Int?] {
            let opening = layout.opening(at: TabSpot(index: index, group: group))!
            return [opening.left, opening.right]
        }
        XCTAssertEqual([1, 2, 3].map { sides($0, layout.shown) }, [[nil, 1], [1, 2], [2, nil]])
        XCTAssertEqual([0, 1, 3, 4, 7, 8].map { sides($0, nil) }, [[nil, 0], [0, nil], [nil, 3], [3, nil], [nil, 7], [7, nil]])
        XCTAssertNil(layout.opening(at: TabSpot(index: 5, group: layout.entries[3].group?.id)))
    }

    private func drag(_ tab: Int, to point: CGPoint, midX: CGFloat? = nil, in layout: StripLayout, _ drag: inout TabDrag, at now: TimeInterval) {
        drag.update(moving: tab, midX: midX ?? point.x, pointer: point, in: layout, now: now)
    }

    func testATabReleasedWhereItWasStaysPut() {
        for shown in [1, 3] {
            let layout = mixed(shown: shown)
            for tab in 0..<8 {
                guard let frame = layout.tab(tab) else { continue }
                for grab in stride(from: 4, to: frame.width, by: 20) {
                    for nudge: CGFloat in [-8, 0, 8] {
                        var dragging = TabDrag()
                        let x = min(max(frame.minX + grab + nudge, frame.minX + 1), frame.maxX - 1)
                        drag(tab, to: layout.isOnTop(tab) ? top(x) : bottom(x), midX: x - grab + frame.width / 2, in: layout, &dragging, at: 0)
                        XCTAssertEqual(dragging.target, .spot(TabSpot(index: tab, group: layout.isOnTop(tab) ? nil : layout.shown)), "tab \(tab) held at \(grab)")
                    }
                }
            }
        }
    }

    func testDraggingAlongTheSecondRowReordersWithinTheGroup() {
        let layout = mixed(shown: 3)
        for (tab, places) in [(5, [4, 5, 6]), (0, [3, 4, 5, 6]), (7, [4, 5, 6, 7])] {
            var dragging = TabDrag()
            var seen: [Int] = []
            for x in stride(from: CGFloat(0), to: 1512, by: 5) {
                drag(tab, to: bottom(x), in: layout, &dragging, at: 0)
                guard case .spot(let spot) = dragging.target else { return XCTFail("no place at \(x)") }
                XCTAssertEqual(spot.group, layout.shown)
                if seen.last != spot.index { seen.append(spot.index) }
            }
            XCTAssertEqual(seen, places)
            XCTAssertNil(dragging.nextCheck)
        }
    }

    func testDraggingAlongTheTopRowPassesTabsAndGroupsAndCanJoinEachGroupOnTheWay() {
        let layout = mixed()
        let (work, home) = (layout.entries[1].group!.id, layout.entries[3].group!.id)
        for tab in [0, 3, 7] {
            let order = [0: [0, 2, 3, 6, 7], 3: [0, 1, 3, 6, 7], 7: [0, 1, 3, 4, 7]][tab]!
            for grab in stride(from: CGFloat(5), to: layout.topTabWidth, by: 35) {
                var reached: Set<Int> = []
                for isRightward in [true, false] {
                    var dragging = TabDrag()
                    var spots: [Int] = []
                    var joined: [GroupID] = []
                    var path = Array(stride(from: CGFloat(36), to: 1370, by: 2))
                    if !isRightward { path.reverse() }
                    let start = layout.tab(tab)!.minX + grab
                    for x in stride(from: start, to: path[0], by: path[0] < start ? -2 : 2) { drag(tab, to: top(x), midX: x - grab + layout.topTabWidth / 2, in: layout, &dragging, at: 0) }
                    for x in path {
                        drag(tab, to: top(x), midX: x - grab + layout.topTabWidth / 2, in: layout, &dragging, at: 0)
                        let target = dragging.target
                        drag(tab, to: top(x), midX: x - grab + layout.topTabWidth / 2, in: layout, &dragging, at: 0)
                        XCTAssertEqual(dragging.target, target, "it flickers at \(x)")
                        switch target {
                        case .spot(let spot):
                            XCTAssertNil(spot.group)
                            if spots.last != spot.index { spots.append(spot.index) }
                        case .join(let group): if joined.last != group { joined.append(group) }
                        case nil: XCTFail("no target at \(x)")
                        }
                    }
                    XCTAssertEqual(spots, isRightward ? spots.sorted() : spots.sorted().reversed(), "tab \(tab) held at \(grab)")
                    reached.formUnion(spots)
                    XCTAssertEqual(joined, isRightward ? [work, home] : [home, work], "tab \(tab) held at \(grab)")
                }
                XCTAssertEqual(reached.sorted(), order, "tab \(tab) held at \(grab)")
            }
        }
    }

    func testATabFromAGroupCanLandAnywhereInTheTopRow() {
        let layout = mixed()
        for (x, index) in [(layout.entry(0).minX + 20, 0), (layout.entry(0).maxX - 20, 0), (layout.entry(1).maxX - 2, 2), (layout.entry(2).midX + 20, 2), (layout.entry(3).minX + 2, 3), (layout.topPlus.midX, 7), (1300, 7)] {
            var dragging = TabDrag()
            drag(1, to: top(x), in: layout, &dragging, at: 0)
            XCTAssertEqual(dragging.target, .spot(TabSpot(index: index)), "at \(x)")
        }
    }

    func testDroppingOnAGroupJoinsItAndHoldingThereShowsItsTabs() {
        let layout = mixed()
        let other = layout.entries[3].group!.id
        for tab in [0, 1] {
            var dragging = TabDrag()
            func over() -> CGPoint { top((dragging.topPlace.map { layout.moving(tab, onTopTo: $0) } ?? layout).entry(3).midX) }
            drag(tab, to: over(), in: layout, &dragging, at: 0)
            drag(tab, to: over(), in: layout, &dragging, at: 0)
            XCTAssertEqual(dragging.target, .join(other))
            XCTAssertNil(dragging.peeked)
            XCTAssertEqual(dragging.nextCheck, WindowDrag.hoverPeriod)
            drag(tab, to: over(), in: layout, &dragging, at: 0.2)
            XCTAssertNil(dragging.peeked)
            drag(tab, to: over(), in: layout, &dragging, at: 0.4)
            XCTAssertEqual(dragging.peeked, other)
            XCTAssertNil(dragging.nextCheck)
            drag(tab, to: bottom(20), in: StripLayout(width: 1512, entries: layout.entries, shown: other), &dragging, at: 1)
            XCTAssertEqual(dragging.target, .spot(TabSpot(index: 3, group: other)))
        }
    }

    func testPassingOverAGroupDoesNotShowItsTabsAndItsOwnGroupIsNoTarget() {
        let layout = strip([("A", 2), ("B", 3), ("C", 1)], shown: 0)
        var dragging = TabDrag()
        for (index, time) in [(0, 0.0), (1, 0.1), (2, 0.35), (1, 0.6)] {
            drag(0, to: top(layout.entry(index).midX), in: layout, &dragging, at: time)
            XCTAssertNil(dragging.peeked)
            XCTAssertEqual(dragging.target, index == 0 ? nil : .join(layout.entries[index].group!.id))
        }
        drag(0, to: top(900), in: layout, &dragging, at: 5)
        XCTAssertEqual(dragging.target, .spot(TabSpot(index: 5)))
        XCTAssertNil(dragging.nextCheck)
    }

    func testWithoutGroupsTheSecondRowTakesNoTabs() {
        let layout = strip([], loose: 3)
        var dragging = TabDrag()
        drag(0, to: bottom(300), in: layout, &dragging, at: 0)
        XCTAssertNil(dragging.target)
        XCTAssertNil(layout.plus)
    }

    func testEveryDropDoesWhatItShows() throws {
        var desk = Desk(displays: [external])
        while desk.workspaces.strips[0].tabs.count < 5 { desk.workspaces.addTab() }
        let tabs = desk.workspaces.strips[0].tabs.map(\.id)
        let group = desk.workspaces.addToNewGroup(tabs[0])!
        desk.workspaces.add(tabs[1], to: group)
        func drop(_ tab: TabID, _ target: TabDrag.Target) throws -> [TabID] {
            try desk.perform(desk.action(forDropping: tab, on: target))
            assertGroupsAreTidy(desk.workspaces)
            return desk.workspaces.strips[0].tabs.map(\.id)
        }
        XCTAssertEqual(try drop(tabs[4], .spot(TabSpot(index: 1, group: group))), [0, 4, 1, 2, 3].map { tabs[$0] })
        XCTAssertEqual(try drop(tabs[2], .join(group)), [0, 4, 1, 2, 3].map { tabs[$0] })
        XCTAssertEqual(desk.workspaces.members(of: group).count, 4)
        XCTAssertEqual(try drop(tabs[4], .spot(TabSpot(index: 4))), [0, 1, 2, 3, 4].map { tabs[$0] })
        XCTAssertEqual(try drop(tabs[1], .spot(TabSpot(index: 0))), [1, 0, 2, 3, 4].map { tabs[$0] })
        XCTAssertEqual(desk.workspaces.members(of: group), [tabs[0], tabs[2]])
    }

    func testDraggingAGroupLandsBetweenTabsAndGroups() {
        let layout = mixed()
        var places: [Int] = []
        for x in stride(from: CGFloat(0), to: 1512, by: 5) where places.last != layout.place(movingEntry: 1, minX: x) { places.append(layout.place(movingEntry: 1, minX: x)) }
        XCTAssertEqual(places, [0, 1, 2, 3, 4])
        for index in 0..<5 { XCTAssertEqual(layout.place(movingEntry: index, minX: layout.entry(index).minX), index) }
    }
}

final class WindowsAndGroupsTests: DeskTestCase {
    private func grouped() -> (Desk, FakeMac, home: TabID, members: [TabID], group: GroupID) {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        let home = desk.active()
        let members = (0..<3).map { _ in desk.workspaces.addTab()! }
        let group = desk.workspaces.addToNewGroup(members[0])!
        for member in members.dropFirst() { desk.workspaces.add(member, to: group) }
        desk.workspaces.select(members[1])
        desk.workspaces.select(home)
        mac.run(&desk, now: 1)
        return (desk, mac, home, members, group)
    }

    private func top(_ desk: Desk, _ x: (StripLayout) -> CGFloat) -> CGPoint {
        CGPoint(x: external.bounds.minX + x(desk.stripLayout(on: external)), y: external.usable.minY - StripLayout.rowHeight - 10)
    }

    func testDroppingAWindowOnAGroupUsesItsLastTabAndStaysHere() {
        var (desk, mac, home, members, _) = grouped()
        var drag = WindowDrag(window: 1)
        drag.update(pointer: top(desk) { $0.entry(1).midX }, desk: desk, now: 2)
        XCTAssertEqual(drag.target, .tab(members[1]))
        XCTAssertNil(drag.peek)
        XCTAssertTrue(desk.drop(1, on: drag.target!))
        mac.run(&desk, now: 3)
        XCTAssertEqual(desk.active(), home)
        XCTAssertEqual(desk.workspaces.windows[1], members[1])
        check(desk, mac)
    }

    func testHoldingAWindowOverAGroupShowsItsTabsToDropOnOrBetween() {
        var (desk, mac, home, members, group) = grouped()
        let away = desk.workspaces.addTab()!
        desk.workspaces.addToNewGroup(away)
        desk.workspaces.select(home)
        mac.run(&desk, now: 1)
        var drag = WindowDrag(window: 1)
        let chip = top(desk) { $0.entry(1).midX }
        drag.update(pointer: chip, desk: desk, now: 2)
        XCTAssertEqual(drag.nextCheck, 2 + WindowDrag.hoverPeriod)
        drag.update(pointer: chip, desk: desk, now: 2.4)
        XCTAssertEqual(drag.peek, StripPeek(display: external.id, group: group))
        let layout = desk.stripLayout(on: external, peeking: drag.peek)
        func bottom(_ x: CGFloat) -> CGPoint { CGPoint(x: external.bounds.minX + x, y: external.usable.minY - 10) }
        drag.update(pointer: bottom(layout.slot(2).midX), desk: desk, now: 3)
        XCTAssertEqual(drag.target, .tab(members[2]))
        drag.update(pointer: bottom(layout.slot(1).minX + 2), desk: desk, now: 4)
        XCTAssertEqual(drag.target, .newTab(external.id, at: TabSpot(index: 2, group: group)))
        XCTAssertEqual(desk.active(), home)
        XCTAssertTrue(desk.drop(1, on: drag.target!))
        mac.run(&desk, now: 5)
        XCTAssertEqual(desk.workspaces.members(of: group).firstIndex(of: desk.workspaces.windows[1]!), 1)
        check(desk, mac)

        drag.update(pointer: CGPoint(x: 900, y: 700), desk: desk, now: 6)
        XCTAssertNil(drag.peek)
    }

    func testHoldingAWindowOverTheShownGroupChangesNothing() {
        let (desk, _, _, members, _) = grouped()
        var drag = WindowDrag(window: 1)
        for now in [2, 2.4] { drag.update(pointer: top(desk) { $0.entry(1).midX }, desk: desk, now: now) }
        XCTAssertEqual(drag.target, .tab(members[1]))
        XCTAssertNil(drag.peek)
        XCTAssertNil(drag.nextCheck)
    }

    func testAWindowDroppedInTheTopRowGetsATabOutsideGroups() {
        for (index, x) in [(0, { $0.entry(0).minX + 2 }), (4, { $0.topPlus.midX }), (4, { $0.topPlus.maxX + 80 })] as [(Int, (StripLayout) -> CGFloat)] {
            var (desk, mac, home, _, group) = grouped()
            var drag = WindowDrag(window: 1)
            drag.update(pointer: top(desk, x), desk: desk, now: 2)
            XCTAssertEqual(drag.target, .newTab(external.id, at: TabSpot(index: index)))
            XCTAssertTrue(desk.drop(1, on: drag.target!))
            mac.run(&desk, now: 3)
            XCTAssertEqual(desk.workspaces.strips[0].tabs[index].id, desk.workspaces.windows[1])
            XCTAssertNil(desk.workspaces.group(of: desk.workspaces.windows[1]!))
            XCTAssertEqual(desk.workspaces.members(of: group).count, 3)
            XCTAssertEqual(desk.active(), home)
            check(desk, mac)
        }
        let (desk, _, _, _, _) = grouped()
        for x in [top(desk) { $0.desktop.midX }, top(desk) { $0.settings.midX }] {
            var drag = WindowDrag(window: 1)
            drag.update(pointer: x, desk: desk, now: 2)
            XCTAssertNil(drag.target)
        }
    }

    func testClickingAGroupGoesToItsFirstTabHoweverOftenAndLeavesTheDesktop() throws {
        var (desk, _, _, members, group) = grouped()
        func click() throws { try desk.perform(XCTUnwrap(desk.action(forClickOn: group))) }
        for _ in 0..<2 {
            try click()
            XCTAssertEqual(desk.active(), members[0])
        }
        try desk.perform(.showDesktop(external.id, true))
        try click()
        XCTAssertFalse(desk.workspaces.desktops.contains(external.id))
        XCTAssertNil(desk.action(forClickOn: GroupID()))
    }

    func testANewTabJoinsTheGroupYouAreInAndNoOther() throws {
        var (desk, _, home, members, group) = grouped()
        XCTAssertEqual(desk.action(forNewTabOn: external.id), .newTab(on: external.id))
        try desk.perform(.selectTab(members[0]))
        XCTAssertEqual(desk.action(forNewTabOn: external.id), .newTabInGroup(group))
        let made = try XCTUnwrap(desk.perform(desk.action(forNewTabOn: external.id)).tab)
        XCTAssertEqual(desk.workspaces.members(of: group), members + [made])
        XCTAssertEqual(desk.active(), made)
        XCTAssertNil(desk.workspaces.group(of: home))
    }

    func testSetupFilesThatStillHoldClosedGroupsAreRead() throws {
        let (desk, _, _, _, group) = grouped()
        let text = try desk.config.encoded()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        json["groups"] = (json["groups"] as? [[String: Any]])?.map { $0.merging(["collapsed": true]) { $1 } }
        json["settings"] = (json["settings"] as? [String: Any])?.merging(["autoCollapseGroups": false]) { $1 }
        let old = try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: json))
        var other = Desk(displays: [external])
        try other.perform(.applyConfig(old))
        XCTAssertEqual(other.workspaces.members(of: group), desk.workspaces.members(of: group))
        assertGroupsAreTidy(other.workspaces)
    }

    func testAnAppRuleShowsTheGroupOfItsTab() {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        let home = desk.active()
        let tab = desk.workspaces.addTab(selecting: false)!
        let group = desk.workspaces.addToNewGroup(tab)!
        desk.assignApp("b", to: tab)
        XCTAssertEqual(desk.active(), home)
        mac.add(2, "b", small)
        _ = observe(&desk, mac, .opened, now: 5)
        XCTAssertEqual(desk.active(), tab)
        XCTAssertEqual(desk.workspaces.shownGroup(on: external.id), group)
        desk.workspaces.select(home)
        mac.run(&desk, now: 6)
        _ = desk.focusChanged(to: 2, previousIsGone: false, now: 20)
        XCTAssertEqual(desk.active(), tab)
        XCTAssertEqual(desk.workspaces.shownGroup(on: external.id), group)
    }
}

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
        let sections = w.stripSections(on: strip.display)
        XCTAssertEqual(sections.flatMap { Array($0.tabs) }, Array(strip.tabs.indices), "a tab without a place", file: file, line: line)
        XCTAssertEqual(sections.last?.id == .ungrouped, strip.tabs.contains { $0.group == nil }, file: file, line: line)
        if let index = strip.activeIndex { XCTAssertTrue(sections.contains { $0.id == w.shownSection(on: strip.display) && $0.tabs.contains(index) }, "active tab hidden", file: file, line: line) }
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

    func testLeavingAGroupLandsAtTheEndOfUngroupedAndEmptyGroupsVanish() {
        var (w, group) = grouped(["2", "3"], of: 4)
        w.removeFromGroup(id(w, "2"))
        XCTAssertEqual(names(w), ["3", "1", "4", "2"])
        w.removeFromGroup(id(w, "3"))
        XCTAssertEqual(names(w), ["1", "4", "2", "3"])
        XCTAssertNil(w.group(group))
        assertGroupsAreTidy(w)
    }

    func testTheSecondRowShowsTheTabsOfTheGroupYouAreIn() {
        var (w, group) = grouped(["2", "3"], of: 4)
        XCTAssertEqual(w.sections(on: "A"), [.group(group), .ungrouped])
        w.select(id(w, "3"))
        XCTAssertEqual(w.shownSection(on: "A"), .group(group))
        w.select(id(w, "4"))
        XCTAssertEqual(w.shownSection(on: "A"), .ungrouped)
        XCTAssertEqual(w.lastUsedTab(in: .group(group), on: "A"), id(w, "3"))
        w.add(id(w, "1"), to: group)
        w.add(id(w, "4"), to: group)
        XCTAssertEqual(w.sections(on: "A"), [.group(group)])
        XCTAssertEqual(w.shownSection(on: "A"), .group(group))
    }

    func testOtherAndAnotherDisplayLeaveTheSecondRowAsItIs() {
        var (w, group) = grouped(["2", "3"], of: 4, on: ["A", "B"])
        w.select(id(w, "2"))
        w.select(w.strip(on: "B")!.activeID)
        XCTAssertEqual(w.shownSection(on: "A"), .group(group))
        w.select(w.other(on: "A")!.id)
        XCTAssertEqual(w.shownSection(on: "A"), .group(group))
        w.leaveOther(on: "A")
        XCTAssertEqual(active(w), "2")
    }

    func testShortcutsStayInTheSecondRow() {
        var (w, group) = grouped(["2", "3"], of: 5)
        w.select(id(w, "2"))
        XCTAssertEqual(w.tabAt(position: 2), id(w, "3"))
        XCTAssertNil(w.tabAt(position: 3))
        XCTAssertEqual(w.tab(offsetFromActive: 1), id(w, "3"))
        XCTAssertEqual(w.tab(offsetFromActive: -1), id(w, "3"))
        w.select(id(w, "1"))
        XCTAssertEqual(w.tabAt(position: 2), id(w, "4"))
        XCTAssertEqual(w.tab(offsetFromActive: -1), id(w, "5"))
        w.ungroup(group)
        XCTAssertEqual(w.tabAt(position: 5), id(w, "5"))
    }

    func testClosingTabsToTheRightStaysInTheRow() {
        var (w, _) = grouped(["2", "3", "4"], of: 6)
        w.closeToRight(of: id(w, "2"))
        XCTAssertEqual(names(w), ["2", "1", "5", "6"])
        w.closeToRight(of: id(w, "5"))
        XCTAssertEqual(names(w), ["2", "1", "5"])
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
        XCTAssertEqual(w.windows, [10: id(w, "1"), 11: id(w, "1")])
        XCTAssertEqual(active(w), "1")
        var (all, only) = grouped(["1", "2"], of: 2)
        all.assign(10, to: id(all, "1"))
        all.closeGroup(only)
        XCTAssertEqual(all.strips[0].tabs.count, 1)
        XCTAssertEqual(all.windows[10], all.strips[0].tabs[0].id)
        assertGroupsAreTidy(all)
    }

    func testMovingAGroupNeverSplitsAnother() {
        var (w, group) = grouped(["1", "2"], of: 6)
        let other = w.addToNewGroup(id(w, "4"))!
        w.add(id(w, "5"), to: other)
        XCTAssertEqual(names(w), ["1", "2", "4", "5", "3", "6"])
        w.moveGroup(group, to: 1)
        XCTAssertEqual(names(w), ["4", "5", "1", "2", "3", "6"])
        w.moveGroup(group, to: 0)
        XCTAssertEqual(names(w), ["1", "2", "4", "5", "3", "6"])
        w.moveGroup(group, to: 99)
        XCTAssertEqual(names(w), ["4", "5", "1", "2", "3", "6"])
        assertGroupsAreTidy(w)
    }

    func testMovingAGroupToAnotherDisplay() {
        var (w, group) = grouped(["1", "2"], of: 2, on: ["A", "B"])
        w.select(id(w, "2"))
        w.moveGroup(group, toDisplay: "B")
        XCTAssertEqual(names(w, "B").prefix(2), ["1", "2"])
        XCTAssertEqual(active(w, "B"), "2")
        XCTAssertEqual(w.strip(on: "A")!.tabs.count, 1)
        assertGroupsAreTidy(w)
    }

    func testNudgingStopsAtTheEndsOfTheRow() {
        var (w, group) = grouped(["2", "3"], of: 4)
        func walk(_ name: String, _ step: Int) -> [String] {
            (0..<2).map { _ in
                w.nudge(id(w, name), by: step)
                return names(w).joined()
            }
        }
        XCTAssertEqual(walk("1", 1), ["2341", "2341"])
        XCTAssertEqual(walk("1", -1), ["2314", "2314"])
        XCTAssertEqual(walk("2", 1), ["3214", "3214"])
        XCTAssertEqual(members(w, group), ["3", "2"])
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
        XCTAssertEqual(names(old), ["2", "3", "1", "4"])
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
        var loaded = try JSONDecoder().decode(Workspaces.self, from: JSONSerialization.data(withJSONObject: json))
        loaded.showDisplays(["A"])
        XCTAssertEqual(names(loaded), ["2", "4", "1", "3", "5"])
        XCTAssertEqual(active(loaded), "3")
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
        XCTAssertEqual(loaded.group(group)?.color.custom?.hex, "#FF8000")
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
        var sections = groups.map { name, count -> StripSection in
            defer { start += count }
            return StripSection(group: named(name, icon: icon), tabs: start..<(start + count))
        }
        if loose > 0 { sections.append(StripSection(group: nil, tabs: start..<(start + loose))) }
        return StripLayout(width: width, sections: sections, shown: sections[shown].id, hasOther: true)
    }

    private func top(_ x: CGFloat) -> CGPoint { CGPoint(x: x, y: 12) }
    private func bottom(_ x: CGFloat) -> CGPoint { CGPoint(x: x, y: 38) }

    func testNothingOverlapsOrOverflowsInEitherRow() {
        for width: CGFloat in [1280, 1512, 1728, 2560, 3440] {
            for groups in [0, 1, 3, 20, 30] {
                for count in [1, 9, 20, 40, 60] {
                    let layout = strip((0..<groups).map { ("A long group name \($0)", count) }, loose: count, width: width)
                    let name = "\(groups) groups of \(count) in \(width)"
                    let bounds = CGRect(x: 0, y: 0, width: width, height: StripLayout.compactHeight)
                    let topRow = [layout.desktopArea] + layout.sections.indices.map(layout.chip) + [layout.newGroup, layout.settingsArea]
                    let bottomRow = layout.row.indices.map(layout.slot) + [layout.plus, layout.other!]
                    for row in [topRow, bottomRow] {
                        for frame in row { XCTAssertTrue(bounds.contains(frame), name) }
                        for (left, right) in zip(row, row.dropFirst()) { XCTAssertLessThanOrEqual(left.maxX, right.minX, name) }
                    }
                    XCTAssertLessThanOrEqual(topRow.map(\.maxY).max()!, bottomRow.map(\.minY).min()!, name)
                    XCTAssertEqual(layout.hit(CGPoint(x: width - 1, y: 1), activeIndex: 0), .settings, name)
                    XCTAssertEqual(layout.hit(CGPoint(x: 1, y: 1), activeIndex: 0), .desktop, name)
                }
            }
        }
    }

    func testNamesShowInFullUntilTheTopRowIsFullAndThenOnlyTheLongestShrink() {
        let roomy = strip([("Tabtop Development", 2), ("Work", 2), ("Client projects for the winter season", 2)], loose: 1, icon: "🔥")
        for index in roomy.sections.indices { XCTAssertEqual(roomy.chip(index).width, roomy.sections[index].width) }
        let full = strip([("Work", 2), (String(repeating: "Tabtop Development ", count: 20), 2), ("Mail", 2)])
        XCTAssertEqual(full.chip(0).width, full.sections[0].width)
        XCTAssertLessThan(full.chip(1).width, full.sections[1].width)
        XCTAssertEqual(full.chip(2).width, full.sections[2].width)
    }

    func testOnlyTheTabsOfTheShownGroupHaveAPlace() {
        let layout = strip([("A", 2), ("B", 3)], loose: 2, shown: 1)
        XCTAssertEqual(layout.row, [2, 3, 4])
        XCTAssertEqual((0..<7).map(layout.isShown), [false, false, true, true, true, false, false])
        XCTAssertNil(layout.tab(0))
        XCTAssertEqual(layout.tab(3), layout.slot(1))
        XCTAssertEqual(layout.tabWidth, strip([("B", 3)]).tabWidth)
    }

    func testHits() {
        let layout = strip([("A", 2), ("B", 3)], loose: 2, shown: 1)
        for index in 0..<3 {
            XCTAssertEqual(layout.hit(CGPoint(x: layout.chip(index).midX, y: 0), activeIndex: 2), .section(index))
            XCTAssertEqual(layout.hit(CGPoint(x: layout.chip(index).midX, y: StripLayout.groupRowHeight - 0.5), activeIndex: 2), .section(index))
            XCTAssertEqual(layout.hit(CGPoint(x: layout.slot(index).midX, y: StripLayout.groupRowHeight), activeIndex: 2), .tab(index + 2))
            XCTAssertEqual(layout.hit(CGPoint(x: layout.slot(index).midX, y: StripLayout.compactHeight - 0.5), activeIndex: 2), .tab(index + 2))
        }
        XCTAssertEqual(layout.hit(top(layout.newGroup.midX), activeIndex: 2), .newGroup)
        XCTAssertEqual(layout.hit(top(900), activeIndex: 2), .emptyTop)
        XCTAssertEqual(layout.hit(bottom(layout.plus.midX), activeIndex: 2), .plus)
        XCTAssertEqual(layout.hit(bottom(1200), activeIndex: 2), .empty)
        XCTAssertEqual(layout.hit(bottom(layout.other!.midX), activeIndex: 2), .other)
        XCTAssertEqual(layout.hit(bottom(1), activeIndex: 2), .empty)
    }

    func testGapsBelongToTheShownGroup() {
        let layout = strip([("A", 2), ("B", 3)], loose: 2, shown: 1)
        let group = layout.sections[1].id.group
        XCTAssertEqual(layout.gap(at: layout.slot(0).minX + 3), TabSpot(index: 2, group: group))
        XCTAssertEqual(layout.gap(at: layout.slot(0).maxX - 3), TabSpot(index: 3, group: group))
        XCTAssertEqual(layout.gap(at: layout.slot(2).maxX - 3), TabSpot(index: 5, group: group))
        XCTAssertEqual(layout.endOfRow, TabSpot(index: 5, group: group))
        XCTAssertEqual(strip([("A", 2), ("B", 3)], loose: 2, shown: 2).endOfRow, TabSpot(index: 7))
        for x in [layout.plus.midX, layout.other!.minX + 2, layout.other!.maxX - 2] { XCTAssertNil(layout.gap(at: x)) }
    }

    func testBothTargetsStayReachableAtEveryTabWidth() {
        for count in [1, 5, 12, 20, 30, 40] {
            for width: CGFloat in [1280, 1512, 2560] {
                let layout = strip([], loose: count, width: width)
                XCTAssertLessThanOrEqual(layout.gapReach, 24)
                XCTAssertGreaterThanOrEqual(layout.gapReach, 7)
                XCTAssertGreaterThanOrEqual(layout.tabWidth - layout.gapReach * 2, 8, "\(count) in \(width)")
                for index in 0..<count {
                    XCTAssertNil(layout.gap(at: layout.slot(index).midX))
                    XCTAssertNil(layout.gap(at: layout.slot(index).midX, keeping: TabSpot(index: index)))
                    XCTAssertEqual(layout.gap(at: layout.slot(index).minX + 1), TabSpot(index: index))
                }
            }
        }
    }

    func testAGapIsKeptALittlePastItsEdge() {
        let layout = strip([], loose: 5)
        let spot = TabSpot(index: 2)
        let edge = layout.slot(2).minX + layout.gapReach
        XCTAssertNil(layout.gap(at: edge + 2))
        XCTAssertEqual(layout.gap(at: edge + 2, keeping: spot), spot)
        XCTAssertNil(layout.gap(at: edge + 5, keeping: spot))
        XCTAssertNil(layout.gap(at: edge + 2, keeping: TabSpot(index: 3)))
    }

    func testTheOpeningIsBesideTheTabsItSeparates() {
        let layout = strip([("A", 2), ("B", 3)], shown: 1)
        let group = layout.sections[1].id.group
        func sides(_ index: Int) -> [Int?] { [layout.opening(at: TabSpot(index: index, group: group))!.left, layout.opening(at: TabSpot(index: index, group: group))!.right] }
        XCTAssertEqual(sides(2), [nil, 2])
        XCTAssertEqual(sides(3), [2, 3])
        XCTAssertEqual(sides(5), [4, nil])
        XCTAssertNil(layout.opening(at: TabSpot(index: 5)))
    }

    private func drag(_ tab: Int, to point: CGPoint, midX: CGFloat? = nil, in layout: StripLayout, _ drag: inout TabDrag, at now: TimeInterval) {
        drag.update(moving: tab, midX: midX ?? point.x, pointer: point, in: layout, now: now)
    }

    func testATabReleasedWhereItWasStaysPut() {
        for shown in 0..<3 {
            let layout = strip([("A", 2), ("B", 3)], loose: 2, shown: shown)
            for (place, index) in layout.row.enumerated() {
                for nudge: CGFloat in [-8, 0, 8] {
                    var dragging = TabDrag()
                    drag(index, to: bottom(layout.slot(place).midX + nudge), in: layout, &dragging, at: 0)
                    XCTAssertEqual(dragging.target, .spot(TabSpot(index: index, group: layout.shown.group)))
                }
            }
        }
    }

    func testDraggingAlongTheSecondRowReordersWithinTheGroup() {
        let layout = strip([("A", 2), ("B", 3)], loose: 2, shown: 1)
        var dragging = TabDrag()
        var seen: [Int] = []
        for x in stride(from: CGFloat(0), to: 1512, by: 5) {
            drag(3, to: bottom(x), in: layout, &dragging, at: 0)
            guard case .spot(let spot) = dragging.target else { return XCTFail("no place at \(x)") }
            XCTAssertEqual(spot.group, layout.shown.group)
            if seen.last != spot.index { seen.append(spot.index) }
        }
        XCTAssertEqual(seen, [2, 3, 4])
        XCTAssertNil(dragging.nextCheck)
    }

    func testDroppingOnAGroupJoinsItAndHoldingThereShowsItsTabs() {
        let layout = strip([("A", 2), ("B", 3)], loose: 2, shown: 0)
        let other = layout.sections[1].id
        var dragging = TabDrag()
        let over = top(layout.chip(1).midX)
        drag(0, to: over, in: layout, &dragging, at: 0)
        XCTAssertEqual(dragging.target, .join(other))
        XCTAssertNil(dragging.peeked)
        XCTAssertEqual(dragging.nextCheck, WindowDrag.hoverPeriod)
        drag(0, to: over, in: layout, &dragging, at: 0.2)
        XCTAssertNil(dragging.peeked)
        drag(0, to: over, in: layout, &dragging, at: 0.4)
        XCTAssertEqual(dragging.peeked, other)
        XCTAssertNil(dragging.nextCheck)

        let open = strip([("A", 2), ("B", 3)], loose: 2, shown: 1)
        let peeking = StripLayout(width: open.width, sections: layout.sections, shown: other, hasOther: true)
        var places: [Int] = []
        for x in stride(from: CGFloat(0), to: 1400, by: 4) {
            drag(0, to: bottom(x), in: peeking, &dragging, at: 1)
            guard case .spot(let spot) = dragging.target else { return XCTFail("no place at \(x)") }
            XCTAssertEqual(spot.group, other.group)
            if places.last != spot.index { places.append(spot.index) }
        }
        XCTAssertEqual(places, [1, 2, 3, 4])
    }

    func testPassingOverAGroupDoesNotShowItsTabsAndItsOwnGroupIsNoTarget() {
        let layout = strip([("A", 2), ("B", 3), ("C", 1)], shown: 0)
        var dragging = TabDrag()
        for (index, time) in [(0, 0.0), (1, 0.1), (2, 0.35), (1, 0.6)] {
            drag(0, to: top(layout.chip(index).midX), in: layout, &dragging, at: time)
            XCTAssertNil(dragging.peeked)
            XCTAssertEqual(dragging.target, index == 0 ? nil : .join(layout.sections[index].id))
        }
        drag(0, to: top(900), in: layout, &dragging, at: 5)
        XCTAssertNil(dragging.target)
        XCTAssertNil(dragging.nextCheck)
    }

    func testDroppingOnTheTopPlusMakesAGroupUnlessTheTabIsAloneInOne() {
        let layout = strip([("A", 2), ("B", 1)], loose: 1)
        var dragging = TabDrag()
        for (tab, target) in [(0, TabDrag.Target.newGroup), (2, nil), (3, .newGroup)] as [(Int, TabDrag.Target?)] {
            drag(tab, to: top(layout.newGroup.midX), in: layout, &dragging, at: 0)
            XCTAssertEqual(dragging.target, target)
        }
    }

    func testEveryDropDoesWhatItShows() throws {
        var desk = Desk(displays: [external])
        while desk.workspaces.strips[0].tabs.count < 5 { desk.workspaces.addTab() }
        let tabs = desk.workspaces.strips[0].tabs.map(\.id)
        let group = desk.workspaces.addToNewGroup(tabs[0])!
        desk.workspaces.add(tabs[1], to: group)
        func order() -> [TabID] { desk.workspaces.strips[0].tabs.map(\.id) }
        try desk.perform(desk.action(forDropping: tabs[4], on: .spot(TabSpot(index: 1, group: group))))
        XCTAssertEqual(desk.workspaces.members(of: group), [tabs[0], tabs[4], tabs[1]])
        try desk.perform(desk.action(forDropping: tabs[2], on: .join(.group(group))))
        XCTAssertEqual(desk.workspaces.members(of: group), [tabs[0], tabs[4], tabs[1], tabs[2]])
        try desk.perform(desk.action(forDropping: tabs[0], on: .join(.ungrouped)))
        XCTAssertEqual(order(), [tabs[4], tabs[1], tabs[2], tabs[3], tabs[0]])
        let made = try XCTUnwrap(desk.perform(desk.action(forDropping: tabs[3], on: .newGroup)).group)
        XCTAssertEqual(desk.workspaces.sections(on: external.id), [.group(group), .group(made), .ungrouped])
        assertGroupsAreTidy(desk.workspaces)
    }

    func testDraggingAGroupLandsOnlyBetweenGroupsAndNeverPastUngrouped() {
        let layout = strip([("A", 2), ("B", 3), ("C", 1)], loose: 3)
        var places: [Int] = []
        for x in stride(from: CGFloat(0), to: 1512, by: 5) where places.last != layout.place(movingSection: 0, minX: x) { places.append(layout.place(movingSection: 0, minX: x)) }
        XCTAssertEqual(places, [0, 1, 2])
        for index in 0..<3 { XCTAssertEqual(layout.place(movingSection: index, minX: layout.chip(index).minX), index) }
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
        CGPoint(x: external.bounds.minX + x(desk.stripLayout(on: external)), y: external.usable.minY - StripLayout.tabRowHeight - 10)
    }

    func testDroppingAWindowOnAGroupUsesItsLastTabAndStaysHere() {
        var (desk, mac, home, members, _) = grouped()
        var drag = WindowDrag(window: 1)
        drag.update(pointer: top(desk) { $0.chip(0).midX }, desk: desk, now: 2)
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
        var drag = WindowDrag(window: 1)
        let chip = top(desk) { $0.chip(0).midX }
        drag.update(pointer: chip, desk: desk, now: 2)
        XCTAssertEqual(drag.nextCheck, 2 + WindowDrag.hoverPeriod)
        drag.update(pointer: chip, desk: desk, now: 2.4)
        XCTAssertEqual(drag.peek, StripPeek(display: external.id, section: .group(group)))
        let layout = desk.stripLayout(on: external, peeking: drag.peek)
        func bottom(_ x: CGFloat) -> CGPoint { CGPoint(x: external.bounds.minX + x, y: external.usable.minY - 10) }
        drag.update(pointer: bottom(layout.slot(2).midX), desk: desk, now: 3)
        XCTAssertEqual(drag.target, .tab(members[2]))
        drag.update(pointer: bottom(layout.slot(1).minX + 2), desk: desk, now: 4)
        XCTAssertEqual(drag.target, .newTab(external.id, at: TabSpot(index: 1, group: group)))
        XCTAssertEqual(desk.active(), home)
        XCTAssertTrue(desk.drop(1, on: drag.target!))
        mac.run(&desk, now: 5)
        XCTAssertEqual(desk.workspaces.members(of: group).firstIndex(of: desk.workspaces.windows[1]!), 1)
        check(desk, mac)

        drag.update(pointer: CGPoint(x: 900, y: 700), desk: desk, now: 6)
        XCTAssertNil(drag.peek)
    }

    func testTheTopRowTakesWindowsOnlyOnAGroup() {
        let (desk, _, _, _, _) = grouped()
        for x in [top(desk) { $0.newGroup.midX }, top(desk) { $0.newGroup.maxX + 80 }, top(desk) { $0.desktop.midX }, top(desk) { $0.settings.midX }] {
            var drag = WindowDrag(window: 1)
            drag.update(pointer: x, desk: desk, now: 2)
            drag.update(pointer: x, desk: desk, now: 3)
            XCTAssertNil(drag.target)
            XCTAssertNil(drag.peek)
        }
    }

    func testClickingAGroupGoesToItsFirstTabHoweverOftenAndLeavesTheDesktop() throws {
        var (desk, _, home, members, group) = grouped()
        func click(_ section: TabSection) throws { try desk.perform(XCTUnwrap(desk.action(forClickOn: section, on: external.id))) }
        for _ in 0..<2 {
            try click(.group(group))
            XCTAssertEqual(desk.active(), members[0])
        }
        try click(.ungrouped)
        XCTAssertEqual(desk.active(), home)
        try desk.perform(.showDesktop(external.id, true))
        try click(.ungrouped)
        XCTAssertFalse(desk.workspaces.desktops.contains(external.id))
        XCTAssertNil(desk.action(forClickOn: .group(GroupID()), on: external.id))
    }

    func testANewTabGoesInTheShownGroup() throws {
        var (desk, _, home, members, group) = grouped()
        XCTAssertEqual(desk.action(forNewTabOn: external.id), .newTab(on: external.id))
        try desk.perform(.selectTab(members[0]))
        XCTAssertEqual(desk.action(forNewTabOn: external.id), .newTabInGroup(group))
        let made = try XCTUnwrap(desk.perform(desk.action(forNewTabOn: external.id)).tab)
        XCTAssertEqual(desk.workspaces.members(of: group), members + [made])
        XCTAssertEqual(desk.active(), made)
        XCTAssertEqual(desk.workspaces.members(of: .ungrouped, on: external.id), [home])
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
        XCTAssertEqual(desk.workspaces.shownSection(on: external.id), .group(group))
        desk.workspaces.select(home)
        mac.run(&desk, now: 6)
        _ = desk.focusChanged(to: 2, previousIsGone: false, now: 20)
        XCTAssertEqual(desk.active(), tab)
        XCTAssertEqual(desk.workspaces.shownSection(on: external.id), .group(group))
    }
}

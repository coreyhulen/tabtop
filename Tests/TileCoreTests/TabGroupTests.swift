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
        if !w.isOther(strip.activeID) { XCTAssertTrue(w.isVisibleInStrip(strip.activeID), "active tab hidden", file: file, line: line) }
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
        XCTAssertNil(w.group(group))
        assertGroupsAreTidy(w)
    }

    func testCollapsingTheActiveGroupGoesToTheNearestVisibleTab() {
        var (w, group) = grouped(["2", "3"], of: 5)
        w.select(id(w, "3"))
        w.setCollapsed(true, group)
        XCTAssertEqual(active(w), "4")
        var (end, last) = grouped(["4", "5"], of: 5)
        end.select(id(end, "5"))
        end.setCollapsed(true, last)
        XCTAssertEqual(active(end), "3")
        assertGroupsAreTidy(end)
    }

    func testAGroupWithNoVisibleTabOutsideStaysOpen() {
        var (w, group) = grouped(["1", "2"], of: 2)
        w.setCollapsed(true, group)
        XCTAssertFalse(w.group(group)!.isCollapsed)
        var (two, first) = grouped(["1", "2"], of: 4)
        let second = two.addToNewGroup(id(two, "3"))!
        two.add(id(two, "4"), to: second)
        two.select(id(two, "1"))
        two.setCollapsed(true, second)
        two.setCollapsed(true, first)
        XCTAssertTrue(two.group(second)!.isCollapsed)
        XCTAssertFalse(two.group(first)!.isCollapsed)
    }

    func testSwitchingToAHiddenTabOpensTheGroup() {
        var (w, group) = grouped(["2", "3"], of: 4)
        w.select(id(w, "1"))
        w.setCollapsed(true, group)
        XCTAssertEqual(active(w), "1")
        w.select(id(w, "3"))
        XCTAssertFalse(w.group(group)!.isCollapsed)
        XCTAssertEqual(w.lastUsedTab(in: group), id(w, "3"))
    }

    func testLeavingAGroupCollapsesIt() {
        var (w, group) = grouped(["2", "3"], of: 5)
        w.select(id(w, "2"))
        w.select(id(w, "3"))
        XCTAssertFalse(w.group(group)!.isCollapsed)
        w.select(id(w, "5"))
        XCTAssertTrue(w.group(group)!.isCollapsed)
        XCTAssertEqual(active(w), "5")
        XCTAssertEqual(w.lastUsedTab(in: group), id(w, "3"))
        assertGroupsAreTidy(w)
    }

    func testMovingBetweenGroupsCollapsesTheOneLeft() {
        var (w, first) = grouped(["1", "2"], of: 4)
        let second = w.addToNewGroup(id(w, "3"))!
        w.select(id(w, "1"))
        w.select(id(w, "3"))
        XCTAssertTrue(w.group(first)!.isCollapsed)
        XCTAssertFalse(w.group(second)!.isCollapsed)
        w.select(id(w, "1"))
        XCTAssertFalse(w.group(first)!.isCollapsed)
        XCTAssertTrue(w.group(second)!.isCollapsed)
    }

    func testAGroupOpenedByHandStaysOpenUntilItIsLeft() {
        var (w, group) = grouped(["2", "3"], of: 5)
        w.select(id(w, "1"))
        w.setCollapsed(false, group)
        w.select(id(w, "5"))
        XCTAssertFalse(w.group(group)!.isCollapsed)
    }

    func testGroupsStayOpenWhenAutoCollapseIsOff() {
        var (w, group) = grouped(["2", "3"], of: 5)
        w.settings.autoCollapsesGroups = false
        w.select(id(w, "2"))
        w.select(id(w, "5"))
        XCTAssertFalse(w.group(group)!.isCollapsed)
    }

    func testUsingAnotherDisplayKeepsTheGroupOpen() {
        var (w, group) = grouped(["2", "3"], of: 4, on: ["A", "B"])
        w.select(id(w, "2"))
        w.select(w.strip(on: "B")!.activeID)
        XCTAssertFalse(w.group(group)!.isCollapsed)
        XCTAssertEqual(active(w), "2")
    }

    func testGoingToOtherCollapsesTheGroupUnlessItHoldsTheOnlyTabs() {
        var (w, group) = grouped(["2", "3"], of: 4)
        w.select(id(w, "2"))
        w.select(w.other(on: "A")!.id)
        XCTAssertTrue(w.group(group)!.isCollapsed)
        w.leaveOther(on: "A")
        XCTAssertEqual(active(w), "2")
        XCTAssertFalse(w.group(group)!.isCollapsed)

        var (all, only) = grouped(["1", "2"], of: 2)
        all.select(id(all, "1"))
        all.select(all.other(on: "A")!.id)
        XCTAssertFalse(all.group(only)!.isCollapsed)
    }

    func testShortcutsSkipHiddenTabs() {
        var (w, group) = grouped(["2", "3"], of: 5)
        w.select(id(w, "1"))
        w.setCollapsed(true, group)
        XCTAssertEqual(w.tabAt(position: 2), id(w, "4"))
        XCTAssertNil(w.tabAt(position: 4))
        XCTAssertEqual(w.tab(offsetFromActive: 1), id(w, "4"))
        XCTAssertEqual(w.tab(offsetFromActive: -1), id(w, "5"))
        w.setCollapsed(false, group)
        XCTAssertEqual(w.tabAt(position: 2), id(w, "2"))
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

    func testMovingAGroupNeverSplitsAnother() {
        var (w, group) = grouped(["1", "2"], of: 6)
        let other = w.addToNewGroup(id(w, "4"))!
        w.add(id(w, "5"), to: other)
        w.moveGroup(group, to: 2)
        XCTAssertEqual(names(w), ["3", "4", "5", "1", "2", "6"])
        w.moveGroup(group, to: 99)
        XCTAssertEqual(names(w), ["3", "4", "5", "6", "1", "2"])
        assertGroupsAreTidy(w)
    }

    func testMovingAGroupToAnotherDisplay() {
        var (w, group) = grouped(["1", "2"], of: 2, on: ["A", "B"])
        w.select(id(w, "2"))
        w.moveGroup(group, toDisplay: "B")
        XCTAssertEqual(names(w, "B").suffix(2), ["1", "2"])
        XCTAssertEqual(active(w, "B"), "2")
        XCTAssertEqual(w.strip(on: "A")!.tabs.count, 1)
        assertGroupsAreTidy(w)
    }

    func testNudgingWalksIntoThroughAndOutOfGroups() {
        var (w, group) = grouped(["2", "3"], of: 4)
        let one = id(w, "1")
        var seen: [String] = []
        for _ in 0..<5 {
            w.nudge(one, by: 1)
            seen.append(names(w).joined() + (w.group(of: one)?.id == group ? "+" : ""))
        }
        XCTAssertEqual(seen, ["1234+", "2134+", "2314+", "2314", "2341"])
        w.setCollapsed(true, group)
        w.nudge(one, by: -1)
        w.nudge(one, by: -1)
        XCTAssertEqual(names(w), ["1", "2", "3", "4"])
        XCTAssertNil(w.group(of: one))
    }

    func testGroupsSurviveUnplugAndReplug() {
        for collapsed in [true, false] {
            var w = make(3, on: ["A", "B"])
            let first = w.addTab(on: "B")!
            let second = w.addTab(on: "B")!
            let group = w.addToNewGroup(first)!
            w.add(second, to: group)
            w.renameGroup(group, to: "Work")
            w.select(w.strip(on: "B")!.tabs[0].id)
            w.setCollapsed(collapsed, group)
            let before = w.strip(on: "B")!.tabs.map(\.id)
            w.showDisplays(["A"])
            XCTAssertEqual(w.members(of: group), [first, second])
            assertGroupsAreTidy(w)
            w.showDisplays(["A", "B"])
            XCTAssertEqual(w.strip(on: "B")!.tabs.map(\.id), before)
            XCTAssertEqual(w.group(group)?.name, "Work")
            XCTAssertEqual(w.group(group)?.isCollapsed, collapsed)
            assertGroupsAreTidy(w)
        }
    }

    func testSavedFilesWithAndWithoutGroups() throws {
        var (w, group) = grouped(["2", "3"], of: 4)
        w.renameGroup(group, to: "  Work ")
        w.setGroupColor(.blaze, for: group)
        w.select(id(w, "1"))
        w.setCollapsed(true, group)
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

    func testClosingAGroupKeepsItsChipTheSameWidth() {
        for name in ["", "Work"] {
            var group = TabGroup(color: .steel)
            group.name = name
            let open = group.chipWidth
            group.isCollapsed = true
            XCTAssertEqual(group.chipWidth, open, name)
        }
    }
}

final class GroupedStripTests: DeskTestCase {
    private func strip(_ count: Int, _ groups: [(first: Int, count: Int, collapsed: Bool)], width: CGFloat = 1512) -> StripLayout {
        StripLayout(width: width, count: count, groups: groups.map {
            var group = TabGroup(color: .steel)
            group.name = "Group"
            group.isCollapsed = $0.collapsed
            return StripGroup(group: group, first: $0.first, count: $0.count)
        }, hasOther: true)
    }

    func testChipsAndTabsNeverOverlapOrOverflow() {
        for width: CGFloat in [1280, 1512, 2560] {
            for collapsed in [false, true] {
                for layout in [strip(20, [(0, 3, collapsed), (5, 6, !collapsed)], width: width),
                               strip(20, (0..<20).map { ($0, 1, collapsed && $0 > 0) }, width: width)] {
                    var end = layout.desktopArea.maxX
                    for index in 0..<20 {
                        if let chip = layout.groups.firstIndex(where: { $0.first == index }) {
                            XCTAssertGreaterThanOrEqual(layout.chip(chip).minX, end)
                            end = layout.chip(chip).maxX
                        }
                        guard layout.isShown(index) else { continue }
                        XCTAssertGreaterThanOrEqual(layout.tab(index).minX, end)
                        end = layout.tab(index).maxX
                    }
                    XCTAssertLessThan(end, layout.plus.minX)
                    XCTAssertLessThan(layout.plus.maxX, layout.other!.minX)
                }
            }
        }
    }

    func testTheIconsAtBothEndsAreNeverCovered() {
        for width: CGFloat in [1280, 1512, 1728, 2560, 3440] {
            for count in [1, 9, 20, 40, 60] {
                for collapsed in [false, true] {
                    let height = StripLayout.compactHeight
                    let groups = (0..<(count / 3)).map { StripGroup(group: named($0, collapsed), first: $0 * 3, count: 3) }
                    let layout = StripLayout(width: width, count: count, groups: groups, hasOther: true, height: height)
                    let name = "\(count) tabs in \(width)"
                    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
                    XCTAssertTrue(bounds.contains(layout.desktop) && bounds.contains(layout.settings), name)
                    XCTAssertGreaterThanOrEqual(layout.tab(0).minX, layout.desktopArea.maxX, name)
                    XCTAssertLessThanOrEqual(layout.plus.maxX, layout.other!.minX, name)
                    XCTAssertLessThanOrEqual(layout.other!.maxX, layout.settingsArea.minX, name)
                    XCTAssertEqual(layout.hit(CGPoint(x: width - 1, y: 1), activeIndex: 0), .settings, name)
                    XCTAssertEqual(layout.hit(CGPoint(x: 1, y: 1), activeIndex: 0), .desktop, name)
                }
            }
        }
    }

    private func named(_ index: Int, _ isCollapsed: Bool) -> TabGroup {
        var group = TabGroup(color: .steel)
        group.name = "A long group name \(index)"
        group.isCollapsed = isCollapsed
        return group
    }

    private func strip(_ count: Int, named names: [String], icon: String? = nil, collapsed: Bool = false, width: CGFloat = 1512) -> StripLayout {
        StripLayout(width: width, count: count, groups: names.enumerated().map { index, name in
            var group = TabGroup(color: .steel)
            group.name = name
            group.icon = icon
            group.isCollapsed = collapsed
            return StripGroup(group: group, first: index * 2, count: 2)
        }, hasOther: true)
    }

    func testAGroupNameShowsInFullWhenTheStripHasRoom() {
        let names = ["Tabtop Development", "Work", "Client projects for the winter season"]
        for icon in [nil, "🔥"] {
            for collapsed in [false, true] {
                let layout = strip(8, named: names, icon: icon, collapsed: collapsed)
                for index in names.indices { XCTAssertEqual(layout.chip(index).width, layout.groups[index].width, names[index]) }
                XCTAssertGreaterThanOrEqual(layout.tabWidth, StripLayout.roomyTab)
            }
        }
    }

    func testAnOrdinaryGroupNameShowsInFullInAFullStrip() {
        let layout = strip(20, named: ["Tabtop Development"], icon: "🔥")
        XCTAssertEqual(layout.chip(0).width, layout.groups[0].width)
        XCTAssertLessThan(layout.tabWidth, StripLayout.roomyTab)
    }

    func testAVeryLongGroupNameLeavesRoomForTheTabs() {
        let long = String(repeating: "Tabtop Development ", count: 20)
        for width: CGFloat in [1280, 1512, 2560] {
            for count in [2, 6, 10, 20, 40] {
                let alone = strip(count, named: [""], width: width).tabWidth
                let layout = strip(count, named: [long], width: width)
                let widthWithACrowdedChip = alone - (StripLayout.crowdedChip / CGFloat(count)).rounded(.up)
                XCTAssertGreaterThanOrEqual(layout.tabWidth, min(StripLayout.roomyTab, widthWithACrowdedChip), "\(count) in \(width)")
                XCTAssertLessThan(layout.tab(count - 1).maxX, layout.plus.minX)
                XCTAssertLessThan(layout.plus.maxX, layout.other!.minX)
            }
        }
    }

    func testOnlyTheLongestGroupNamesAreShortened() {
        let layout = strip(20, named: ["Work", String(repeating: "Tabtop Development ", count: 9), "Mail"])
        XCTAssertEqual(layout.chip(0).width, layout.groups[0].width)
        XCTAssertLessThan(layout.chip(1).width, layout.groups[1].width)
        XCTAssertEqual(layout.chip(2).width, layout.groups[2].width)
    }

    func testHits() {
        let layout = strip(6, [(1, 2, true), (4, 2, false)])
        XCTAssertEqual(layout.hit(CGPoint(x: layout.chip(0).midX, y: 0), activeIndex: 0), .group(0))
        XCTAssertEqual(layout.hit(CGPoint(x: layout.chip(1).midX, y: 25), activeIndex: 0), .group(1))
        XCTAssertEqual(layout.hit(CGPoint(x: layout.tab(3).midX, y: 9), activeIndex: 0), .tab(3))
        XCTAssertEqual(layout.hit(CGPoint(x: layout.tab(4).midX, y: 9), activeIndex: 0), .tab(4))
    }

    func testGapsInsideAGroupJoinItAndOuterEdgesDoNot() {
        let layout = strip(6, [(1, 2, false), (4, 1, true)])
        let group = layout.groups[0].group.id
        XCTAssertEqual(layout.gap(at: layout.tab(0).minX + 3), TabSpot(index: 0))
        XCTAssertEqual(layout.gap(at: layout.tab(0).maxX - 3), TabSpot(index: 1))
        XCTAssertEqual(layout.gap(at: layout.chip(0).minX + 2), TabSpot(index: 1))
        XCTAssertNil(layout.gap(at: layout.chip(0).midX))
        XCTAssertEqual(layout.gap(at: layout.tab(1).minX + 3), TabSpot(index: 1, group: group))
        XCTAssertEqual(layout.gap(at: layout.tab(1).maxX - 3), TabSpot(index: 2, group: group))
        XCTAssertEqual(layout.gap(at: layout.tab(2).minX + 3), TabSpot(index: 2, group: group))
        XCTAssertEqual(layout.gap(at: layout.tab(2).maxX - 3), TabSpot(index: 3))
        XCTAssertEqual(layout.gap(at: layout.tab(3).minX + 3), TabSpot(index: 3))
        XCTAssertEqual(layout.gap(at: layout.chip(1).minX + 2), TabSpot(index: 4))
        XCTAssertEqual(layout.gap(at: layout.chip(1).maxX - 2), TabSpot(index: 5))
        XCTAssertEqual(layout.gap(at: layout.tab(5).maxX - 2), TabSpot(index: 6))
        for x in [layout.plus.midX, layout.other!.minX + 2, layout.other!.maxX - 2, layout.settings.midX, layout.desktop.midX] {
            XCTAssertNil(layout.gap(at: x))
        }
    }

    func testBothTargetsStayReachableAtEveryTabWidth() {
        for count in [1, 5, 12, 20, 30, 40] {
            for width: CGFloat in [1280, 1512, 2560] {
                let layout = strip(count, [], width: width)
                XCTAssertLessThanOrEqual(layout.gapReach, 24)
                XCTAssertGreaterThanOrEqual(layout.gapReach, 7)
                XCTAssertGreaterThanOrEqual(layout.tabWidth - layout.gapReach * 2, 8, "\(count) in \(width)")
                for index in 0..<count {
                    XCTAssertNil(layout.gap(at: layout.tab(index).midX))
                    XCTAssertNil(layout.gap(at: layout.tab(index).midX, keeping: TabSpot(index: index)))
                    XCTAssertEqual(layout.gap(at: layout.tab(index).minX + 1), TabSpot(index: index))
                }
            }
        }
    }

    func testAGapIsKeptALittlePastItsEdge() {
        let layout = strip(5, [])
        let spot = TabSpot(index: 2)
        let edge = layout.tab(2).minX + layout.gapReach
        XCTAssertNil(layout.gap(at: edge + 2))
        XCTAssertEqual(layout.gap(at: edge + 2, keeping: spot), spot)
        XCTAssertNil(layout.gap(at: edge + 5, keeping: spot))
        XCTAssertNil(layout.gap(at: edge + 2, keeping: TabSpot(index: 3)))
    }

    func testTheOpeningIsBesideTheTabsItSeparates() {
        let layout = strip(6, [(1, 2, false), (4, 1, true)])
        let group = layout.groups[0].group.id
        func sides(_ spot: TabSpot) -> [Int?] { [layout.opening(at: spot).left, layout.opening(at: spot).right] }
        XCTAssertEqual(sides(TabSpot(index: 0)), [nil, 0])
        XCTAssertEqual(sides(TabSpot(index: 1)), [0, nil])
        XCTAssertEqual(sides(TabSpot(index: 1, group: group)), [nil, 1])
        XCTAssertEqual(sides(TabSpot(index: 2, group: group)), [1, 2])
        XCTAssertEqual(sides(TabSpot(index: 3)), [2, 3])
        XCTAssertEqual(sides(TabSpot(index: 5)), [nil, 5])
        XCTAssertEqual(sides(TabSpot(index: 6)), [5, nil])
    }

    func testATabReleasedWhereItWasStaysPut() {
        let layout = strip(8, [(1, 2, false), (3, 1, false), (5, 2, true)])
        for index in 0..<8 where layout.isShown(index) {
            for nudge: CGFloat in [-8, 0, 8] {
                let group = layout.groupIndex(of: index).map { layout.groups[$0].group.id }
                XCTAssertEqual(layout.spot(moving: index, midX: layout.tab(index).midX + nudge), TabSpot(index: index, group: group), "\(index)")
            }
        }
    }

    func testDraggingATabIntoAndOutOfAGroup() {
        let layout = strip(5, [(1, 2, false)])
        let group = layout.groups[0].group.id
        XCTAssertEqual(layout.spot(moving: 4, midX: layout.tab(2).midX), TabSpot(index: 2, group: group))
        XCTAssertEqual(layout.spot(moving: 0, midX: layout.tab(1).midX), TabSpot(index: 1, group: group))
        XCTAssertEqual(layout.spot(moving: 2, midX: layout.tab(4).midX), TabSpot(index: 4))
        XCTAssertEqual(layout.spot(moving: 1, midX: layout.tab(0).midX), TabSpot(index: 0))
        XCTAssertEqual(layout.spot(moving: 2, midX: layout.tab(2).midX + layout.tabWidth * 0.45), TabSpot(index: 2))
        let last = strip(3, [(1, 2, false)])
        XCTAssertEqual(last.spot(moving: 2, midX: 3000), TabSpot(index: 2))
    }

    func testDraggingATabNeverEntersACollapsedGroup() {
        let layout = strip(6, [(1, 3, true)])
        for x in stride(from: CGFloat(0), to: 1512, by: 10) {
            let spot = layout.spot(moving: 5, midX: x)
            XCTAssertNil(spot.group)
            XCTAssertFalse([2, 3].contains(spot.index), "\(x)")
        }
    }

    private struct Dragging {
        var layout: StripLayout
        let tab: Int
        let grab: CGFloat
        var drag = TabDrag()

        init(_ layout: StripLayout, tab: Int, grab: CGFloat) {
            self.layout = layout
            self.tab = tab
            self.grab = grab * layout.tabWidth
        }

        @discardableResult
        mutating func move(to pointer: CGFloat, at now: TimeInterval) -> GroupID? {
            drag.update(moving: tab, midX: pointer - grab + layout.tabWidth / 2, pointer: pointer, in: layout, now: now)
        }

        var shown: StripLayout { layout.moving(tab, to: drag.spot!).layout }
    }

    func testAFoldedGroupOpensWhereverTheTabIsGrabbed() {
        for (tab, count) in [(0, 6), (5, 6), (0, 20), (19, 20)] {
            for grab: CGFloat in [0.05, 0.5, 0.95] {
                let layout = strip(count, [(2, 3, true)])
                let group = layout.groups[0].group.id
                var dragging = Dragging(layout, tab: tab, grab: grab)
                var pointer = layout.tab(tab).minX + dragging.grab
                dragging.move(to: pointer, at: 0)
                for _ in 0..<2000 where !(dragging.shown.chip(0).minX..<dragging.shown.chip(0).maxX).contains(pointer) {
                    pointer += pointer < dragging.shown.chip(0).midX ? 2 : -2
                    dragging.move(to: pointer, at: 0)
                }
                XCTAssertTrue((dragging.shown.chip(0).minX..<dragging.shown.chip(0).maxX).contains(pointer), "\(tab) of \(count) at \(grab)")
                XCTAssertNil(dragging.move(to: pointer, at: 0.2))
                XCTAssertEqual(dragging.move(to: pointer, at: 0.4), group, "\(tab) of \(count) at \(grab)")
                XCTAssertEqual(dragging.drag.spot, TabSpot(index: tab == 0 ? 1 : 2, group: group))
            }
        }
    }

    func testMovingPastAFoldedGroupDoesNotOpenIt() {
        let layout = strip(6, [(2, 3, true)])
        var dragging = Dragging(layout, tab: 0, grab: 0.5)
        var now: TimeInterval = 0
        for x in stride(from: layout.tab(0).midX, to: layout.tab(5).maxX, by: 10) {
            XCTAssertNil(dragging.move(to: x, at: now))
            now += 0.05
        }
        XCTAssertNil(dragging.drag.nextCheck)
        XCTAssertEqual(dragging.drag.spot, TabSpot(index: 5))
    }

    func testAnOpenedGroupTakesTheTabAtAnyPlaceAndLetsItGo() {
        for tab in [0, 5] {
            let folded = strip(6, [(2, 3, true)])
            let id = folded.groups[0].group.id
            var dragging = Dragging(folded, tab: tab, grab: 0.5)
            let chip = folded.chip(0).midX
            dragging.move(to: chip, at: 0)
            XCTAssertEqual(dragging.move(to: chip, at: 1), id)
            dragging.layout = StripLayout(width: folded.width, count: 6, groups: folded.groups.map(\.expanded), hasOther: true)
            var places: [TabSpot] = []
            for x in stride(from: chip, to: 1400, by: 4) {
                XCTAssertNil(dragging.move(to: x, at: 2))
                if places.last != dragging.drag.spot { places.append(dragging.drag.spot!) }
            }
            let first = tab == 0 ? 1 : 2
            let inside = (first...(first + 3)).map { TabSpot(index: $0, group: id) }
            XCTAssertEqual(Array(places.prefix(4)), inside)
            XCTAssertNil(places.last?.group)
            for x in stride(from: CGFloat(1400), to: 38, by: -4) { dragging.move(to: x, at: 3) }
            XCTAssertEqual(dragging.drag.spot, TabSpot(index: 0))
        }
    }

    func testATabCanSitBetweenAnOpenGroupItLeavesAndAFoldedOne() {
        let layout = strip(6, [(0, 2, false), (2, 2, true)])
        var dragging = Dragging(layout, tab: 1, grab: 0.5)
        var spots: [TabSpot] = []
        for x in stride(from: layout.tab(1).midX, to: 1200, by: 2) {
            dragging.move(to: x, at: 0)
            if spots.last != dragging.drag.spot { spots.append(dragging.drag.spot!) }
        }
        XCTAssertTrue(spots.contains(TabSpot(index: 1)))
        XCTAssertEqual(spots.last, TabSpot(index: 5))
    }

    func testPlacingTheCurrentTabInAFoldedGroupLeavesTheGroupOpen() throws {
        var desk = start(FakeMac([external]), [external])
        let first = desk.workspaces.addTab()!
        let second = desk.workspaces.addTab()!
        let dragged = desk.workspaces.addTab()!
        let group = desk.workspaces.addToNewGroup(first)!
        desk.workspaces.add(second, to: group)
        desk.workspaces.select(dragged)
        desk.workspaces.setCollapsed(true, group)
        let index = desk.workspaces.strips[0].index(of: second)!
        _ = try desk.perform(.placeTab(dragged, TabSpot(index: index, group: group)))
        XCTAssertEqual(desk.workspaces.members(of: group), [first, dragged, second])
        XCTAssertFalse(desk.workspaces.group(group)!.isCollapsed)
    }

    func testDraggingAGroupLandsOnlyBetweenGroups() {
        let layout = strip(8, [(0, 2, false), (3, 3, false)])
        var places: Set<Int> = []
        for x in stride(from: CGFloat(0), to: 1512, by: 5) { places.insert(layout.spot(movingGroup: 0, minX: x)) }
        XCTAssertEqual(places, [0, 1, 4, 5, 6])
        XCTAssertEqual(layout.spot(movingGroup: 0, minX: layout.chip(0).minX), 0)
        XCTAssertEqual(layout.spot(movingGroup: 1, minX: layout.chip(1).minX), 3)
    }
}

final class WindowsAndGroupsTests: DeskTestCase {
    func testDroppingAWindowOnAClosedGroupUsesItsLastTab() {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        let home = desk.active()
        let first = desk.workspaces.addTab()!
        let second = desk.workspaces.addTab()!
        let third = desk.workspaces.addTab()!
        let group = desk.workspaces.addToNewGroup(first)!
        desk.workspaces.add(second, to: group)
        desk.workspaces.add(third, to: group)
        desk.workspaces.select(second)
        desk.workspaces.select(home)
        desk.workspaces.setCollapsed(false, group)
        mac.run(&desk, now: 1)

        func target() -> DropTarget? {
            let layout = StripLayout(width: external.bounds.width, count: 4, groups: desk.workspaces.stripGroups(on: external.id))
            var drag = WindowDrag(window: 1)
            drag.update(pointer: CGPoint(x: external.bounds.minX + layout.chip(0).midX, y: external.usable.minY - 5), desk: desk, now: 2)
            return drag.target
        }
        XCTAssertNil(target())
        desk.workspaces.setCollapsed(true, group)
        XCTAssertEqual(target(), .tab(second))
        XCTAssertTrue(desk.drop(1, on: .tab(second)))
        mac.run(&desk, now: 3)
        XCTAssertEqual(desk.active(), home)
        XCTAssertTrue(desk.workspaces.group(group)!.isCollapsed)
        check(desk, mac)
    }

    func testShortcutsAndNewTabsCollapseTheGroupTheyLeave() throws {
        var desk = Desk(displays: [external])
        let home = desk.active()
        let member = desk.workspaces.addTab()!
        let group = desk.workspaces.addToNewGroup(member)!
        XCTAssertEqual(desk.active(), member)
        try desk.perform(XCTUnwrap(desk.action(for: .previous)))
        XCTAssertEqual(desk.active(), home)
        XCTAssertTrue(desk.workspaces.group(group)!.isCollapsed)
        try desk.perform(.selectTab(member))
        try desk.perform(.newTab())
        XCTAssertTrue(desk.workspaces.group(group)!.isCollapsed)
        try desk.perform(.change(.autoCollapsesGroups(false)))
        try desk.perform(.selectTab(member))
        try desk.perform(.selectTab(home))
        XCTAssertFalse(desk.workspaces.group(group)!.isCollapsed)
    }

    func testClickingAGroupGoesToItsFirstTabAndThenCollapsesIt() throws {
        var desk = Desk(displays: [external])
        let home = desk.active()
        let first = desk.workspaces.addTab()!
        let second = desk.workspaces.addTab()!
        let group = desk.workspaces.addToNewGroup(first)!
        desk.workspaces.add(second, to: group)
        func click() throws { try desk.perform(XCTUnwrap(desk.action(forClickOn: group))) }

        for collapses in [true, false] {
            try desk.perform(.change(.autoCollapsesGroups(collapses)))
            try desk.perform(.selectTab(second))
            try desk.perform(.selectTab(home))
            XCTAssertEqual(desk.workspaces.group(group)!.isCollapsed, collapses)
            try click()
            XCTAssertEqual(desk.active(), first)
            XCTAssertFalse(desk.workspaces.group(group)!.isCollapsed)
            try desk.perform(.selectTab(second))
            try click()
            XCTAssertEqual(desk.active(), first)
            try click()
            XCTAssertEqual(desk.active(), home)
            XCTAssertTrue(desk.workspaces.group(group)!.isCollapsed)
        }
    }

    func testClickingAGroupLeavesTheDesktopAndTheOtherGroup() throws {
        var desk = Desk(displays: [external])
        let first = desk.workspaces.addTab()!
        let group = desk.workspaces.addToNewGroup(first)!
        let elsewhere = desk.workspaces.addTab()!
        let other = desk.workspaces.addToNewGroup(elsewhere)!
        try desk.perform(XCTUnwrap(desk.action(forClickOn: group)))
        XCTAssertEqual(desk.active(), first)
        XCTAssertTrue(desk.workspaces.group(other)!.isCollapsed)
        try desk.perform(.showDesktop(external.id, true))
        try desk.perform(XCTUnwrap(desk.action(forClickOn: group)))
        XCTAssertEqual(desk.active(), first)
        XCTAssertFalse(desk.workspaces.desktops.contains(external.id))
        XCTAssertFalse(desk.workspaces.group(group)!.isCollapsed)
    }

    func testAutoCollapseIsOnForFilesWithoutItAndSetupFilesCarryIt() throws {
        XCTAssertTrue(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).autoCollapsesGroups)
        var desk = Desk(displays: [external])
        try desk.perform(.change(.autoCollapsesGroups(false)))
        XCTAssertFalse(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(desk.workspaces.settings)).autoCollapsesGroups)
        var config = desk.config
        var other = Desk(displays: [external])
        try other.perform(.applyConfig(config))
        XCTAssertFalse(other.workspaces.settings.autoCollapsesGroups)
        config.settings?.autoCollapseGroups = nil
        try other.perform(.applyConfig(config))
        XCTAssertFalse(other.workspaces.settings.autoCollapsesGroups)
    }

    func testAnAppRuleOpensAClosedGroup() {
        let mac = FakeMac([external])
        mac.add(1, "a", small)
        var desk = start(mac, [external])
        let home = desk.active()
        let tab = desk.workspaces.addTab(selecting: false)!
        let group = desk.workspaces.addToNewGroup(tab)!
        desk.assignApp("b", to: tab)
        desk.workspaces.setCollapsed(true, group)
        XCTAssertEqual(desk.active(), home)
        mac.add(2, "b", small)
        _ = observe(&desk, mac, .opened, now: 5)
        XCTAssertEqual(desk.active(), tab)
        XCTAssertFalse(desk.workspaces.group(group)!.isCollapsed)
        desk.workspaces.select(home)
        desk.workspaces.setCollapsed(true, group)
        mac.run(&desk, now: 6)
        _ = desk.focusChanged(to: 2, previousIsGone: false, now: 20)
        XCTAssertEqual(desk.active(), tab)
        XCTAssertFalse(desk.workspaces.group(group)!.isCollapsed)
    }
}

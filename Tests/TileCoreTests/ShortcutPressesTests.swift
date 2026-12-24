// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class ShortcutPressesTests: XCTestCase {
    private var desk = Desk(displays: [DisplayArea(id: "A", bounds: CGRect(x: 0, y: 0, width: 1600, height: 900),
                                                   usable: CGRect(x: 0, y: 26, width: 1600, height: 874))])
    private var presses = ShortcutPresses()
    private var loose: [TabID] = []
    private var left: [TabID] = []
    private var right: [TabID] = []

    override func setUpWithError() throws {
        loose = [desk.workspaces.strips[0].activeID]
        left = (0..<3).map { _ in desk.workspaces.addTab()! }
        loose.append(desk.workspaces.addTab()!)
        right = (0..<2).map { _ in desk.workspaces.addTab()! }
        for tabs in [left, right] {
            let group = desk.workspaces.addToNewGroup(tabs[0])!
            for tab in tabs.dropFirst() { desk.workspaces.add(tab, to: group) }
        }
        XCTAssertEqual(desk.workspaces.strips[0].tabs.map(\.id), [loose[0]] + left + [loose[1]] + right)
        try desk.perform(.selectTab(loose[0]))
    }

    private func press(_ numbers: Int..., hold: Int) throws {
        for number in numbers {
            if let action = presses.action(for: .goTo(number), modifierChanges: hold, on: desk) { try desk.perform(action) }
        }
    }

    private var active: TabID { desk.workspaces.strips[0].activeID }

    func testOneThenTwoGoesToTheSecondTabOfTheFirstGroup() throws {
        try press(1, hold: 1)
        XCTAssertEqual(active, left[0])
        try press(2, hold: 1)
        XCTAssertEqual(active, left[1])
    }

    func testLettingGoStartsOver() throws {
        try press(1, hold: 1)
        try press(2, hold: 3)
        XCTAssertEqual(active, right[0])
        try press(2, hold: 3)
        XCTAssertEqual(active, right[1])
    }

    func testMoreNumbersStayInTheGroup() throws {
        try press(1, 2, 3, hold: 1)
        XCTAssertEqual(active, left[2])
        try press(1, hold: 1)
        XCTAssertEqual(active, left[0])
    }

    func testANumberWithNothingBehindItDoesNothing() throws {
        try press(9, hold: 1)
        XCTAssertEqual(active, loose[0])
        try press(1, 9, hold: 1)
        XCTAssertEqual(active, left[0])
        try press(3, hold: 1)
        XCTAssertEqual(active, left[2])
    }

    func testTabsOutsideGroupsComeAfterTheLastGroup() throws {
        try press(3, hold: 1)
        XCTAssertEqual(active, loose[0])
        try press(4, hold: 1)
        XCTAssertEqual(active, loose[1])
        try press(5, hold: 1)
        XCTAssertEqual(active, loose[1])
        try press(1, 2, hold: 1)
        XCTAssertEqual(active, left[1])
    }

    func testWithoutGroupsTheNumbersAreTheTabs() throws {
        for tab in [left[0], right[0]] { try desk.perform(.ungroup(XCTUnwrap(desk.workspaces.group(of: tab)?.id))) }
        for (index, tab) in desk.workspaces.strips[0].tabs.map(\.id).enumerated() {
            try press(index + 1, hold: 1)
            XCTAssertEqual(active, tab)
        }
    }

    func testClosedGroupsKeepTheirNumbersAndOpen() throws {
        for collapses in [true, false] {
            try desk.perform(.change(.autoCollapsesGroups(collapses)))
            for tab in [left[0], right[0]] { try desk.perform(.collapseGroup(XCTUnwrap(desk.workspaces.group(of: tab)?.id), true)) }
            try press(2, 2, hold: collapses ? 1 : 3)
            XCTAssertEqual(active, right[1])
            XCTAssertEqual(desk.workspaces.group(of: right[0])?.isCollapsed, false)
            XCTAssertEqual(desk.workspaces.group(of: left[0])?.isCollapsed, true)
        }
    }

    func testPressingTheGroupYouAreInGoesToItsFirstTabAndNeverClosesIt() throws {
        try press(1, 3, hold: 1)
        for hold in [3, 5] {
            try press(1, hold: hold)
            XCTAssertEqual(active, left[0])
            XCTAssertEqual(desk.workspaces.group(of: left[0])?.isCollapsed, false)
        }
    }

    func testAGroupThatIsGoneIsForgotten() throws {
        try press(1, hold: 1)
        try desk.perform(.ungroup(XCTUnwrap(desk.workspaces.group(of: left[0])?.id)))
        try press(1, hold: 1)
        XCTAssertEqual(active, right[0])
    }

    func testKeysWithoutAModifierCannotBeHeld() throws {
        for (number, key) in [(1, "f1"), (2, "f2")] { try desk.perform(.setShortcut(.goTo(number), XCTUnwrap(Shortcut(text: key)))) }
        try press(1, 2, hold: 1)
        XCTAssertEqual(active, right[0])
    }

    func testNumbersCountOnTheDisplayInUse() throws {
        let area = DisplayArea(id: "B", bounds: CGRect(x: 1600, y: 0, width: 1600, height: 900), usable: CGRect(x: 1600, y: 26, width: 1600, height: 874))
        desk.displaysChanged(to: desk.displays + [area])
        let other = try XCTUnwrap(desk.workspaces.strip(on: "B")?.tabs.first?.id)
        try desk.perform(.selectTab(other))
        try press(1, hold: 1)
        XCTAssertEqual(desk.workspaces.focusedStrip?.activeID, other)
        XCTAssertEqual(active, loose[0])
    }

    func testSetupFilesWithTheOldNumberKeysStillLoad() throws {
        let standard = desk.config
        var old = standard
        for number in 1...8 { old.shortcuts?["goTo\(number)"] = "ctrl+cmd+\(number)" }
        old.shortcuts?["goTo9"] = nil
        try desk.perform(.applyConfig(old))
        XCTAssertEqual(desk.workspaces.settings.shortcuts[.goTo(1)]?.text, "ctrl+cmd+1")
        XCTAssertEqual(desk.workspaces.settings.shortcuts[.goTo(9)]?.text, "opt+9")
        try desk.perform(.applyConfig(standard))
        XCTAssertTrue(desk.workspaces.settings.shortcuts.areStandard)
    }

    func testAReleaseAfterThePressDoesNotCountAgainstIt() {
        XCTAssertEqual(ModifierTimeline(changes: 7, lastChange: 10).changes(before: 11), 7)
        XCTAssertEqual(ModifierTimeline(changes: 8, lastChange: 12).changes(before: 11), 7)
    }
}

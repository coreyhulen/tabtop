// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class NumberKeysTests: XCTestCase {
    private var desk = Desk(displays: [DisplayArea(id: "A", bounds: CGRect(x: 0, y: 0, width: 1600, height: 900),
                                                   usable: CGRect(x: 0, y: 26, width: 1600, height: 874))])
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

    private func press(_ numbers: Int...) throws {
        for number in numbers {
            if let action = desk.action(for: .goTo(number)) { try desk.perform(action) }
        }
    }

    private var active: TabID { desk.workspaces.strips[0].activeID }

    func testEachNumberGoesToTheFirstTabOfAGroupHoweverQuicklyTheyFollow() throws {
        for (number, tab) in [(1, left[0]), (2, right[0]), (1, left[0]), (1, left[0]), (3, loose[0]), (2, right[0])] {
            try press(number)
            XCTAssertEqual(active, tab)
        }
    }

    func testNoNumberReachesTheOtherTabsOfAGroup() {
        let reached = ShortcutAction.numbers.compactMap { desk.workspaces.tab(numbered: $0) }
        XCTAssertEqual(reached, [left[0], right[0], loose[0], loose[1]])
    }

    func testANumberWithNothingBehindItDoesNothing() throws {
        try press(9)
        XCTAssertEqual(active, loose[0])
        try press(1, 9)
        XCTAssertEqual(active, left[0])
    }

    func testTabsOutsideGroupsComeAfterTheLastGroup() throws {
        try press(3)
        XCTAssertEqual(active, loose[0])
        try press(4)
        XCTAssertEqual(active, loose[1])
        try press(5)
        XCTAssertEqual(active, loose[1])
    }

    func testWithoutGroupsTheNumbersAreTheTabs() throws {
        for tab in [left[0], right[0]] { try desk.perform(.ungroup(XCTUnwrap(desk.workspaces.group(of: tab)?.id))) }
        for (index, tab) in desk.workspaces.strips[0].tabs.map(\.id).enumerated() {
            try press(index + 1)
            XCTAssertEqual(active, tab)
        }
    }

    func testPressingTheGroupYouAreInGoesToItsFirstTab() throws {
        try desk.perform(.selectTab(left[2]))
        try press(1)
        XCTAssertEqual(active, left[0])
    }

    func testNumbersCountOnTheDisplayInUse() throws {
        let area = DisplayArea(id: "B", bounds: CGRect(x: 1600, y: 0, width: 1600, height: 900), usable: CGRect(x: 1600, y: 26, width: 1600, height: 874))
        desk.displaysChanged(to: desk.displays + [area])
        let other = try XCTUnwrap(desk.workspaces.strip(on: "B")?.tabs.first?.id)
        try desk.perform(.selectTab(other))
        try press(1)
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
}

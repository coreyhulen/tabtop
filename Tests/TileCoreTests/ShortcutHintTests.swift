// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class ShortcutHintTests: XCTestCase {
    private var desk = Desk(displays: [DisplayArea(id: "A", bounds: CGRect(x: 0, y: 0, width: 1600, height: 900),
                                                   usable: CGRect(x: 0, y: 26, width: 1600, height: 874))])
    private var loose: [TabID] = []
    private var grouped: [TabID] = []
    private var group: GroupID!

    override func setUpWithError() throws {
        loose = [desk.workspaces.strips[0].activeID]
        grouped = (0..<3).map { _ in desk.workspaces.addTab()! }
        loose += (0..<2).map { _ in desk.workspaces.addTab()! }
        group = desk.workspaces.addToNewGroup(grouped[0])!
        for tab in grouped.dropFirst() { desk.workspaces.add(tab, to: group) }
        try desk.perform(.selectTab(loose[0]))
    }

    private func hint(_ tab: TabID, refused: [Shortcut] = []) -> [String] {
        desk.shortcuts(for: .selectTab(tab), refused: refused).map(\.text)
    }

    private func set(_ number: Int, _ keys: String) throws {
        try desk.perform(.setShortcut(.goTo(number), XCTUnwrap(Shortcut(text: keys))))
    }

    func testAGroupsTabsShowItsNumberAndThenTheirOwn() {
        XCTAssertEqual(grouped.map { hint($0) }, [["opt+1"], ["opt+1", "opt+2"], ["opt+1", "opt+3"]])
    }

    func testTabsOutsideGroupsShowTheNumbersAfterTheLastGroupWhereverItIs() throws {
        XCTAssertEqual(loose.dropFirst().map { hint($0) }, [["opt+3"], ["opt+4"]])
        try desk.perform(.selectTab(grouped[0]))
        XCTAssertEqual(hint(loose[0]), ["opt+2"])
        try desk.perform(.moveGroup(group, to: 2))
        XCTAssertEqual(loose.map { hint($0) }, [["opt+2"], ["opt+3"], ["opt+4"]])
    }

    func testWithoutGroupsATabShowsOneNumber() throws {
        try desk.perform(.ungroup(group))
        try desk.perform(.selectTab(grouped[0]))
        XCTAssertEqual(hint(grouped[1]), ["opt+3"])
    }

    func testPressingWhatIsShownGoesToTheClickedTab() throws {
        while desk.workspaces.strips[0].tabs.count < 14 { desk.workspaces.addTab() }
        for start in desk.workspaces.strips[0].tabs.map(\.id) {
            for tab in desk.workspaces.strips[0].tabs.map(\.id) where tab != start {
                var used = desk
                try used.perform(.selectTab(start))
                let shown = used.shortcuts(for: .selectTab(tab))
                var presses = ShortcutPresses()
                for shortcut in shown {
                    let pressed = try XCTUnwrap(used.workspaces.settings.shortcuts.all.first { $0.shortcut == shortcut }?.action)
                    try used.perform(XCTUnwrap(presses.action(for: pressed, modifierChanges: 1, on: used)))
                }
                if !shown.isEmpty { XCTAssertEqual(used.workspaces.strips[0].activeID, tab) }
            }
        }
    }

    func testAClickOnAGroupShowsItsNumberAndAnotherShowsNothing() throws {
        let opening = try XCTUnwrap(desk.action(forClickOn: group))
        XCTAssertEqual(desk.shortcuts(for: opening).map(\.text), ["opt+1"])
        try desk.perform(opening)
        XCTAssertEqual(desk.shortcuts(for: try XCTUnwrap(desk.action(forClickOn: group))), [])
    }

    func testTheTabYouAreInShowsNothingUnlessTheDesktopHidesIt() throws {
        XCTAssertEqual(hint(loose[0]), [])
        try desk.perform(.showDesktop("A", true))
        XCTAssertEqual(hint(loose[0]), ["opt+2"])
    }

    func testChangedShortcutsAreShownAndClearedOrRefusedOnesAreNot() throws {
        try set(1, "ctrl+cmd+y")
        XCTAssertEqual(hint(grouped[0]), ["ctrl+cmd+y"])
        XCTAssertEqual(hint(grouped[0], refused: [Shortcut(text: "ctrl+cmd+y")!]), [])
        XCTAssertEqual(hint(loose[1]), ["opt+3"])
        try desk.perform(.clearShortcut(.goTo(3)))
        XCTAssertEqual(hint(loose[1]), [])
        try desk.perform(.clearShortcut(.goTo(1)))
        XCTAssertEqual(grouped.map { hint($0) }, [[], [], []])
    }

    func testTwoNumbersThatCannotBePressedInOneHoldAreNotShown() throws {
        try set(2, "ctrl+cmd+y")
        XCTAssertEqual(hint(grouped[1]), [])
        try set(1, "f1")
        try set(2, "f2")
        XCTAssertEqual(hint(grouped[1]), [])
        XCTAssertEqual(hint(grouped[0]), ["f1"])
    }

    func testPastNineOnlyTheLastTabHasAShortcut() throws {
        while desk.workspaces.strips[0].tabs.count < 14 { desk.workspaces.addTab() }
        try desk.perform(.selectTab(loose[0]))
        let tabs = desk.workspaces.strips[0].tabs.map(\.id)
        XCTAssertEqual(hint(tabs[12]), [])
        XCTAssertEqual(hint(tabs[13]), ["ctrl+cmd+9"])
    }

    func testATabOnADisplayNotInUseShowsNothing() throws {
        let area = DisplayArea(id: "B", bounds: CGRect(x: 1600, y: 0, width: 1600, height: 900), usable: CGRect(x: 1600, y: 26, width: 1600, height: 874))
        desk.displaysChanged(to: desk.displays + [area])
        XCTAssertEqual(hint(try XCTUnwrap(desk.workspaces.strip(on: "B")?.tabs.first?.id)), [])
    }

    func testItIsOnByDefaultAlsoInOlderFilesAndSetupFilesCarryIt() throws {
        XCTAssertTrue(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).flashesShortcuts)
        try desk.perform(.change(.flashesShortcuts(false)))
        XCTAssertEqual(hint(grouped[0]), [])
        XCTAssertFalse(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(desk.workspaces.settings)).flashesShortcuts)
        var other = Desk(displays: desk.displays)
        var config = desk.config
        try other.perform(.applyConfig(config))
        XCTAssertFalse(other.workspaces.settings.flashesShortcuts)
        config.settings?.flashShortcuts = nil
        try other.perform(.applyConfig(config))
        XCTAssertFalse(other.workspaces.settings.flashesShortcuts)
    }
}

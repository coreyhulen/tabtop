// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class WebPagesTests: PlacementTestCase {
    private let chrome = WebPages.app

    private func numbered() throws -> (desk: Desk, tabs: [TabID], mac: FakeMac) {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        try desk.perform(.addWindowRule(chrome, to: first, number: 1))
        try desk.perform(.addWindowRule(chrome, to: second, number: 2))
        try desk.perform(.setPages(chrome, number: 2, ["b.example"]))
        return (desk, [first, second], mac)
    }

    private func pages(_ desk: Desk, _ number: Int) -> [String]? { desk.workspaces.slots(for: chrome).first { $0.number == number }?.pages }

    func testAddressesAreCompletedAndEverythingElseIsRefused() throws {
        XCTAssertEqual(try WebPages.checked(["example.com", " HTTP://a.example/x?y=1#z ", "localhost:3000/a", "", "https://b.example"]),
                       ["https://example.com", "HTTP://a.example/x?y=1#z", "https://localhost:3000/a", "https://b.example"])
        for bad in ["-a", "--user-data-dir=/tmp", "file:///etc/hosts", "javascript:alert(1)", "chrome://settings", "https://", "https:///x", "two words", "a\u{0}b", String(repeating: "a", count: 1001)] {
            XCTAssertThrowsError(try WebPages.checked([bad]), bad)
        }
        XCTAssertNoThrow(try WebPages.checked(Array(repeating: "a.example", count: 20)))
        XCTAssertThrowsError(try WebPages.checked(Array(repeating: "a.example", count: 21)))
        XCTAssertEqual(WebPages.words(in: " a  b\nc "), ["a", "b", "c"])
    }

    func testNothingButCheckedAddressesReachesTheCommandLine() {
        XCTAssertEqual(WebPages.launchArguments(["https://a.example", "https://b.example"]), ["--new-window", "https://a.example", "https://b.example"])
        XCTAssertEqual(WebPages.launchArguments([]), [])
        XCTAssertEqual(WebPages.launchArguments(["https://a.example", "--load-extension=/tmp/x"]), [])
    }

    func testOnlyNumberedChromeWindowsTakePagesAndAnEmptyListClearsThem() throws {
        var (desk, tabs, _) = try numbered()
        XCTAssertEqual(pages(desk, 2), ["https://b.example"])
        try desk.perform(.addWindowRule("web", to: tabs[0], number: 1))
        XCTAssertThrowsError(try desk.perform(.setPages("web", number: 1, ["a.example"])))
        XCTAssertThrowsError(try desk.perform(.setPages(chrome, number: 3, ["a.example"])))
        XCTAssertThrowsError(try desk.perform(.setPages(chrome, number: 2, ["a.example", "ftp://b.example"])))
        XCTAssertEqual(pages(desk, 2), ["https://b.example"])
        try desk.perform(.setPages(chrome, number: 2, []))
        XCTAssertNil(pages(desk, 2))
    }

    func testPagesStayWhenTheRuleMovesOrItsTabClosesAndComesBack() throws {
        var (desk, tabs, mac) = try numbered()
        try desk.perform(.moveRule(.window(chrome, number: 2), to: tabs[0]))
        XCTAssertEqual(pages(desk, 2), ["https://b.example"])
        try desk.perform(.moveRule(.window(chrome, number: 2), to: tabs[1]))
        try desk.perform(.closeTab(tabs[1]))
        XCTAssertEqual(pages(desk, 2), ["https://b.example"])
        try desk.perform(.reopenTab)
        XCTAssertEqual(pages(desk, 2), ["https://b.example"])
        XCTAssertEqual(pages(try restart(mac, desk), 2), ["https://b.example"])
    }

    func testAWindowThatGetsANewNumberTakesItsPagesAlong() throws {
        var (desk, tabs, mac) = try numbered()
        launch(9, chrome, mac, &desk)
        launch(10, chrome, mac, &desk)
        try desk.perform(.assignWindow(10, to: tabs[1], number: 5))
        XCTAssertNil(pages(desk, 2))
        XCTAssertEqual(pages(desk, 5), ["https://b.example"])
        try desk.perform(.setPages(chrome, number: 1, ["a.example"]))
        try desk.perform(.assignWindow(10, to: tabs[1], number: 1))
        XCTAssertEqual(pages(desk, 1), ["https://a.example"])
    }

    func testTabsSavedBeforePagesExistedLoad() throws {
        let (desk, _, _) = try numbered()
        let text = String(decoding: try JSONEncoder().encode(desk.saved), as: UTF8.self)
        let older = text.replacingOccurrences(of: #","pages":\["[^"]*"\]|"pages":\["[^"]*"\],"#, with: "", options: .regularExpression)
        XCTAssertNotEqual(older, text)
        XCTAssertFalse(older.contains("pages"))
        let slots = try JSONDecoder().decode(SavedDesk.self, from: Data(older.utf8)).workspaces.slots(for: chrome)
        XCTAssertEqual(slots.map(\.number), [1, 2])
        XCTAssertTrue(slots.allSatisfy { $0.pages == nil })
    }

    func testEachWindowOpensWithThePagesOfTheNumberItWillGet() throws {
        var (desk, _, mac) = try numbered()
        XCTAssertEqual(desk.pagesToLaunch(chrome), [])
        XCTAssertEqual(desk.pagesToLaunch("web"), [])
        try desk.perform(.setPages(chrome, number: 1, ["a.example"]))
        XCTAssertEqual(desk.pagesToLaunch(chrome), ["https://a.example"])
        XCTAssertEqual(desk.pagesOfNextWindow(of: chrome), ["https://a.example"])
        launch(9, chrome, mac, &desk)
        XCTAssertEqual(desk.workspaces.slot(of: 9)?.slot.number, 1)
        XCTAssertEqual(desk.pagesOfNextWindow(of: chrome), ["https://b.example"])
        launch(10, chrome, mac, &desk)
        XCTAssertEqual(desk.workspaces.slot(of: 10)?.slot.number, 2)
        XCTAssertEqual(desk.pagesOfNextWindow(of: chrome), [])
    }

    func testTheProcessThatPassesPagesOnIsNotTakenForTheAppOpeningAgain() {
        var launches = ExtraLaunches()
        XCTAssertFalse(launches.isExtra(7))
        launches.started()
        XCTAssertTrue(launches.isWaiting && launches.isExtra(7))
        launches.launched(7)
        launches.finished()
        XCTAssertFalse(launches.isWaiting)
        XCTAssertTrue(launches.isExtra(7))
        XCTAssertFalse(launches.isExtra(8))
        launches.launched(nil)
        XCTAssertFalse(launches.isExtra(8))
    }
}

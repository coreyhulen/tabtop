// SPDX-License-Identifier: MIT

import XCTest
@testable import TileCore

final class ChromePagesTests: PlacementTestCase {
    private func window(_ id: String, _ title: String, _ pages: [String], active: Int = 0, x: Double = 0, isPrivate: Bool = false) -> ChromeWindow {
        ChromeWindow(id: id, title: title, x: x, y: 0, width: 800, height: 600, pages: pages, active: active, isPrivate: isPrivate)
    }

    private func numbered(_ number: Int, _ title: String?, x: Double = 0) -> NumberedWindow {
        NumberedWindow(number: number, title: title, frame: CGRect(x: x, y: 0, width: 800, height: 600))
    }

    func testOnlyWebPagesAreRememberedAndTheSamePageStaysInFront() throws {
        var pages = ChromePages()
        pages.remember([1: window("a", "B", ["chrome://settings/", "https://a.example/", "file:///secret", "HTTPS://b.example/x?y=1"], active: 3)], numbers: [1])
        XCTAssertEqual(pages.windows[1]?.addresses, ["https://a.example/", "HTTPS://b.example/x?y=1"])
        XCTAssertEqual(pages.windows[1]?.active, 1)
        XCTAssertEqual(try JSONDecoder().decode(ChromePages.self, from: JSONEncoder().encode(pages)), pages)
        pages.remember([1: window("a", "", (0..<150).map { "https://a.example/\($0)" }, active: 149)], numbers: [1])
        XCTAssertEqual(pages.windows[1]?.addresses.count, 100)
        XCTAssertEqual(pages.windows[1]?.active, 99)
    }

    func testBlankPrivateAndClosedWindowsKeepWhatWasRememberedAndRemovedNumbersAreForgotten() {
        var pages = ChromePages()
        pages.remember([1: window("a", "", ["https://a.example/"]), 2: window("b", "", ["https://b.example/"]), 3: window("c", "", ["https://c.example/"])], numbers: [1, 2, 3])
        pages.remember([1: window("a", "", ["chrome://newtab/"]), 2: window("b", "", ["https://secret.example/"], isPrivate: true)], numbers: [1, 2])
        XCTAssertEqual(pages.windows.mapValues(\.addresses), [1: ["https://a.example/"], 2: ["https://b.example/"]])
        XCTAssertTrue(window("a", "", ["chrome://newtab/"]).isBlank)
        XCTAssertFalse(window("a", "", ["chrome://newtab/", "https://a.example/"]).isBlank)
        XCTAssertFalse(window("a", "", [], isPrivate: true).isBlank)
    }

    func testWindowsAreMatchedByTitleThenPlaceAndNeverByGuessing() {
        func match(_ mine: [NumberedWindow], _ others: [ChromeWindow]) -> [Int: String] { ChromePages.match(mine, to: others).mapValues(\.id) }
        XCTAssertEqual(match([numbered(1, "Mail - Google Chrome"), numbered(2, "News - Google Chrome")], [window("n", "News", []), window("m", "Mail", [])]), [1: "m", 2: "n"])
        XCTAssertEqual(match([numbered(1, "Old - Google Chrome", x: 50), numbered(2, "News - Google Chrome")], [window("n", "News", []), window("m", "Mail", [], x: 50)]), [1: "m", 2: "n"])
        XCTAssertEqual(match([numbered(1, "Mail - Google Chrome"), numbered(2, "Mail - Google Chrome", x: 50)], [window("b", "Mail", [], x: 50), window("a", "Mail", [])]), [1: "a", 2: "b"])
        XCTAssertEqual(match([numbered(1, "Mail - Google Chrome"), numbered(2, "Mail - Google Chrome")], [window("a", "Mail", []), window("b", "Mail", [])]), [:])
        XCTAssertEqual(match([numbered(1, nil, x: 900)], [window("a", "Mail", [])]), [:])
        XCTAssertEqual(match([], [window("a", "Mail", [])]), [:])
    }

    func testTheNextWindowGetsTheLowestFreeNumber() throws {
        let (mac, start, first, second) = twoTabs()
        var desk = start
        XCTAssertNil(desk.nextNumber(of: "web"))
        try desk.perform(.addWindowRule("web", to: first, number: 1))
        try desk.perform(.addWindowRule("web", to: second, number: 2))
        XCTAssertEqual(desk.nextNumber(of: "web"), 1)
        launch(9, "web", title: "Mail", mac, &desk)
        XCTAssertEqual(desk.nextNumber(of: "web"), 2)
        XCTAssertEqual(desk.numberedWindows(of: "web").map(\.number), [1])
        XCTAssertEqual(desk.numberedWindows(of: "web").first?.title, "Mail")
    }

    func testItIsOffUntilTurnedOnAndAnImportedSetupKeepsTheChoice() throws {
        XCTAssertFalse(Preferences().reopensChromePages)
        XCTAssertFalse(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).reopensChromePages)
        var (_, desk, _, _) = twoTabs()
        try desk.perform(.change(.reopensChromePages(true)))
        XCTAssertTrue(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(desk.workspaces.settings)).reopensChromePages)
        XCTAssertTrue(Preferences().keepingPersonalChoices(of: desk.workspaces.settings).reopensChromePages)
    }
}

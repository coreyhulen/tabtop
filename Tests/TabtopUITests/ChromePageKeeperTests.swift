// SPDX-License-Identifier: MIT

import JavaScriptCore
import XCTest
@testable import TabtopUI
@testable import TileCore

final class ChromePageKeeperTests: XCTestCase {
    private var file = URL(fileURLWithPath: "/")
    private let chrome = ChromePageKeeper.app
    private let frame = CGRect(x: 0, y: 40, width: 800, height: 600)

    override func setUp() { file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("chrome-pages.json") }
    override func tearDown() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    private func desk() throws -> Desk {
        let bounds = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        var desk = Desk(displays: [DisplayArea(id: "main", bounds: bounds, usable: bounds)])
        let tab = desk.workspaces.strips[0].tabs[0].id
        try desk.perform(.addWindowRule(chrome, to: tab, number: 1))
        try desk.perform(.addWindowRule(chrome, to: tab, number: 2))
        _ = desk.observe([WindowInfo(id: 7, pid: 5, bundleID: chrome, frame: frame, title: "Mail - Google Chrome")], arrival: .opened, versions: [:], now: 1)
        XCTAssertEqual(desk.numberedWindows(of: chrome).count, 1)
        return desk
    }

    private func answer(_ pages: [String]) throws -> Data {
        try JSONEncoder().encode([ChromeWindow(id: "\"70\"", title: "Mail", x: 0, y: 40, width: 800, height: 600, pages: pages, active: 0, isPrivate: false)])
    }

    private func wait(_ what: String, until done: () -> Bool) {
        let end = Date().addingTimeInterval(5)
        while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertTrue(done(), what)
    }

    func testPagesAreSavedForThisUserOnlyReadAgainAndDeletedWhenTurnedOff() throws {
        let desk = try desk()
        let data = try answer(["https://a.example/"])
        var reads = 0
        let keeper = ChromePageKeeper(url: file, pause: 0) { _, _, _ in data }
        keeper.changed(5) { reads += 1; return desk }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        keeper.setOn(true)
        keeper.changed(5) { reads += 1; return desk }
        keeper.changed(5) { reads += 1; return desk }
        wait("saved") { FileManager.default.fileExists(atPath: self.file.path) }
        XCTAssertEqual(reads, 1)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("Mail"))
        let next = ChromePageKeeper(url: file) { _, _, _ in nil }
        next.setOn(true)
        XCTAssertEqual(next.pages.windows[1]?.addresses, ["https://a.example/"])
        next.setOn(false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(next.pages, ChromePages())
    }

    func testOnlyBlankWindowsAreFilledAndMissingOnesOpenWithTheirPages() throws {
        let desk = try desk()
        var now = try answer(["https://a.example/"])
        let lock = NSLock()
        var orders: [ChromeScript.Order] = []
        let keeper = ChromePageKeeper(url: file, pause: 0) { script, pid, input in
            XCTAssertEqual(pid, 5)
            lock.lock()
            defer { lock.unlock() }
            guard script == ChromeScript.open else { return now }
            orders.append(try! JSONDecoder().decode(ChromeScript.Order.self, from: input!))
            return Data()
        }
        keeper.setOn(true)
        keeper.changed(5) { desk }
        wait("remembered") { keeper.pages.windows[1] != nil }
        keeper.fillBlankWindows(5) { desk }
        var opened: Bool?
        XCTAssertTrue(keeper.openWindow(1, 5) { opened = $0 })
        XCTAssertFalse(keeper.openWindow(2, 5) { _ in })
        wait("opened") { opened != nil }
        lock.lock()
        XCTAssertEqual(orders.map(\.id), [nil])
        XCTAssertEqual(orders.first?.addresses, ["https://a.example/"])
        now = try answer(["chrome://newtab/"])
        lock.unlock()
        keeper.fillBlankWindows(5) { desk }
        wait("filled") { lock.lock(); defer { lock.unlock() }; return orders.count == 2 }
        XCTAssertEqual(orders.last?.id, "\"70\"")
    }

    func testAScriptGetsItsInputAndAFailureIsNoticed() throws {
        let echo = "ObjC.import('Foundation'); function run(argv) { return argv[0] + ObjC.unwrap($.NSString.alloc.initWithDataEncoding($.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile, $.NSUTF8StringEncoding)); }"
        let answer = try XCTUnwrap(ChromeScript.run(echo, 12, Data(" é".utf8)))
        XCTAssertEqual(String(decoding: answer, as: UTF8.self).trimmingCharacters(in: .newlines), "12 é")
        XCTAssertNil(ChromeScript.run("function run() { throw new Error('no'); }", 1, Data(repeating: 65, count: 300_000)))
    }

    private static let fakeChrome = """
        var made = [], input = '';
        function fakeWindow(id, mode, addresses) {
            const tabs = addresses.map(url => ({ url }));
            const list = { url: () => tabs.map(tab => tab.url), push: tab => tabs.push(tab) };
            Object.defineProperty(list, 'length', { get: () => tabs.length });
            [0, 1, 2].forEach(index => Object.defineProperty(list, index, { get: () => tabs[index] }));
            const window = { id: () => id, mode: () => mode, name: () => 'Page ' + id, bounds: () => ({ x: 1, y: 2, width: 3, height: 4 }), tabs: list, all: tabs };
            let active = 1;
            Object.defineProperty(window, 'activeTabIndex', { get: () => Object.assign(() => active, { valueOf: () => active }), set: value => { active = value; } });
            return window;
        }
        var all = [fakeWindow('1', 'normal', ['https://a.example/', null]), fakeWindow('2', 'incognito', ['https://secret.example/']), fakeWindow('3', 'normal', ['chrome://newtab/']),
                   fakeWindow('4', 'normal', ['chrome://newtab/', 'chrome://newtab/', ''])];
        function Application(pid) {
            const windows = () => all;
            windows.byId = id => all.find(window => window.id() === id);
            return { windows, Window: () => ({ make: () => { const window = fakeWindow('new', 'normal', ['']); made.push(window); return window; } }), Tab: tab => tab };
        }
        var ObjC = { import: () => {}, unwrap: value => value };
        var $ = { NSFileHandle: { fileHandleWithStandardInput: { readDataToEndOfFile: 0 } }, NSString: { alloc: { initWithDataEncoding: () => input } } };
        """

    func testTheScriptsReadAndOpenPagesAndNeverReadPrivateOnes() throws {
        let context = try XCTUnwrap(JSContext())
        context.exceptionHandler = { XCTFail($1?.toString() ?? "") }
        context.evaluateScript(Self.fakeChrome)
        context.evaluateScript(ChromeScript.read)
        let text = try XCTUnwrap(context.evaluateScript("run(['5'])")?.toString())
        XCTAssertFalse(text.contains("secret"))
        let windows = try JSONDecoder().decode([ChromeWindow].self, from: Data(text.utf8))
        XCTAssertEqual(windows.map(\.isPrivate), [false, true, false, false])
        XCTAssertEqual(windows.map(\.isBlank), [false, false, true, true])
        XCTAssertEqual(windows[0].pages, ["https://a.example/", ""])

        context.evaluateScript(ChromeScript.open)
        func open(_ id: String?) throws -> String? {
            let order = ChromeScript.Order(id: id, addresses: ["https://x.example/", "https://y.example/"], active: 1, blank: ChromeWindow.blankPages.sorted())
            context.setObject(String(decoding: try JSONEncoder().encode(order), as: UTF8.self), forKeyedSubscript: "input" as NSString)
            return context.evaluateScript("run(['5'])")?.toString()
        }
        XCTAssertEqual(try open(windows[0].id), "in use")
        XCTAssertEqual(try open(windows[2].id), "done")
        XCTAssertEqual(context.evaluateScript("all[2].tabs.url().join(' ')")?.toString(), "https://x.example/ https://y.example/")
        XCTAssertEqual(try open(windows[3].id), "done")
        XCTAssertEqual(context.evaluateScript("all[3].tabs.url().join(' ') + all[3].activeTabIndex()")?.toString(), "https://x.example/ https://y.example/ 2")
        XCTAssertEqual(try open(nil), "done")
        XCTAssertEqual(context.evaluateScript("made.length + ' ' + made[0].tabs.url().join(' ') + ' ' + made[0].activeTabIndex()")?.toString(), "1 https://x.example/ https://y.example/ 2")
    }
}

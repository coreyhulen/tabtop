// SPDX-License-Identifier: MIT

import Darwin
import XCTest
@testable import TabtopControl
@testable import TileCore

final class SocketTests: XCTestCase {
    private var folder: URL!
    private var host: TestHost!
    private var server: ControlServer!
    private var feed: ChangeFeed!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tt-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        host = TestHost()
        server = makeServer()
    }

    override func tearDownWithError() throws {
        server.stop()
        try FileManager.default.removeItem(at: folder)
    }

    private func makeServer(allowed: uid_t = getuid()) -> ControlServer {
        let service = ControlService(host: host)
        feed = ChangeFeed(state: { service.state }) { [weak self] in self?.server.publish($0) }
        return ControlServer(folder: folder, allowed: allowed, begin: { [weak self] in self?.feed.begin(isFirst: $0) ?? Data() }) { service.respond(to: $0) }
    }

    private func mode(_ url: URL) -> Int { (try! FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as! NSNumber).intValue }
    private var socketURL: URL { ControlSocket.url(in: folder) }

    private func away<Result>(_ work: @escaping () -> Result) -> Result {
        var result: Result?
        let done = expectation(description: "answered")
        DispatchQueue.global().async {
            let found = work()
            DispatchQueue.main.async { result = found; done.fulfill() }
        }
        wait(for: [done], timeout: 20)
        return result!
    }

    private func command(_ words: String..., read: ((String) throws -> String)? = nil) -> (code: Int32, out: String, err: String) {
        var (out, err) = ("", "")
        return away { [folder] in
            var runner = Runner(folder: folder!, out: { out += $0 + "\n" }, err: { err += $0 + "\n" })
            if let read { runner.read = read }
            let code = runner.run(words)
            return (code, out, err)
        }
    }

    private func raw(_ data: Data, finish: Bool = false) -> Data {
        away { [socketURL] in
            guard let descriptor = try? ControlSocket.connect(to: socketURL) else { return Data() }
            defer { close(descriptor) }
            ControlSocket.setTimeout(descriptor, reading: 5, writing: 5)
            _ = ControlSocket.write(data, to: descriptor)
            if finish { shutdown(descriptor, SHUT_WR) }
            var rest = Data()
            guard case .line(let line) = ControlSocket.readLine(descriptor, &rest, limit: 1 << 24) else { return Data() }
            return line
        }
    }

    func testCommandsReachTheApp() throws {
        try server.start()
        let made = command("tab", "new", "Work", "--json")
        XCTAssertEqual(made.code, 0)
        XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: Data(made.out.utf8))["name"], "Work")
        XCTAssertEqual(command("tab", "rename", "Work", "Play").code, 0)
        XCTAssertTrue(command("tab", "list").out.contains("Play"))
        XCTAssertEqual(command("tab", "close", "Nope").code, 2)
        XCTAssertEqual(command("tab", "reopen").code, 4)
        XCTAssertTrue(command("status").out.contains("0.3"))
        let config = command("config", "export").out
        XCTAssertEqual(command("config", "import", "file.json", read: { $0 == "file.json" ? config : "" }).code, 0)
        XCTAssertEqual(command("config", "import", "/no/such/file").code, 2)
    }

    func testAnAIAppReachesTheAppAndNoticesWhenItQuits() throws {
        try server.start()
        let mcp = MCPServer(version: "1") { [folder] in try ControlClient.ask(Request($0), folder: folder!) }
        func call(_ name: String, _ input: JSONValue) -> JSONValue {
            away {
                mcp.answer(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": [
                    "name": .string(name), "arguments": input,
                    "_meta": ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": [:]],
                ]])!["result"]!
            }
        }
        let made = call("apply_layout", ["tabs": [["name": "Work", "windows": [1]]]])
        XCTAssertEqual(made["isError"], false)
        XCTAssertEqual(made["structuredContent"]?["changed"], true)
        XCTAssertTrue(command("ai", "changes").out.contains("An AI app"))
        XCTAssertEqual(command("ai", "undo").code, 0)
        XCTAssertFalse(command("tab", "list").out.contains("Work"))
        server.stop()
        XCTAssertEqual(call("get_state", [:])["isError"], true)
    }

    func testErrorsInJSON() throws {
        try server.start()
        let answer = command("tab", "reopen", "--json")
        XCTAssertEqual(answer.out, "")
        XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: Data(answer.err.utf8))["error"]?["code"], "refused")
    }

    func testOnlyThisUserCanReachTheSocket() throws {
        try server.start()
        XCTAssertEqual(mode(folder), 0o700)
        XCTAssertEqual(mode(socketURL), 0o600)
    }

    func testAnotherUserIsRefused() throws {
        server = makeServer(allowed: getuid() + 1)
        try server.start()
        let before = host.desk.workspaces
        XCTAssertEqual(command("tab", "new", "Work").code, 1)
        XCTAssertEqual(host.desk.workspaces, before)
    }

    func testStaleSocketIsReplacedAndALiveOneIsNot() throws {
        let old = try ControlSocket.make()
        XCTAssertEqual(try ControlSocket.withAddress(socketURL) { Darwin.bind(old, $0, $1) }, 0)
        close(old)
        XCTAssertTrue(FileManager.default.fileExists(atPath: socketURL.path))
        XCTAssertEqual(command("tab", "new").code, 3)
        try server.start()
        XCTAssertEqual(command("tab", "list").code, 0)
        let second = makeServer()
        XCTAssertThrowsError(try second.start())
        second.stop()
        XCTAssertEqual(command("tab", "list").code, 0)
    }

    func testSomethingElseInThePlaceIsLeftAlone() throws {
        try Data("mine".utf8).write(to: socketURL)
        XCTAssertThrowsError(try server.start())
        server.stop()
        XCTAssertEqual(try String(contentsOf: socketURL, encoding: .utf8), "mine")
    }

    func testStoppingRemovesTheSocket() throws {
        try server.start()
        server.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: socketURL.path))
        XCTAssertEqual(command("tab", "new").code, 3)
        try server.start()
        XCTAssertEqual(command("tab", "new").code, 0)
    }

    func testBadInputIsAnsweredAndTheAppGoesOn() throws {
        try server.start()
        for text in ["nonsense\n", "{}\n", "[1,2]\n", "\n", "{\"version\":1,\"command\":\"tab list\",\"arguments\":{}}\n", String(repeating: "[", count: 100_000) + "\n"] {
            XCTAssertTrue(String(decoding: raw(Data(text.utf8)), as: UTF8.self).contains("\"usage\""), String(text.prefix(30)))
        }
        XCTAssertTrue(String(decoding: raw(Data(repeating: 97, count: ControlSocket.longestRequest + 70_000)), as: UTF8.self).contains("1 MB"))
        XCTAssertEqual(raw(Data("half".utf8), finish: true), Data())
        XCTAssertEqual(command("tab", "list").code, 0)
    }

    func testManyCommandsAtOnce() throws {
        try server.start()
        let before = host.desk.workspaces.strips[0].tabs.count
        let codes = away { [folder] () -> [Int32] in
            let lock = NSLock()
            var codes: [Int32] = []
            DispatchQueue.concurrentPerform(iterations: 24) { number in
                let code = Runner(folder: folder!, out: { _ in }, err: { _ in }).run(["tab", "new", "T\(number)"])
                lock.withLock { codes.append(code) }
            }
            return codes
        }
        XCTAssertEqual(codes, Array(repeating: 0, count: 24))
        XCTAssertEqual(host.desk.workspaces.strips[0].tabs.count, before + 24)
        XCTAssertEqual(Set(host.desk.workspaces.strips[0].tabs.map(\.id)).count, before + 24)
    }

    func testNotRunningReadsWhatWasSaved() throws {
        XCTAssertEqual(command("tab", "list").code, 0)
        _ = try host.desk.perform(.newTab())
        _ = try host.desk.perform(.renameTab(host.desk.workspaces.strips[0].activeID, "Saved"))
        let file = folder.appendingPathComponent("tabs.json")
        try JSONEncoder().encode(host.desk.saved).write(to: file)
        let listed = command("tab", "list")
        XCTAssertEqual(listed.code, 0)
        XCTAssertTrue(listed.out.contains("Saved") && listed.err.contains("not running"), listed.out + listed.err)
        for words in [["app", "list"], ["settings", "list"], ["shortcuts", "list"], ["group", "list"], ["layout", "get"], ["config", "export"]] {
            XCTAssertEqual(away { [folder] in Runner(folder: folder!, out: { _ in }, err: { _ in }).run(words) }, 0, "\(words)")
        }
        let saved = try Data(contentsOf: file)
        let refused = command("tab", "rename", "Saved", "X")
        XCTAssertEqual(refused.code, 3)
        XCTAssertTrue(refused.err.contains("Nothing was changed"))
        XCTAssertEqual(command("window", "list").code, 3)
        XCTAssertEqual(command("watch").code, 3)
        XCTAssertEqual(try Data(contentsOf: file), saved)
        try Data("broken".utf8).write(to: file)
        XCTAssertEqual(command("tab", "list").code, 1)
        XCTAssertEqual(try Data(contentsOf: file), Data("broken".utf8))
    }

    func testOpenButSilentAppIsExplained() {
        var err = ""
        var runner = Runner(folder: folder, out: { _ in }, err: { err += $0 })
        runner.isAppRunning = { true }
        XCTAssertEqual(runner.run(["tab", "new"]), 3)
        XCTAssertTrue(err.contains("Accessibility"))
    }

    func testWatchPrintsOneLinePerChange() throws {
        try server.start()
        XCTAssertFalse(server.isWatched)
        let lines = expectation(description: "three lines")
        lines.expectedFulfillmentCount = 3
        let ended = expectation(description: "ended")
        var seen: [JSONValue] = []
        DispatchQueue.global().async { [folder] in
            try? ControlClient.watch(Request(Invocation(command: ["watch"], arguments: [:])), folder: folder!) { line in
                let value = try! JSONDecoder().decode(JSONValue.self, from: line)
                DispatchQueue.main.async { seen.append(value); lines.fulfill() }
                return true
            }
            ended.fulfill()
        }
        let limit = Date() + 5
        while !server.isWatched, Date() < limit { RunLoop.main.run(until: Date() + 0.01) }
        feed.flush()
        try host.desk.perform(.newTab())
        feed.flush()
        feed.flush()
        try host.desk.perform(.change(.autoCollapsesGroups(false)))
        feed.changed()
        feed.changed()
        wait(for: [lines], timeout: 5)
        XCTAssertEqual(seen[0]["changed"], .array([]))
        XCTAssertTrue(seen[1]["changed"]!.array!.contains("tabs"))
        XCTAssertTrue(seen[2]["changed"]!.array!.contains("settings"))
        server.stop()
        wait(for: [ended], timeout: 5)
    }

    func testWatcherThatLeavesIsForgotten() throws {
        try server.start()
        let descriptor = try XCTUnwrap(ControlSocket.connect(to: socketURL))
        _ = ControlSocket.write(try JSONEncoder().encode(Request(Invocation(command: ["watch"], arguments: [:]))) + Data([10]), to: descriptor)
        func waitUntil(_ value: Bool) {
            let limit = Date() + 5
            while server.isWatched != value, Date() < limit { RunLoop.main.run(until: Date() + 0.01) }
        }
        waitUntil(true)
        XCTAssertTrue(server.isWatched)
        close(descriptor)
        waitUntil(false)
        XCTAssertFalse(server.isWatched)
    }

    func testOutputCannotControlTheTerminal() {
        XCTAssertEqual(Runner.safe("a\u{1b}[31m\u{9b}2J\nb"), "a?[31m?2J\nb")
        XCTAssertEqual(Runner.escaped("\"\u{9b}\""), "\"\\u009b\"")
    }
}

final class CommandLinkTests: XCTestCase {
    private var folder: URL!
    private var command: URL { folder.appendingPathComponent("app/tabtop") }
    private var bin: String { folder.appendingPathComponent("bin").path }
    private var other: String { folder.appendingPathComponent("other").path }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("tt-\(UUID().uuidString.prefix(8))")
        for name in ["app", "bin", "other"] { try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true) }
        FileManager.default.createFile(atPath: command.path, contents: Data(), attributes: [.posixPermissions: 0o755])
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    func testMakesOneLinkAndReplacesNothing() throws {
        XCTAssertTrue(try CommandLink.install(command: command, path: [bin], folder: bin).hasPrefix("Made"))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: bin + "/tabtop"), command.path)
        XCTAssertTrue(try CommandLink.install(command: command, path: [bin], folder: bin).contains("already there"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: bin), ["tabtop"])
    }

    func testRefusesWhenTheNameIsTakenAnywhereOnThePath() throws {
        try Data("mine".utf8).write(to: URL(fileURLWithPath: other + "/tabtop"))
        XCTAssertThrowsError(try CommandLink.install(command: command, path: [bin, other], folder: bin))
        XCTAssertThrowsError(try CommandLink.make(to: command, in: other))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: bin), [])
        XCTAssertEqual(try String(contentsOfFile: other + "/tabtop", encoding: .utf8), "mine")
    }

    func testABrokenLinkIsLeftAlone() throws {
        try FileManager.default.createSymbolicLink(atPath: bin + "/tabtop", withDestinationPath: "/no/such/file")
        XCTAssertThrowsError(try CommandLink.install(command: command, path: [bin], folder: bin))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: bin + "/tabtop"), "/no/such/file")
    }

    func testStatusTellsAMissingAnInstalledAndATakenCommandApart() throws {
        let link = bin + "/tabtop"
        func status() -> CommandLink.Status { CommandLink.status(of: command, in: [other, bin]) }
        XCTAssertEqual(status(), .missing)
        _ = try CommandLink.install(command: command, path: [bin], folder: bin)
        XCTAssertEqual(status(), .installed(at: link))
        try FileManager.default.removeItem(atPath: link)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "/Old/Tabtop.app/Contents/Helpers/tabtop")
        XCTAssertEqual(status(), .otherCopy(at: link, app: "/Old/Tabtop.app"))
        try Data("mine".utf8).write(to: URL(fileURLWithPath: other + "/tabtop"))
        XCTAssertEqual(status(), .taken(at: other + "/tabtop"))
    }

    func testRefusingAnotherCopysLinkSaysWhatToDoAndKeepsTheLink() throws {
        let link = bin + "/tabtop"
        let old = "/Old/Tabtop.app/Contents/Helpers/tabtop"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: old)
        XCTAssertThrowsError(try CommandLink.install(command: command, path: [bin], folder: bin)) {
            let message = ($0 as? ControlError)?.message ?? ""
            XCTAssertTrue(message.contains("/Old/Tabtop.app") && message.contains("delete \(link)"), message)
        }
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link), old)
    }

    func testFolderMustBeOnThePath() {
        XCTAssertThrowsError(try CommandLink.install(command: command, path: [other], folder: bin))
        XCTAssertThrowsError(try CommandLink.make(to: folder.appendingPathComponent("missing"), in: bin))
        XCTAssertNil(CommandLink.folder(in: ["/usr/bin"]))
        XCTAssertEqual(CommandLink.folder(in: ["/usr/local/bin", "/h/.local/bin"], home: "/h", isWritable: { _ in true }), "/h/.local/bin")
        XCTAssertEqual(CommandLink.folder(in: ["/usr/local/bin", "/h/.local/bin"], home: "/h", isWritable: { $0 == "/usr/local/bin" }), "/usr/local/bin")
    }
}

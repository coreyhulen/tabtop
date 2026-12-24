// SPDX-License-Identifier: MIT

import Darwin
import XCTest
@testable import TabtopControl
@testable import TileCore

final class MCPServerTests: AITestCase {
    private let meta: JSONValue = ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": [:],
                                   "io.modelcontextprotocol/clientInfo": ["name": "claude-code", "version": "1"]]
    private lazy var server = makeServer()

    private func makeServer(_ ask: ((ToolCall) throws -> Response)? = nil) -> MCPServer {
        MCPServer(version: "0.3") { [unowned self] call in try ask?(call) ?? ControlService(host: self.host).respond(to: Request(call)) }
    }

    private func ask(_ method: String, _ params: [String: JSONValue] = [:], modern: Bool = true) -> JSONValue {
        var params = params
        if modern { params["_meta"] = meta }
        return server.answer(["jsonrpc": "2.0", "id": 7, "method": .string(method), "params": .object(params)]) ?? .null
    }

    func testCurrentProtocol() {
        let found = ask("server/discover")["result"]!
        XCTAssertEqual(found["supportedVersions"], ["2026-07-28"])
        XCTAssertEqual(found["resultType"], "complete")
        XCTAssertNotNil(found["capabilities"]?["tools"])
        XCTAssertNotNil(found["ttlMs"]?.number)
        XCTAssertEqual(found["_meta"]?["io.modelcontextprotocol/serverInfo"]?["name"], "tabtop")
        let tools = ask("tools/list")["result"]!
        XCTAssertEqual(tools["tools"]?.array?.count, AITools.all.count)
        XCTAssertEqual(tools["cacheScope"], "public")
        XCTAssertEqual(tools, ask("tools/list")["result"]!)
        let made = ask("tools/call", ["name": "edit_tabs", "arguments": ["operation": "new", "name": "Work"]])["result"]!
        XCTAssertEqual(made["isError"], false)
        XCTAssertEqual(made["resultType"], "complete")
        XCTAssertEqual(try JSONDecoder().decode(JSONValue.self, from: Data(made["content"]!.array![0]["text"]!.string!.utf8)), made["structuredContent"])
        XCTAssertEqual(tabNames, ["New Tab", "Work"])
        XCTAssertEqual(host.aiChanges.all.last?.client, "claude-code")
    }

    func testCurrentProtocolProblems() {
        func code(_ meta: JSONValue?) -> Double? {
            var params: [String: JSONValue] = [:]
            if let meta { params["_meta"] = meta }
            return ask("tools/list", params, modern: false)["error"]?["code"]?.number
        }
        XCTAssertEqual(code(nil), -32602)
        XCTAssertEqual(code(["io.modelcontextprotocol/protocolVersion": "2026-07-28"]), -32602)
        XCTAssertEqual(code(["io.modelcontextprotocol/protocolVersion": "2099-01-01", "io.modelcontextprotocol/clientCapabilities": [:]]), -32022)
        XCTAssertEqual(ask("tools/list", ["cursor": "x"])["error"]?["code"], -32602)
        XCTAssertEqual(ask("resources/list")["error"]?["code"], -32601)
        XCTAssertEqual(ask("tools/call", ["name": "nope"])["error"]?["code"], -32602)
        XCTAssertEqual(ask("tools/call")["error"]?["code"], -32602)
        XCTAssertEqual(ask("tools/call", ["name": "undo", "arguments": [1]])["error"]?["code"], -32602)
        XCTAssertEqual(server.answer(["id": 1, "method": "ping"])?["error"]?["code"], -32600)
        XCTAssertEqual(server.answer([1, 2])?["error"]?["code"], -32600)
        XCTAssertEqual(server.answer(["jsonrpc": "2.0", "id": .null, "method": "ping"])?["error"]?["code"], -32600)
        XCTAssertNil(server.answer(["jsonrpc": "2.0", "method": "notifications/anything"]))
        XCTAssertNil(server.answer(["jsonrpc": "2.0", "id": 3, "result": [:]]))
    }

    func testOlderProtocols() {
        for version in ["2025-11-25", "2025-06-18", "2024-11-05"] {
            server = makeServer()
            let hello = ask("initialize", ["protocolVersion": .string(version), "capabilities": [:], "clientInfo": ["name": "Claude", "version": "1"]], modern: false)["result"]!
            XCTAssertEqual(hello["protocolVersion"], .string(version))
            XCTAssertEqual(hello["serverInfo"]?["version"], "0.3")
            XCTAssertNil(server.answer(["jsonrpc": "2.0", "method": "notifications/initialized"]))
            XCTAssertEqual(ask("ping", modern: false)["result"], [:])
            XCTAssertEqual(ask("tools/list", modern: false)["result"]?["tools"]?.array?.count, AITools.all.count)
            let state = ask("tools/call", ["name": "get_state"], modern: false)["result"]!
            XCTAssertNil(state["resultType"])
            XCTAssertNotNil(state["structuredContent"]?["displays"])
        }
        server = makeServer()
        XCTAssertEqual(ask("initialize", ["protocolVersion": "1999-01-01"], modern: false)["result"]?["protocolVersion"], "2025-11-25")
    }

    func testMistakesComeBackAsToolErrors() {
        let answer = ask("tools/call", ["name": "edit_tabs", "arguments": ["operation": "rename", "tab": 9, "name": "x"]])["result"]!
        XCTAssertEqual(answer["isError"], true)
        XCTAssertTrue(answer["content"]!.array![0]["text"]!.string!.contains("There is no tab 9"))
    }

    func testNotRunningAndQuittingMidCall() {
        server = makeServer { _ in throw ControlError.notRunning("Tabtop is not running.") }
        func text() -> String { ask("tools/call", ["name": "get_state"])["result"]!["content"]!.array![0]["text"]!.string! }
        XCTAssertTrue(text().contains("not running"))
        XCTAssertNotNil(ask("tools/list")["result"])
        server = makeServer { _ in throw ControlError.failed("Tabtop did not answer. It may have quit.") }
        XCTAssertTrue(text().contains("may or may not have happened"))
    }

    private func serve(_ server: MCPServer, _ input: Data) -> [JSONValue] {
        var (into, out) = ([Int32](repeating: 0, count: 2), [Int32](repeating: 0, count: 2))
        XCTAssertEqual(pipe(&into) | pipe(&out), 0)
        let done = expectation(description: "served")
        DispatchQueue.global().async {
            _ = ControlSocket.write(input, to: into[1])
            close(into[1])
        }
        DispatchQueue.global().async {
            server.serve(input: into[0], output: out[1])
            close(out[1])
            done.fulfill()
        }
        let data = FileHandle(fileDescriptor: out[0], closeOnDealloc: true).readDataToEndOfFile()
        wait(for: [done], timeout: 10)
        close(into[0])
        return data.split(separator: 10).map { try! JSONDecoder().decode(JSONValue.self, from: $0) }
    }

    func testOnlyProtocolMessagesOneLineEachUntilInputEnds() {
        let ping = Data("{\"jsonrpc\":\"2.0\",\"id\":\"a\",\"method\":\"ping\"}".utf8)
        var input = Data("not json\n\n".utf8) + ping + Data("\n".utf8)
        input += Data(repeating: 65, count: (1 << 20) + 200_000) + Data("\n".utf8) + ping
        let answers = serve(makeServer { _ in Response() }, input)
        XCTAssertEqual(answers.map { $0["error"]?["code"]?.number }, [-32700, nil, -32600, nil])
        XCTAssertEqual(answers.map { $0["id"] }, [.null, "a", .null, "a"])
    }

    func testACanceledCallGetsNoAnswer() {
        let gate = DispatchSemaphore(value: 0)
        let slow = makeServer { call in
            if call.name == "get_state" { _ = gate.wait(timeout: .now() + 0.5) }
            return Response(result: [:])
        }
        func line(_ id: Int, _ name: String) -> String {
            JSONValue.object(["jsonrpc": "2.0", "id": JSONValue(id), "method": "tools/call", "params": ["name": .string(name), "_meta": meta]]).text() + "\n"
        }
        let cancel = "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/cancelled\",\"params\":{\"requestId\":2}}\n"
        let answers = serve(slow, Data((line(1, "get_state") + line(2, "undo") + cancel + line(3, "export_setup")).utf8))
        XCTAssertEqual(answers.map { $0["id"] }, [1, 3])
    }

    func testSetupTextIsQuotedForEveryPlaceItGoes() throws {
        let path = "/Users/x/My \"Apps\"/it's/Tabtop.app/Contents/Helpers/tabtop"
        for line in [AIApp.claudeCode, .codex, .grokBuild].compactMap({ app in AISetup.guide(for: app, command: path).steps.compactMap(\.copy).first { $0.contains(" mcp add ") } }) {
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
            shell.arguments = ["-f", "-c", "printf '%s\\n' " + line]
            let output = Pipe()
            shell.standardOutput = output
            try shell.run()
            let words = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
            XCTAssertEqual(words.suffix(3), ["--", path, "mcp"], line)
        }
        for app in [AIApp.claudeDesktop, .grokBuild, .other] {
            let text = try XCTUnwrap(AISetup.guide(for: app, command: path).steps.compactMap(\.copy).first { $0.hasPrefix("{") })
            let server = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))["mcpServers"]?["tabtop"]
            XCTAssertEqual(server?["command"], .string(path))
            XCTAssertEqual(server?["args"], ["mcp"])
        }
        XCTAssertEqual(AISetup.toml("/a \"b\"/tabtop"), "[mcp_servers.tabtop]\ncommand = \"/a \\\"b\\\"/tabtop\"\nargs = [\"mcp\"]")
    }

    func testEveryAppHasAWholeGuide() {
        for app in AIApp.allCases {
            let guide = AISetup.guide(for: app, command: "/a b/tabtop")
            XCTAssertFalse(guide.steps.isEmpty || guide.check.isEmpty || guide.remove.isEmpty || guide.ask.isEmpty, app.name)
            for step in guide.steps + guide.check + guide.remove {
                XCTAssertTrue(AISetup.text(for: app, command: "/a b/tabtop").contains(step.text))
            }
            XCTAssertTrue(AISetup.text(for: app, command: "/a b/tabtop").contains(guide.link.address))
        }
        let bot = AISetup.text(for: .grokBot, command: "/a b/tabtop")
        for part in ["Ask every time", "far beyond Tabtop", "not in the undo list", "Nobody has tried", "tabtop --help", "tabtop status --json"] { XCTAssertTrue(bot.contains(part), part) }
        XCTAssertFalse(bot.contains("Always allow"))
        XCTAssertTrue(AISetup.isTemporary("/private/var/folders/x/AppTranslocation/1/d/Tabtop.app/Contents/Helpers/tabtop"))
    }

    func testSimulatedClientsConnectAndAreNoted() {
        let clients: [(name: String, title: String?, version: String, capabilities: JSONValue, apps: [AIApp])] = [
            ("codex-mcp-client", "Codex", "2025-06-18", ["elicitation": [:]], [.chatGPT, .codex]), ("claude-code", nil, "2025-11-25", ["roots": [:]], [.claudeCode]),
            ("claude-ai", nil, "2025-06-18", [:], [.claudeDesktop]), ("grok-shell", nil, "2025-03-26", [:], [.grokBuild]), ("Some App", nil, "2024-11-05", [:], [.other]),
        ]
        for client in clients {
            let greeted = expectation(description: client.name)
            server = MCPServer(version: "1", greet: { [unowned self] name in
                DispatchQueue.main.async {
                    _ = ControlService(host: self.host).respond(to: Request(connecting: AIClient(name: name, command: self.host.command)))
                    greeted.fulfill()
                }
                return true
            }) { [unowned self] in ControlService(host: self.host).respond(to: Request($0)) }
            var info: [String: JSONValue] = ["name": .string(client.name), "version": "1"]
            if let title = client.title { info["title"] = .string(title) }
            let hello = ask("initialize", ["protocolVersion": .string(client.version), "capabilities": client.capabilities, "clientInfo": .object(info)], modern: false)["result"]
            XCTAssertEqual(hello?["protocolVersion"], client.version == "2025-03-26" ? "2024-11-05" : .string(client.version))
            XCTAssertNil(server.answer(["jsonrpc": "2.0", "method": "notifications/initialized"]))
            XCTAssertEqual(ask("tools/list", modern: false)["result"]?["tools"]?.array?.count, AITools.all.count)
            wait(for: [greeted], timeout: 5)
            for app in client.apps {
                guard case .connected(let name, _, false) = host.aiConnections.status(of: app, command: host.command) else { XCTFail("\(app)"); continue }
                XCTAssertTrue(name.contains(client.name), name)
            }
        }
    }

    func testToolsStayInsideTheLimitsOfOpenAIAndXAI() {
        for tool in AITools.all {
            XCTAssertLessThan(tool.input.text().utf8.count, 5000, tool.name)
            XCTAssertEqual(tool.input["type"], "object")
            XCTAssertLessThanOrEqual("mcp__tabtop__\(tool.name)".count, 64)
            for word in ["oneOf", "anyOf", "allOf", "$ref"] { XCTAssertFalse(tool.input.text().contains("\"\(word)\""), tool.name) }
        }
        XCTAssertLessThanOrEqual(MCPServer.instructions.count, 512)
        for number in 4...60 { host.open(WindowID(number), "com.google.Chrome") }
        XCTAssertLessThan(done("get_state").text().count, 40_000)
    }
}

final class AIConnectionTests: XCTestCase {
    func testNamesAreCleanedKeptAndLimited() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/ai-apps.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let connections = AIConnections(file: file)
        XCTAssertEqual(connections.status(of: .codex, command: "/a"), .waiting)
        connections.note(AIClient(name: "codex\u{1b}[31m\u{202e}\n" + String(repeating: "x", count: 500), command: "/a"))
        XCTAssertLessThanOrEqual(connections.all[0].name.count, 60)
        XCTAssertFalse(connections.all[0].name.unicodeScalars.contains { $0.value < 32 || $0.value == 0x202e })
        for number in 0..<30 { connections.note(AIClient(name: "App \(number)", command: "/a")) }
        connections.note(AIClient(name: "Claude Code", command: "/old/tabtop"))
        let again = AIConnections(file: file)
        XCTAssertEqual(again.all, connections.all)
        XCTAssertEqual(again.all.count, AIConnections.limit)
        guard case .connected("Claude Code", _, true) = again.status(of: .claudeCode, command: "/new/tabtop") else { return XCTFail() }
        try Data("damaged".utf8).write(to: file)
        XCTAssertEqual(AIConnections(file: file).all, [])
    }
}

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

    func testSetupText() throws {
        XCTAssertEqual(AISetup.claudeCode(command: "/a b/tabtop"), "claude mcp add --scope user --transport stdio tabtop -- '/a b/tabtop' mcp")
        let config = try JSONDecoder().decode(JSONValue.self, from: Data(AISetup.claudeDesktop(command: "/a b/tabtop").utf8))
        XCTAssertEqual(config["mcpServers"]?["tabtop"]?["command"], "/a b/tabtop")
        XCTAssertEqual(config["mcpServers"]?["tabtop"]?["args"], ["mcp"])
    }
}

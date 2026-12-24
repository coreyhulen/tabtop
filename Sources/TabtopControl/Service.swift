import Foundation
import TileCore

public struct Request: Codable, Equatable {
    public static let currentVersion = 1
    public var version = Request.currentVersion
    public var command: [String]
    public var arguments: [String: [String]]
    public var tool: ToolCall?

    public init(_ invocation: Invocation) {
        command = invocation.command
        arguments = invocation.arguments
    }

    public init(_ call: ToolCall) {
        command = ["mcp"]
        arguments = [:]
        tool = call
    }

    var isWatch: Bool { command == ["watch"] }
}

public struct Response: Codable, Equatable {
    public struct Problem: Codable, Equatable {
        public let code: String
        public let message: String
    }
    public var result: JSONValue?
    public var message: String?
    public var error: Problem?

    static func failure(_ error: ControlError) -> Response { Response(error: Problem(code: error.code, message: error.message)) }
}

public final class ControlService {
    private let host: ControlHost

    public init(host: ControlHost) { self.host = host }

    public var state: JSONValue { Call(host: host, arguments: [:]).state }

    public func respond(to request: Request) -> Response {
        do {
            guard request.version == Request.currentVersion else {
                throw ControlError.failed("This command and the running Tabtop are different versions. Rebuild, then restart Tabtop.")
            }
            if let call = request.tool { return Response(result: try AIService(host: host).run(call)) }
            guard let command = Commands.all.first(where: { $0.path == request.command }), command.place != .here else {
                throw ControlError.usage("The running Tabtop does not know “\(request.command.joined(separator: " "))”.")
            }
            try command.check(request.arguments)
            let answer = try command.run(Call(host: host, arguments: request.arguments))
            return Response(result: answer.result, message: answer.message)
        } catch let error as ControlError {
            return .failure(error)
        } catch {
            return .failure(.failed("\(error)"))
        }
    }
}

public final class ChangeFeed {
    private let state: () -> JSONValue
    private let send: (Data) -> Void
    private var last: JSONValue?
    private var isScheduled = false

    public init(state: @escaping () -> JSONValue, send: @escaping (Data) -> Void) {
        self.state = state
        self.send = send
    }

    public static func line(_ state: JSONValue, changed: [String]) -> Data {
        Data((JSONValue.object(["changed": .array(changed.map(JSONValue.string)), "state": state]).text() + "\n").utf8)
    }

    public func begin(isFirst: Bool) -> Data {
        if isFirst { last = nil }
        flush()
        return Self.line(last ?? .null, changed: [])
    }

    public func changed(delay: TimeInterval = 0.05) {
        guard !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.isScheduled = false
            self?.flush()
        }
    }

    public func flush() {
        let new = state()
        defer { last = new }
        guard let last, last != new, case .object(let fields) = new else { return }
        send(Self.line(new, changed: fields.keys.filter { last[$0] != fields[$0] }.sorted()))
    }
}

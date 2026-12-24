// SPDX-License-Identifier: MIT

import Foundation

public enum AIApp: String, CaseIterable, Identifiable {
    case claudeCode = "claude-code", claudeDesktop = "claude-desktop", chatGPT = "chatgpt", codex, grokBuild = "grok-build", grokBot = "grok-bot", other

    public var id: Self { self }

    public var name: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .claudeDesktop: return "Claude Desktop"
        case .chatGPT: return "ChatGPT"
        case .codex: return "Codex"
        case .grokBuild: return "Grok Build"
        case .grokBot: return "Grok Bot"
        case .other: return "Other"
        }
    }

    static func matching(_ client: String) -> [AIApp] {
        let name = client.lowercased()
        if name.contains("grok") { return [.grokBuild] }
        if ["codex", "chatgpt", "openai"].contains(where: name.contains) { return [.chatGPT, .codex] }
        if name.contains("claude") { return [name.contains("code") ? .claudeCode : .claudeDesktop] }
        return [.other]
    }
}

public struct AIClient: Codable, Equatable {
    public var name: String
    public var command: String

    public init(name: String, command: String) {
        self.name = name
        self.command = command
    }
}

public final class AIConnections {
    public struct Connection: Codable, Equatable {
        public let name: String
        public let date: Date
        public let command: String
    }

    public enum Status: Equatable {
        case waiting
        case connected(name: String, date: Date, hasMoved: Bool)
    }

    static let limit = 20
    private let file: URL?
    public private(set) var all: [Connection] = []
    public var onChange: () -> Void = {}

    public init(file: URL?) {
        self.file = file
        if let file, let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode([Connection].self, from: data) {
            all = saved.prefix(Self.limit).map { Connection(name: Self.clean($0.name), date: $0.date, command: $0.command) }
        }
    }

    private static func clean(_ name: String) -> String {
        let name = AIText.clean(name, longest: 60)
        return name.isEmpty ? "An AI app" : name
    }

    public func note(_ client: AIClient, at date: Date = Date()) {
        let new = Connection(name: Self.clean(client.name), date: date, command: String(client.command.prefix(1024)))
        all = Array(([new] + all.filter { $0.name != new.name }).prefix(Self.limit))
        if let file {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(all).write(to: file, options: .atomic)
        }
        onChange()
    }

    public func status(of app: AIApp, command: String) -> Status {
        guard let last = all.first(where: { AIApp.matching($0.name).contains(app) }) else { return .waiting }
        return .connected(name: last.name, date: last.date, hasMoved: last.command != command)
    }

    func json(command: String) -> JSONValue {
        let format = ISO8601DateFormatter()
        return .array(AIApp.allCases.filter { $0 != .grokBot }.map { app in
            guard case .connected(let name, let date, let hasMoved) = status(of: app, command: command) else {
                return ["app": .string(app.name), "lastConnected": "waiting for the first connection"]
            }
            var fields: [String: JSONValue] = ["app": .string(app.name), "lastConnected": .string(format.string(from: date)), "calledItself": .string(name)]
            if hasMoved { fields["problem"] = "Tabtop has moved since then. Set this app up again." }
            return .object(fields)
        })
    }
}

// SPDX-License-Identifier: MIT

import Foundation
import TileCore

public struct AIGuide {
    public struct Step: Equatable {
        public let text: String
        public var copy: String?

        public init(_ text: String, copy: String? = nil) {
            self.text = text
            self.copy = copy
        }
    }

    public let app: AIApp
    public var steps: [Step]
    public var check: [Step]
    public var ask: String
    public var remove: [Step]
    public var notes: [String] = []
    public var link: AppLink

    public var text: String {
        func numbered(_ steps: [Step]) -> String {
            steps.enumerated().map { index, step in
                "\(index + 1). \(step.text)" + (step.copy.map { "\n\n" + $0.split(separator: "\n", omittingEmptySubsequences: false).map { "   " + $0 }.joined(separator: "\n") + "\n" } ?? "")
            }.joined(separator: "\n")
        }
        return (["\(app == .other ? "Another AI app" : app.name)", numbered(steps), "Check it worked\n" + numbered(check), "Try asking\n\n   \(ask)", "Remove it\n" + numbered(remove)]
            + notes + ["Official page: \(link.address)"]).joined(separator: "\n\n")
    }
}

public enum AISetup {
    public static let summary = "Connect an AI app and it can read your tabs, arrange your windows and change Tabtop's setup when you ask it to."
    public static let shared = "A connected app sees app names, tab names, rules and window places, never what is in a window. It cannot close windows, quit other apps or type into anything."
    public static let movingNote = "These steps hold the place Tabtop is in now. If you move Tabtop, do them again."
    public static let cloudNote = "ChatGPT on the web and Grok Bot cannot connect this way, because they run in the cloud and Tabtop only answers on this Mac."
    public static let request = "Look at my windows and suggest a tab layout. Show me a dry run first."

    static func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    static func entry(_ command: String, hasType: Bool = false) -> JSONValue {
        .object(["command": .string(command), "args": ["mcp"]].merging(hasType ? ["type": "stdio"] : [:]) { $1 })
    }

    static func file(_ command: String, hasType: Bool = false) -> String { JSONValue.object(["mcpServers": ["tabtop": entry(command, hasType: hasType)]]).text(pretty: true) }

    static func part(_ command: String, hasType: Bool = false) -> String { "\"tabtop\": " + entry(command, hasType: hasType).text(pretty: true) }

    static func toml(_ command: String) -> String {
        "[mcp_servers.tabtop]\ncommand = \(JSONValue.string(command).text())\nargs = [\"mcp\"]"
    }

    public static func isTemporary(_ command: String) -> Bool { command.contains("/AppTranslocation/") }

    public static func guide(for app: AIApp, command: String) -> AIGuide {
        let run = "\(quoted(command)) mcp"
        switch app {
        case .claudeCode:
            return AIGuide(app: app, steps: [
                .init("Paste this in Terminal and press Return.", copy: "claude mcp add --scope user --transport stdio tabtop -- \(run)"),
                .init("Start a new Claude Code session."),
            ], check: [.init("Paste this in Terminal. The tabtop line says Connected.", copy: "claude mcp list")], ask: request,
                           remove: [.init("Paste this in Terminal.", copy: "claude mcp remove tabtop --scope user")], link: .claudeCode)
        case .claudeDesktop:
            return AIGuide(app: app, steps: [
                .init("In Claude, open the Claude menu at the top of the screen and choose Settings."),
                .init("Select Developer, then Edit Config. Finder shows a file. Open it in a text editor."),
                .init("If the file is empty or holds only {}, replace it with this.", copy: file(command)),
                .init("If it has other settings, keep them. Add this inside “mcpServers”, with a comma between servers.", copy: part(command)),
                .init("Save the file. Quit Claude completely, then open it again."),
            ], check: [.init("In a chat, click the + button and look under Connectors. Tabtop is in the list.")], ask: request,
                           remove: [.init("Open the same file, delete the “tabtop” part, then quit and reopen Claude.")], link: .claudeDesktop)
        case .chatGPT:
            return AIGuide(app: app, steps: [
                .init("In the ChatGPT app on this Mac, open Settings and select MCP servers."),
                .init("Select Add server. Choose STDIO and enter this name.", copy: "tabtop"),
                .init("Enter this as the command.", copy: command),
                .init("If there is a box for arguments, enter this there.", copy: "mcp"),
                .init("If there is only one box for the command, use this instead of the last two.", copy: run),
                .init("Save, then select Restart."),
            ], check: [.init("In a chat, type this. Tabtop is in the list.", copy: "/mcp")], ask: request,
                           remove: [.init("Open Settings > MCP servers and remove tabtop there."), .init("If there is no button for that and you have Codex in Terminal, paste this there.", copy: "codex mcp remove tabtop")],
                           notes: ["ChatGPT and Codex on this Mac share one setup, so do this for one of them."], link: .chatGPT)
        case .codex:
            return AIGuide(app: app, steps: [
                .init("Paste this in Terminal and press Return.", copy: "codex mcp add tabtop -- \(run)"),
                .init("Or, instead of using Terminal, add this to the file ~/.codex/config.toml.", copy: toml(command)),
                .init("Start a new Codex session."),
            ], check: [.init("Paste this in Terminal. Tabtop is in the list.", copy: "codex mcp list"), .init("Or type this in a Codex session.", copy: "/mcp")], ask: request,
                           remove: [.init("Paste this in Terminal.", copy: "codex mcp remove tabtop")],
                           notes: ["ChatGPT and Codex on this Mac share one setup, so do this for one of them."], link: .codex)
        case .grokBuild:
            return AIGuide(app: app, steps: [
                .init("If you connected Claude Code, Grok Build may use that setup already. Check first as described below."),
                .init("In Terminal: paste this and press Return.", copy: "grok mcp add tabtop -- \(run)"),
                .init("Or in the Agents Window: open Customize, then MCPs. Its servers are in ~/.cursor/mcp.json. If that file is new or empty, use this.", copy: file(command, hasType: true)),
                .init("If that file has other servers, add only this inside “mcpServers”.", copy: part(command, hasType: true)),
                .init("Restart Grok Build."),
            ], check: [.init("Paste this in Terminal. Tabtop is in the list.", copy: "grok mcp list"), .init("This finds problems.", copy: "grok mcp doctor tabtop")], ask: request,
                           remove: [.init("Paste this in Terminal.", copy: "grok mcp remove tabtop"), .init("If you used the Agents Window, remove it under Customize > MCPs.")],
                           notes: ["Grok Build in Terminal also reads the Agents Window's file, so one of the two is enough."], link: .grokBuild)
        case .grokBot:
            return AIGuide(app: app, steps: [
                .init("In Tabtop, open Settings > General and press Install Command, unless it says Installed."),
                .init("In Grok Bot, open Settings > Computer > Your computer."),
                .init("Set “Execution on this computer” to “Ask every time”. Grok Bot then asks you before each command."),
                .init("Paste this in a chat with your Bot.", copy: """
                    Use the `tabtop` command on my own Mac, not on your cloud computer, to arrange my windows. Start with `tabtop --help` and `tabtop status --json`. \
                    If the command is not found, use \(quoted(command)). Tell me what you want to change before you change it.
                    """),
            ], check: [.init("Grok Bot asks to run a tabtop command on this Mac, then tells you what it found.")], ask: "Use tabtop to list my tabs and suggest a better layout.",
                           remove: [.init("In Grok Bot, set “Execution on this computer” to “Never allow”.")], notes: [
                               "This does not use the connection the other apps use, because Grok Bot runs in the cloud. The switches on this page do not limit it, and its changes are not in the undo list.",
                               "Letting Grok Bot run commands reaches far beyond Tabtop: a command can read, change or delete your files. Read each one before you allow it.",
                               "Nobody has tried this with Tabtop yet.",
                           ], link: .grokBot)
        case .other:
            return AIGuide(app: app, steps: [
                .init("Find where the app adds a local MCP server, often called STDIO. Give it this command.", copy: command),
                .init("Give it this argument.", copy: "mcp"),
                .init("If it wants one line, use this.", copy: run),
                .init("If it wants JSON, use this.", copy: file(command, hasType: true)),
                .init("Restart the app."),
            ], check: [.init("Look for tabtop in the app's list of servers or tools.")], ask: request,
                           remove: [.init("Remove tabtop from the app's list of servers.")], link: .mcp)
        }
    }

    public static func text(for app: AIApp?, command: String) -> String {
        guard let app else {
            let names = AIApp.allCases.map { "  \($0.rawValue.padding(toLength: 16, withPad: " ", startingAt: 0))\($0 == .other ? "Any other app that runs local MCP servers" : $0.name)" }
            return "\(summary)\n\nName your app to see its steps, for example: tabtop ai setup chatgpt\n\n\(names.joined(separator: "\n"))\n\n\(shared)\n\n\(cloudNote)"
        }
        let guide = guide(for: app, command: command)
        return guide.text + (app == .grokBot ? "" : "\n\n" + movingNote)
    }

    public static func version(of command: URL) -> String {
        let info = command.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist")
        return NSDictionary(contentsOf: info)?["CFBundleShortVersionString"] as? String ?? "development"
    }
}

// SPDX-License-Identifier: MIT

import Foundation
import TileCore

public enum Help {
    private static let topicSummaries = [
        "tab": "Make, change, move and close tabs.", "group": "Make and change tab groups.", "window": "Move, focus, float and tile windows.",
        "layout": "Change how a tab arranges its windows.", "app": "Choose where apps open.", "icon": "Find icons.", "desktop": "Show or hide the desktop.",
        "settings": "Read and change settings.", "shortcuts": "Read and change keyboard shortcuts.", "config": "Save or replace the whole setup.", "update": "Look for a newer Tabtop and install it.",
        "ai": "Connect AI apps, and see or undo what they changed.",
    ]

    static func topics(_ commands: [Command] = Commands.all) -> [String] {
        commands.reduce(into: []) { if $0.last != $1.path[0], !$0.contains($1.path[0]) { $0.append($1.path[0]) } }
    }

    private static func table(_ rows: [(String, String)]) -> String {
        let width = (rows.map(\.0.count).max() ?? 0) + 2
        return rows.map { "  " + $0.0.padding(toLength: width, withPad: " ", startingAt: 0) + $0.1 }.joined(separator: "\n")
    }

    static let exitCodes = "0 done, 1 something failed, 2 bad command or no such thing, 3 Tabtop is not running, 4 refused"

    public static func text(_ path: [String]) -> String {
        if let command = Commands.all.first(where: { $0.path == path }) {
            let details = command.parameters.map { ($0.style == .argument ? $0.name : "--" + $0.name, $0.help) } + (command.printsJSON ? [("--json", "Print JSON.")] : [])
            return "\(command.summary)\n\nUsage: \(command.usage)\(command.printsJSON ? " [--json]" : "")" + (details.isEmpty ? "" : "\n\n\(table(details))")
        }
        let inside = Commands.all.filter { $0.path.count > 1 && $0.path[0] == path.first }
        if !inside.isEmpty {
            return "\(topicSummaries[path[0]] ?? "")\n\nUsage: tabtop \(path[0]) <command>\n\n\(table(inside.map { ($0.path[1], $0.summary) }))"
                + "\n\nMore: tabtop \(path[0]) <command> --help"
        }
        let rows = topics().map { topic in (topic, topicSummaries[topic] ?? Commands.all.first { $0.path == [topic] }?.summary ?? "") }
        return "Control Tabtop, a tile manager for Mac, from the command line.\n\nUsage: tabtop <command> [--json]\n\n\(table(rows))\n\nMore: tabtop <command> --help\nExit codes: \(exitCodes)."
    }

    public static var markdown: String {
        var lines: [String] = []
        for topic in topics() {
            let commands = Commands.all.filter { $0.path[0] == topic }
            if commands[0].path.count > 1 { lines += ["### tabtop \(topic)", "", topicSummaries[topic] ?? "", ""] } else if topic == "status" { lines += ["### Other commands", ""] }
            for command in commands {
                lines.append("- `\(command.usage)`: \(command.summary)")
            }
            if commands[0].path.count > 1 { lines.append("") }
        }
        lines += ["", "### MCP tools", "", "What AI apps can use. Several take an `operation`.", ""]
        for tool in AITools.all {
            let operations = tool.input["properties"]?["operation"]?["enum"]?.array?.compactMap(\.string) ?? []
            lines.append("- `\(tool.name)`: \(tool.title)." + (operations.isEmpty ? "" : " Operations: \(operations.map { "`\($0)`" }.joined(separator: ", ")).") + " Same as \(tool.commands.map { "`tabtop \($0)`" }.joined(separator: ", ")).")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static var zsh: String {
        func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        func described(_ name: String, _ help: String) -> String { quoted(name.replacingOccurrences(of: ":", with: "\\:") + ":" + help) }
        let top = topics().map { topic in described(topic, topicSummaries[topic] ?? Commands.all.first { $0.path == [topic] }!.summary) }
        var lines = ["#compdef tabtop", "", "_tabtop() {", "  local -a choices", "  if (( CURRENT == 2 )); then", "    choices=(\(top.joined(separator: " ")))",
                     "    _describe 'command' choices", "    return", "  fi", "  if (( CURRENT == 3 )); then", "    case $words[2] in"]
        for topic in topics() where Commands.all.contains(where: { $0.path[0] == topic && $0.path.count > 1 }) {
            let inside = Commands.all.filter { $0.path[0] == topic }.map { described($0.path[1], $0.summary) }
            lines.append("      \(topic)) choices=(\(inside.joined(separator: " "))); _describe 'command' choices; return ;;")
        }
        lines += ["    esac", "  fi", "  case \"$words[2] $words[3]\" in"]
        for command in Commands.all {
            let options = command.parameters.filter { $0.style != .argument }.map { described("--" + $0.name, $0.help) } + (command.printsJSON ? [described("--json", "Print JSON.")] : [])
            let values = command.parameters.filter { $0.style == .argument }.flatMap(\.choices).map(quoted)
            let pattern = command.path.count > 1 ? "\"\(command.name)\"" : "\"\(command.name) \"*"
            lines.append("    \(pattern)) choices=(\(options.joined(separator: " "))); _describe 'option' choices"
                         + (values.isEmpty ? "" : "; compadd -- \(values.joined(separator: " "))") + " ;;")
        }
        lines += ["  esac", "}", "", "if [ \"$funcstack[1]\" = \"_tabtop\" ]; then", "  _tabtop \"$@\"", "else", "  compdef _tabtop tabtop", "fi"]
        return lines.joined(separator: "\n") + "\n"
    }

    public static func table(_ result: JSONValue, columns: [String]) -> String {
        let isList: Bool
        let rows: [JSONValue]
        if case .array(let found) = result { (rows, isList) = (found, true) } else { (rows, isList) = ([result], false) }
        guard !rows.isEmpty else { return "None." }
        if !isList, columns.isEmpty {
            guard case .object(let fields) = result else { return result.plain }
            return table(fields.sorted { $0.key < $1.key }.map { (title($0.key), $0.value.plain) })
        }
        if !isList { return table(columns.map { (title($0), result[$0]?.plain ?? "") }) }
        let shown = columns.filter { column in rows.contains { !($0[column]?.plain ?? "").isEmpty } }
        let cells = [shown.map { title($0).uppercased() }] + rows.map { row in shown.map { (row[$0]?.plain ?? "").replacingOccurrences(of: "\n", with: " ") } }
        let widths = shown.indices.map { column in cells.map { $0[column].count }.max()! }
        return cells.map { row in
            row.enumerated().map { $0.offset == row.count - 1 ? $0.element : $0.element + String(repeating: " ", count: widths[$0.offset] - $0.element.count) }
                .joined(separator: "  ")
        }.joined(separator: "\n")
    }

    private static func title(_ key: String) -> String {
        let key = key.hasPrefix("is") || key.hasPrefix("has") ? String(key.drop { $0.isLowercase }) : key
        return key.reduce("") { $0 + ($1.isUppercase && !$0.isEmpty ? " " : "") + $1.lowercased() }
    }
}

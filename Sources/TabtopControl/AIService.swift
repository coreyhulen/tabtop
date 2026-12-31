// SPDX-License-Identifier: MIT

import Foundation
import TileCore

enum AIText {
    static let longest = 200

    static func clean(_ text: String, longest: Int = longest) -> String {
        let kept = text.unicodeScalars.filter {
            switch $0.properties.generalCategory {
            case .control, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator: return false
            case .format: return $0.value == 0x200D
            default: return true
            }
        }
        let clean = String(String.UnicodeScalarView(kept))
        return clean.count > longest ? clean.prefix(longest - 1) + "…" : clean
    }

    static func clean(_ value: JSONValue, longest: Int = longest) -> JSONValue {
        switch value {
        case .string(let text): return .string(clean(text, longest: longest))
        case .array(let values): return .array(values.map { clean($0, longest: longest) })
        case .object(let fields): return .object(Dictionary(fields.map { (clean($0.key), clean($0.value, longest: $0.key == "pages" ? Command.longestText : longest)) }) { $1 })
        default: return value
        }
    }
}

struct AIState {
    enum Part: String, CaseIterable { case rules, settings, shortcuts, changes }

    let call: Call

    private func trimmed(_ fields: [String: JSONValue]) -> JSONValue { .object(fields.filter { $0.value != .null && $0.value != false }) }

    private func pick(_ names: [String], from value: JSONValue) -> [String: JSONValue] { (value.fields ?? [:]).filter { names.contains($0.key) } }

    func json(_ parts: Set<Part>) -> JSONValue {
        let desk = call.desk
        let titles = call.workspaces.settings.sharesTitlesWithAI ? call.host.titles(of: desk.records.keys.sorted()) : [:]
        func windows(in tab: TabID) -> JSONValue {
            let slots = call.workspaces.layout(of: tab).slots.flatMap { $0 }
            let ids = call.workspaces.windows(in: tab).filter { desk.records[$0] != nil }
            let ordered = slots.filter(ids.contains) + ids.filter { !slots.contains($0) }
            return .array(ordered.map { id in
                var fields = pick(["id", "appName", "state", "place", "hasFocus"], from: call.json(window: id))
                fields["app"] = fields.removeValue(forKey: "appName")
                if let title = titles[id] { fields["title"] = .string(title) }
                return trimmed(fields)
            })
        }
        func tab(_ id: TabID) -> JSONValue {
            var fields = pick(["id", "number", "name", "icon", "groupName", "isShown"], from: call.json(id))
            fields["group"] = fields.removeValue(forKey: "groupName")
            fields.merge(pick(["layout", "gap", "newWindows", "widths", "heights"], from: call.json(layoutOf: id))) { $1 }
            fields["windows"] = windows(in: id)
            return trimmed(fields)
        }
        var state: [String: JSONValue] = [
            "displays": .array(call.workspaces.strips.enumerated().map { index, strip in
                let area = desk.tabArea(of: strip.activeID)?.size ?? .zero
                var fields: [String: JSONValue] = [
                    "number": JSONValue(index + 1), "id": .string(strip.display), "name": .string(call.host.displayName(strip.display)),
                    "tabArea": ["width": JSONValue(Int(area.width)), "height": JSONValue(Int(area.height))],
                    "showsDesktop": .bool(call.workspaces.desktops.contains(strip.display)), "tabs": .array(strip.tabs.map { tab($0.id) }),
                ]
                if let other = call.workspaces.other(on: strip.display), call.workspaces.showsOther(on: strip.display) { fields["other"] = ["id": "other", "windows": windows(in: other.id)] }
                return trimmed(fields)
            }),
            "groups": .array(call.groups.map { trimmed(pick(["id", "name", "icon", "isShown", "tabs"], from: call.json(group: $0.id))) }),
        ]
        if parts.contains(.rules) { state["rules"] = .array((call.rules.array ?? []).map { rule in
            var fields = rule.fields ?? [:]
            fields["staysPut"] = .bool(fields.removeValue(forKey: "switches") == false)
            if !call.workspaces.settings.sharesTitlesWithAI, let pages = fields.removeValue(forKey: "pages") { fields["hasPages"] = .bool(pages != .null) }
            return trimmed(fields)
        }) }
        if parts.contains(.settings) { state["settings"] = .object(Dictionary(uniqueKeysWithValues: Call.settingNames.map { ($0, .string(call.setting($0).value)) })) }
        if parts.contains(.settings) { state["tabtop"] = trimmed(["version": .string(call.host.version), "commit": .string(call.host.commit), "author": .string(About.author), "license": .string(About.license), "problems": .array(call.host.problems.map(JSONValue.string))]) }
        if parts.contains(.shortcuts) { state["shortcuts"] = call.shortcuts }
        if parts.contains(.changes) { state["recentAIChanges"] = call.host.aiChanges.json }
        return AIText.clean(.object(state))
    }
}

struct AIService {
    let host: ControlHost

    private static let onlyChangesTheView: Set<Action.Kind> = [.selectTab, .focusWindow, .focusSide, .showDesktop, .openApp, .openChosenApps, .openSettings, .closeSettings, .openLayoutEditor, .closeLayoutEditor, .undoLayoutEdit, .openLink, .installCommand, .checkForUpdates, .installUpdate, .undoImport, .quit]

    func run(_ call: ToolCall) throws -> JSONValue {
        guard host.desk.workspaces.settings.allowsAI else {
            throw ControlError.refused("Tabtop is not taking changes or questions from AI apps. The person can turn this on in Tabtop under Settings > AI.")
        }
        guard let tool = AITools.all.first(where: { $0.name == call.name }) else { throw ControlError.usage("There is no tool “\(AIText.clean(call.name))”.") }
        if tool.name == "change_settings", let retired = call.input["name"]?.string.flatMap({ Call.retiredSettings[$0] }) {
            return answer(retired.note, tool, changed: false, host)
        }
        do {
            try Schema.check(call.input, against: tool.input)
            return try carryOut(tool, call)
        } catch let error as ControlError {
            throw tool.isReadOnly ? error : ControlError.from(code: error.code, message: hint(error))
        } catch let error as ActionError { throw ControlError.refused("Nothing was changed. " + error.message) }
    }

    private func hint(_ error: ControlError) -> String {
        let message = error.message.replacingOccurrences(of: "Nothing was changed. ", with: "").replacingOccurrences(of: " Nothing was changed.", with: "")
        let next: String
        switch error {
        case .notFound: next = " Call get_state to see what is there."
        case .ambiguous: next = " Use an id from get_state."
        default: next = message.contains("\n") ? " Use an id from get_state." : ""
        }
        return "Nothing was changed. " + message + next
    }

    private func carryOut(_ tool: AITool, _ call: ToolCall) throws -> JSONValue {
        switch tool.name {
        case "get_state":
            let asked = call.input["include"]?.array.map { Set($0.compactMap(\.string).compactMap(AIState.Part.init)) }
            return AIState(call: Call(host: host, arguments: [:])).json(asked ?? tool.shows)
        case "export_setup":
            return AIText.clean(try JSONDecoder().decode(JSONValue.self, from: Data(host.desk.config.encoded().utf8)), longest: Command.longestText)
        case "undo":
            let steps = Int(call.input["steps"]?.number ?? 1)
            let force = call.input["force"]?.bool == true
            if force { try ToolRun(input: call.input, draft: DraftHost(host)).needPermission(for: "what the person did since") }
            _ = try host.perform(.undoAI(steps: steps, force: force), asksForFocus: false)
            return answer("Undid \(steps == 1 ? "the last change" : "\(steps) changes").", tool, changed: true, host)
        case "look_up": return ["found": AIText.clean(try AITools.look(up: call.input, on: host), longest: 8000)]
        default: break
        }
        let before = host.desk
        let login = host.opensAtLogin == "on"
        let draft = DraftHost(host)
        var message = AIText.clean(lines: try tool.run(ToolRun(input: call.input, draft: draft)))
        if call.input["dry_run"]?.bool == true { return answer("This would work. Nothing was changed. New tabs get other ids when you do it." + (tool.name == "import_setup" ? "\n" + message : ""), tool, changed: false, draft) }
        let notes = try draft.finish()
        if !notes.isEmpty { message = AIText.clean(notes.joined(separator: " ")) }
        if draft.actions.contains(where: { !Self.onlyChangesTheView.contains($0.kind) }) {
            let reversals = draft.actions.compactMap { action -> Action? in
                switch action {
                case .openAtLogin: return .openAtLogin(login)
                case .change(.sharesTitlesWithAI): return .change(.sharesTitlesWithAI(before.workspaces.settings.sharesTitlesWithAI))
                default: return nil
                }
            }
            host.aiChanges.record(client: AIText.clean(call.client, longest: 60), summary: message, before: before, after: host.desk, reversals: reversals)
        }
        return answer(message, tool, changed: true, host)
    }

    private func answer(_ message: String, _ tool: AITool, changed: Bool, _ host: ControlHost) -> JSONValue {
        ["message": .string(message), "changed": .bool(changed), "state": AIState(call: Call(host: host, arguments: [:])).json(tool.shows)]
    }
}

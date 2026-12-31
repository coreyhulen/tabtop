// SPDX-License-Identifier: MIT

import Foundation
import TileCore

public struct SetupSummary: Equatable {
    public struct Change: Equatable, Identifiable {
        public let what: String
        public let added: [String]
        public let changed: [String]
        public let removed: [String]
        public var id: String { what }
        public var isEmpty: Bool { added.isEmpty && changed.isEmpty && removed.isEmpty }
    }

    public let changes: [Change]
    public let warnings: [String]

    public init(changes: [Change], warnings: [String]) {
        self.changes = changes
        self.warnings = warnings
    }

    public static func listed(_ names: [String], most: Int = 8) -> String {
        names.prefix(most).joined(separator: ", ") + (names.count > most ? " and \(names.count - most) more" : "")
    }

    var json: JSONValue {
        func names(_ all: [String]) -> JSONValue { .array(all.map(JSONValue.string)) }
        return ["changes": .array(changes.map { ["what": .string($0.what), "added": names($0.added), "changed": names($0.changed), "removed": names($0.removed)] }),
                "warnings": names(warnings)]
    }

    public var text: String {
        let lines = changes.flatMap { change in
            [("added", change.added), ("changed", change.changed), ("removed", change.removed)].filter { !$1.isEmpty }.map { word, names in
                "\(change.what), \(names.count) \(word): \(Self.listed(names))."
            }
        }
        return ((lines.isEmpty ? ["This is the setup you already have."] : lines) + warnings).joined(separator: "\n")
    }
}

public struct SetupFile {
    public let config: Config
    public let summary: SetupSummary

    private static let switchNames = ["allowsAI", "sharesTitlesWithAI", "letsAIChangeProtected"] + SettingChange.Kind.aiOnly.map(\.word)

    public init(_ text: String, for host: ControlHost) throws {
        do {
            config = try Config.decode(text)
            for icon in config.icons where !host.iconExists(icon) { throw ActionError.refused("Nothing was changed. “\(icon)” is not an icon.") }
            let after = DraftHost(host)
            _ = try after.perform(.applyConfig(config), asksForFocus: false)
            let (old, new) = (host.desk.workspaces.settings.shortcuts, after.desk.workspaces.settings.shortcuts)
            for shortcut in ShortcutAction.allCases.compactMap({ new[$0] }) where !old.all.contains(where: { $0.shortcut == shortcut }) {
                if let problem = host.problem(with: shortcut) { throw ActionError.refused("Nothing was changed. " + problem.explained(shortcut)) }
            }
            summary = SetupSummary(changes: Self.changes(from: host, to: after), warnings: Self.warnings(config, text, host))
        } catch let error as ActionError { throw ControlError.refused(error.message) }
    }

    private static func compare<Item: Equatable>(_ what: String, _ old: [String: Item], _ new: [String: Item], _ order: [String], name: (String, Bool) -> String) -> SetupSummary.Change {
        let keys = order.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return .init(what: what, added: keys.filter { old[$0] == nil && new[$0] != nil }.map { name($0, true) },
                     changed: keys.filter { old[$0] != nil && new[$0] != nil && old[$0] != new[$0] }.map { name($0, true) },
                     removed: keys.filter { old[$0] != nil && new[$0] == nil }.map { name($0, false) })
    }

    private struct PlacedTab: Equatable {
        let tab: Config.Tab
        let display: String
    }

    private static func changes(from before: ControlHost, to after: ControlHost) -> [SetupSummary.Change] {
        let (old, new) = (before.desk.config, after.desk.config)
        let (was, will) = (Call(host: before, arguments: [:]), Call(host: after, arguments: [:]))
        func tabs(_ config: Config) -> [(String, PlacedTab)] { (config.displays ?? []).flatMap { display in display.tabs.map { ($0.id, PlacedTab(tab: $0, display: display.id)) } } }
        func table<Item>(_ pairs: [(String, Item)]) -> [String: Item] { Dictionary(pairs) { $1 } }
        func rules(_ config: Config) -> [(String, Config.Rule)] {
            (config.rules ?? []).map { rule in
                let which = rule.window.map { ", window \($0)" } ?? rule.titleContains.map { ", title contains “\($0)”" } ?? ""
                return (after.appName(rule.app) + which, rule)
            }
        }
        func groups(_ config: Config) -> [(String, Config.Group)] { (config.groups ?? []).map { ($0.id, $0) } }
        func settings(_ call: Call) -> [(String, String)] { SettingChange.Kind.allCases.map { ($0.title, call.setting($0.word).value) } }
        func shortcuts(_ config: Config) -> [(String, String)] { ShortcutAction.allCases.map { ($0.title, config.shortcuts?[$0.id] ?? "none") }.filter { $0.1 != "none" } }
        func groupName(_ id: String, _ isNew: Bool) -> String { ((isNew ? new : old).groups?.first { $0.id == id }?.name) ?? "Unnamed" }
        func named(_ key: String, _ isNew: Bool) -> String { key }
        let (oldTabs, newTabs) = (tabs(old), tabs(new))
        let kept = Set(oldTabs.map(\.0)).intersection(newTabs.map(\.0))
        let all = [
            compare("Tabs", table(oldTabs), table(newTabs), (oldTabs + newTabs).map(\.0)) { id, isNew in
                let name = UUID(uuidString: id).map { (isNew ? will : was).name(of: $0) } ?? ""
                return name.isEmpty ? Tab.defaultName : name
            },
            compare("Groups", table(groups(old)), table(groups(new)), (groups(old) + groups(new)).map(\.0), name: groupName),
            compare("App rules", table(rules(old)), table(rules(new)), (rules(old) + rules(new)).map(\.0), name: named),
            SetupSummary.Change(what: "Apps that do not switch to their tab", added: Set(new.staysPut ?? []).subtracting(old.staysPut ?? []).sorted().map(after.appName), changed: [],
                                removed: Set(old.staysPut ?? []).subtracting(new.staysPut ?? []).sorted().map(after.appName)),
            SetupSummary.Change(what: "Apps that open after a restart", added: Set(new.openAfterRestart ?? []).subtracting(old.openAfterRestart ?? []).sorted().map(after.appName), changed: [],
                                removed: Set(old.openAfterRestart ?? []).subtracting(new.openAfterRestart ?? []).sorted().map(after.appName)),
            compare("Shortcuts", table(shortcuts(old)), table(shortcuts(new)), ShortcutAction.allCases.map(\.title), name: named),
            compare("Settings", table(settings(was)), table(settings(will)), SettingChange.Kind.allCases.map(\.title), name: named),
        ]
        let isReordered = oldTabs.map(\.0).filter(kept.contains) != newTabs.map(\.0).filter(kept.contains)
        return all.filter { !$0.isEmpty } + (isReordered ? [SetupSummary.Change(what: "Order of tabs", added: [], changed: ["the tabs you keep"], removed: [])] : [])
    }

    private static func warnings(_ config: Config, _ text: String, _ host: ControlHost) -> [String] {
        var found: [String] = []
        let apps = Set((config.rules ?? []).map(\.app) + (config.staysPut ?? []) + (config.openAfterRestart ?? []))
        let missing = apps.filter { !host.isInstalled($0) }.map(host.appName).sorted()
        if !missing.isEmpty { found.append("Not installed on this Mac: \(SetupSummary.listed(missing)). Their rules wait until you install them.") }
        let strips = host.desk.workspaces.strips
        let away = (config.displays ?? []).filter { display in !strips.contains { $0.display == display.id } }
        if !away.isEmpty, let first = strips.first {
            found.append("\(away.count == 1 ? "One display in the file is" : "\(away.count) displays in the file are") not connected. The tabs go to \(host.displayName(first.display)).")
        }
        let raw = (try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)))
        let places = [raw, raw?["settings"]]
        if places.contains(where: { place in switchNames.contains { place?[$0] == true || place?[$0] == "on" } }) {
            found.append("The file turns on access for AI apps. That part is ignored. Only you can turn it on, in Settings > AI.")
        }
        return found
    }
}

public struct Backups {
    static let kept = 5
    private static let prefix = "Before Import "
    let folder: URL

    public init(folder: URL) { self.folder = folder.appendingPathComponent("Backups") }

    var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(Self.prefix) && $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func save(_ config: Config, at date: Date = Date()) throws {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss.SSS"
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try Data(config.encoded().utf8).write(to: folder.appendingPathComponent("\(Self.prefix)\(format.string(from: date)).json"), options: .atomic)
        for old in files.dropLast(Self.kept) { try? FileManager.default.removeItem(at: old) }
    }
}

public final class Imports {
    private let backups: Backups
    private var last: (before: Desk, after: Desk)?
    public var onChange: () -> Void = {}

    public init(backups: Backups) { self.backups = backups }

    public var canUndo: Bool { last != nil }

    public func watching<Result>(_ actions: [Action], on host: ControlHost, _ change: () throws -> Result) throws -> Result {
        guard actions.contains(where: { $0.kind == .applyConfig }) else { return try change() }
        let before = host.desk
        do { try backups.save(before.config) } catch {
            throw ControlError.refused("Nothing was changed, because a backup of the setup you have could not be saved: \(error.localizedDescription)")
        }
        let result = try change()
        last = (before, host.desk)
        onChange()
        return result
    }

    public func undo(on host: ControlHost, force: Bool) throws {
        guard let last else { throw ControlError.refused("There is no import to undo since Tabtop started. Older setups are in Backups in Tabtop's folder.") }
        guard force || last.after.hasSameSetup(as: host.desk) else {
            throw ControlError.refused("Something else changed since the import, so undoing would lose that too. Nothing was undone.")
        }
        var desk = host.desk
        desk.putBack(last.before, changedTo: last.after)
        try host.adopt(desk, after: [], asksForFocus: false)
        self.last = nil
        onChange()
    }
}

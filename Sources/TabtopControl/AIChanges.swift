// SPDX-License-Identifier: MIT

import Foundation
import TileCore

public struct ToolCall: Codable, Equatable {
    public var name: String
    public var input: JSONValue
    public var client: String

    public init(name: String, input: JSONValue, client: String) {
        self.name = name
        self.input = input
        self.client = client
    }
}

public final class AIChanges {
    public struct Change: Identifiable {
        public let id: Int
        public let date: Date
        public let client: String
        public let summary: String
        let before: Desk
        let after: Desk
        let reversals: [Action]
    }

    static let limit = 20
    public private(set) var all: [Change] = []
    public var onChange: () -> Void = {}
    private var next = 1

    public init() {}

    func record(client: String, summary: String, before: Desk, after: Desk, reversals: [Action]) {
        all.append(Change(id: next, date: Date(), client: client, summary: summary, before: before, after: after, reversals: reversals))
        next += 1
        if all.count > Self.limit { all.removeFirst() }
        onChange()
    }

    @discardableResult
    public func undo(_ steps: Int, on host: ControlHost, force: Bool = false) throws -> Int {
        guard steps > 0, steps <= all.count else {
            throw ControlError.refused(all.isEmpty ? "There is no change by an AI app to undo." : "Only \(all.count) \(all.count == 1 ? "change" : "changes") can be undone.")
        }
        let chosen = Array(all.suffix(steps))
        if !force {
            for (index, change) in chosen.enumerated() {
                let following = index + 1 < chosen.count ? chosen[index + 1].before : host.desk
                guard change.after.hasSameSetup(as: following) else {
                    throw ControlError.refused("Something else changed since then, so undoing would lose that too. Nothing was undone.")
                }
            }
        }
        var desk = host.desk
        for change in chosen.reversed() { desk.putBack(change.before, changedTo: change.after) }
        try host.adopt(desk, after: [], asksForFocus: false)
        for action in chosen.reversed().flatMap(\.reversals) { _ = try? host.perform(action, asksForFocus: false) }
        all.removeLast(steps)
        onChange()
        return steps
    }

    var json: JSONValue {
        .array(all.reversed().enumerated().map { index, change in
            ["steps": JSONValue(index + 1), "app": .string(change.client), "change": .string(change.summary),
             "minutesAgo": JSONValue(max(Int(-change.date.timeIntervalSinceNow / 60), 0))]
        })
    }
}

final class DraftHost: ControlHost {
    let base: ControlHost
    private(set) var desk: Desk
    private(set) var actions: [Action] = []
    private(set) var outside: [Action] = []
    private(set) var asksForFocus = false

    init(_ base: ControlHost) {
        self.base = base
        desk = base.desk
    }

    func perform(_ action: Action, asksForFocus: Bool) throws -> ActionResult {
        var result = ActionResult()
        switch action {
        case .openAtLogin, .openApp, .openChosenApps, .openSettings, .closeSettings, .openLayoutEditor, .closeLayoutEditor, .undoLayoutEdit, .openLink, .installCommand, .checkForUpdates, .installUpdate, .undoAI, .undoImport, .quit: outside.append(action)
        default:
            result = try desk.perform(action)
            desk.arrange()
        }
        actions.append(action)
        self.asksForFocus = self.asksForFocus || asksForFocus
        return result
    }

    func adopt(_ desk: Desk, after actions: [Action], asksForFocus: Bool) { self.desk = desk }

    func finish() throws -> [String] {
        let notes = try outside.compactMap { try base.perform($0, asksForFocus: asksForFocus).note }
        if actions.count > outside.count { try base.adopt(desk, after: actions, asksForFocus: asksForFocus) }
        return notes
    }

    var aiChanges: AIChanges { base.aiChanges }
    var aiConnections: AIConnections { base.aiConnections }
    var command: String { base.command }
    var problems: [String] { base.problems }
    func isInstalled(_ bundleID: String) -> Bool { base.isInstalled(bundleID) }
    func installedApps() -> [AppNames.App] { base.installedApps() }
    func icons(matching text: String) -> [String] { base.icons(matching: text) }
    func appName(_ bundleID: String) -> String { base.appName(bundleID) }
    func findApps(named name: String) -> [String] { base.findApps(named: name) }
    func displayName(_ id: DisplayID) -> String { base.displayName(id) }
    func iconExists(_ icon: String) -> Bool { base.iconExists(icon) }
    func titles(of windows: [WindowID]) -> [WindowID: String] { base.titles(of: windows) }
    func problem(with shortcut: Shortcut) -> Shortcuts.Problem? { base.problem(with: shortcut) }
    var opensAtLogin: String { base.opensAtLogin }
    var version: String { base.version }
    var commit: String { base.commit }
    var updateStatus: UpdateStatus { base.updateStatus }
}

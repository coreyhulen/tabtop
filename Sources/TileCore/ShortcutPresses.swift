// SPDX-License-Identifier: MIT

public struct ShortcutPresses {
    private var held: (group: GroupID, modifierChanges: Int)?

    public init() {}

    public mutating func action(for shortcut: ShortcutAction, modifierChanges: Int, on desk: Desk) -> Action? {
        guard case .goTo = shortcut, let display = desk.workspaces.focusedStrip?.display else { return desk.action(for: shortcut) }
        let canBeHeld = desk.workspaces.settings.shortcuts[shortcut]?.modifiers.isEmpty == false
        let groups = desk.workspaces.groups(on: display).map(\.id)
        let group = held.flatMap { canBeHeld && $0.modifierChanges == modifierChanges && groups.contains($0.group) ? $0.group : nil }
        let action = desk.action(for: shortcut, inside: group)
        if group == nil {
            held = nil
            if canBeHeld, case .selectTab(let tab) = action, let entered = desk.workspaces.group(of: tab)?.id { held = (entered, modifierChanges) }
        }
        return action
    }
}

public struct ModifierTimeline {
    public let changes: Int
    public let lastChange: Double

    public init(changes: Int, lastChange: Double) {
        self.changes = changes
        self.lastChange = lastChange
    }

    public func changes(before press: Double) -> Int { lastChange > press ? changes - 1 : changes }
}

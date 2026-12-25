// SPDX-License-Identifier: MIT

public struct ShortcutPresses {
    private var held: (section: TabSection, modifierChanges: Int)?

    public init() {}

    public mutating func action(for shortcut: ShortcutAction, modifierChanges: Int, on desk: Desk) -> Action? {
        guard case .goTo = shortcut, let display = desk.workspaces.focusedStrip?.display else { return desk.action(for: shortcut) }
        let canBeHeld = desk.workspaces.settings.shortcuts[shortcut]?.modifiers.isEmpty == false
        let sections = desk.workspaces.hasGroups(on: display) ? desk.workspaces.sections(on: display) : []
        let section = held.flatMap { canBeHeld && $0.modifierChanges == modifierChanges && sections.contains($0.section) ? $0.section : nil }
        let action = desk.action(for: shortcut, inside: section)
        if section == nil {
            held = nil
            if canBeHeld, !sections.isEmpty, case .selectTab(let tab) = action { held = (desk.workspaces.section(of: tab), modifierChanges) }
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

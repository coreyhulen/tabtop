// SPDX-License-Identifier: MIT

extension Desk {
    public func shortcuts(for click: Action, refused: [Shortcut] = []) -> [Shortcut] {
        guard case .selectTab(let tab) = click, workspaces.settings.flashesShortcuts, let strip = workspaces.focusedStrip,
              strip.activeID != tab || workspaces.desktops.contains(strip.display) else { return [] }

        func working(_ action: ShortcutAction) -> Shortcut? {
            workspaces.settings.shortcuts[action].flatMap { refused.contains($0) ? nil : $0 }
        }
        func shortcut(where goesToTab: (Int) -> Bool) -> Shortcut? {
            ShortcutAction.numbers.lazy.filter(goesToTab).compactMap { working(.goTo($0)) }.first
        }

        if let direct = shortcut(where: { workspaces.tab(numbered: $0) == tab }) { return [direct] }
        if let group = workspaces.group(of: tab)?.id, let first = workspaces.members(of: group).first,
           let enter = shortcut(where: { workspaces.tab(numbered: $0) == first }),
           let inside = shortcut(where: { workspaces.tab($0, in: group) == tab }),
           !enter.modifiers.isEmpty, enter.modifiers == inside.modifiers { return [enter, inside] }
        return workspaces.lastTab == tab ? [working(.last)].compactMap { $0 } : []
    }
}

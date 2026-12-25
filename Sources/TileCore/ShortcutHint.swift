// SPDX-License-Identifier: MIT

extension Desk {
    public func shortcut(for click: Action, refused: [Shortcut] = []) -> Shortcut? {
        guard case .selectTab(let tab) = click, workspaces.settings.flashesShortcuts, let strip = workspaces.focusedStrip,
              strip.activeID != tab || workspaces.desktops.contains(strip.display) else { return nil }

        func working(_ action: ShortcutAction) -> Shortcut? {
            workspaces.settings.shortcuts[action].flatMap { refused.contains($0) ? nil : $0 }
        }
        let number = ShortcutAction.numbers.lazy.filter { workspaces.tab(numbered: $0) == tab }.compactMap { working(.goTo($0)) }.first
        return number ?? (workspaces.lastTab == tab ? working(.last) : nil)
    }
}

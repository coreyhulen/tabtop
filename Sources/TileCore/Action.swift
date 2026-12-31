// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public enum SettingChange: Equatable {
    case switchesToOpenedApps(Bool), flashesShortcuts(Bool), checksForUpdates(Bool), includesPrereleases(Bool), hidesNamesFromViewers(Bool), defaultLayout(LayoutKind), defaultGap(CGFloat)
    case allowsAI(Bool), sharesTitlesWithAI(Bool), letsAIChangeProtected(Bool)

    public enum Kind: String, CaseIterable {
        case switchesToOpenedApps, flashesShortcuts, checksForUpdates, includesPrereleases, hidesNamesFromViewers, defaultLayout, defaultGap, allowsAI, sharesTitlesWithAI, letsAIChangeProtected
    }

    public var kind: Kind {
        switch self {
        case .switchesToOpenedApps: return .switchesToOpenedApps
        case .flashesShortcuts: return .flashesShortcuts
        case .checksForUpdates: return .checksForUpdates
        case .includesPrereleases: return .includesPrereleases
        case .hidesNamesFromViewers: return .hidesNamesFromViewers
        case .defaultLayout: return .defaultLayout
        case .defaultGap: return .defaultGap
        case .allowsAI: return .allowsAI
        case .sharesTitlesWithAI: return .sharesTitlesWithAI
        case .letsAIChangeProtected: return .letsAIChangeProtected
        }
    }
}

public enum Action: Equatable {
    case newTab(on: DisplayID? = nil, after: TabID? = nil, copying: TabID? = nil, selects: Bool = true)
    case newTabInGroup(GroupID, selects: Bool = true), newTabInNewGroup(on: DisplayID? = nil, selects: Bool = true)
    case closeTab(TabID), closeOtherTabs(TabID), closeTabsToRight(TabID), reopenTab
    case selectTab(TabID)
    case renameTab(TabID, String), iconTab(TabID, String?)
    case placeTab(TabID, TabSpot), nudgeTab(TabID, by: Int), sendTab(TabID, to: DisplayID)
    case newGroup(TabID), joinGroup(TabID, GroupID), leaveGroup(TabID)
    case renameGroup(GroupID, String), iconGroup(GroupID, String?)
    case moveGroup(GroupID, to: Int), sendGroup(GroupID, to: DisplayID), ungroup(GroupID), closeGroup(GroupID)
    case focusWindow(WindowID), dropWindow(WindowID, DropTarget), floatWindow(WindowID, Bool), maximizeWindow(WindowID, Bool)
    case fillScreen(WindowID, Bool)
    case placeWindow(WindowID, CGRect), orderWindows(TabID, [[WindowID]])
    case focusSide(Side), swapSide(Side)
    case setLayout(TabID, LayoutKind), evenOut(TabID), setGap(TabID, CGFloat), tileNewWindows(TabID, Bool)
    case setColumns(TabID, [CGFloat]), setRows(TabID, column: Int, [CGFloat]), applyDefaults
    case assignApp(String, to: TabID), assignWindow(WindowID, to: TabID, number: Int? = nil), addWindowRule(String, to: TabID, number: Int? = nil), setRuleArea(AppRule, Int?), setPages(String, number: Int, [String])
    case addTitleRule(String, contains: String, to: TabID), moveRule(AppRule, to: TabID), unassignApp(String), removeRule(AppRule)
    case floatRule(AppRule, Bool), alwaysFloatWindow(WindowID, Bool), switchToApp(String, Bool), openAfterRestart(String, Bool)
    case showDesktop(DisplayID, Bool)
    case change(SettingChange), setShortcut(ShortcutAction, Shortcut), clearShortcut(ShortcutAction), resetShortcuts
    case applyConfig(Config)
    case openAtLogin(Bool), openApp(String), openChosenApps(only: [String]? = nil), openSettings(SettingsSection?), closeSettings, openLayoutEditor(TabID), closeLayoutEditor, undoLayoutEdit, openLink(AppLink), installCommand
    case checkForUpdates, installUpdate
    case undoAI(steps: Int, force: Bool), undoImport(force: Bool), quit

    public enum Kind: String, CaseIterable {
        case newTab, newTabInGroup, newTabInNewGroup, closeTab, closeOtherTabs, closeTabsToRight, reopenTab, selectTab
        case renameTab, iconTab, placeTab, nudgeTab, sendTab, newGroup, joinGroup, leaveGroup
        case renameGroup, iconGroup, moveGroup, sendGroup, ungroup, closeGroup
        case focusWindow, dropWindow, floatWindow, maximizeWindow, fillScreen, placeWindow, orderWindows, focusSide, swapSide
        case setLayout, evenOut, setGap, tileNewWindows, setColumns, setRows, applyDefaults
        case assignApp, assignWindow, addWindowRule, setRuleArea, setPages, addTitleRule, moveRule, unassignApp, removeRule
        case floatRule, alwaysFloatWindow, switchToApp, openAfterRestart, showDesktop
        case change, setShortcut, clearShortcut, resetShortcuts, applyConfig
        case openAtLogin, openApp, openChosenApps, openSettings, closeSettings, openLayoutEditor, closeLayoutEditor, undoLayoutEdit, openLink, installCommand, checkForUpdates, installUpdate, undoAI, undoImport, quit
    }

    public var kind: Kind {
        switch self {
        case .newTab: return .newTab
        case .newTabInGroup: return .newTabInGroup
        case .newTabInNewGroup: return .newTabInNewGroup
        case .closeTab: return .closeTab
        case .closeOtherTabs: return .closeOtherTabs
        case .closeTabsToRight: return .closeTabsToRight
        case .reopenTab: return .reopenTab
        case .selectTab: return .selectTab
        case .renameTab: return .renameTab
        case .iconTab: return .iconTab
        case .placeTab: return .placeTab
        case .nudgeTab: return .nudgeTab
        case .sendTab: return .sendTab
        case .newGroup: return .newGroup
        case .joinGroup: return .joinGroup
        case .leaveGroup: return .leaveGroup
        case .renameGroup: return .renameGroup
        case .iconGroup: return .iconGroup
        case .moveGroup: return .moveGroup
        case .sendGroup: return .sendGroup
        case .ungroup: return .ungroup
        case .closeGroup: return .closeGroup
        case .focusWindow: return .focusWindow
        case .dropWindow: return .dropWindow
        case .floatWindow: return .floatWindow
        case .maximizeWindow: return .maximizeWindow
        case .fillScreen: return .fillScreen
        case .placeWindow: return .placeWindow
        case .orderWindows: return .orderWindows
        case .focusSide: return .focusSide
        case .swapSide: return .swapSide
        case .setLayout: return .setLayout
        case .evenOut: return .evenOut
        case .setGap: return .setGap
        case .tileNewWindows: return .tileNewWindows
        case .setColumns: return .setColumns
        case .setRows: return .setRows
        case .applyDefaults: return .applyDefaults
        case .assignApp: return .assignApp
        case .assignWindow: return .assignWindow
        case .addWindowRule: return .addWindowRule
        case .setRuleArea: return .setRuleArea
        case .setPages: return .setPages
        case .addTitleRule: return .addTitleRule
        case .moveRule: return .moveRule
        case .unassignApp: return .unassignApp
        case .removeRule: return .removeRule
        case .floatRule: return .floatRule
        case .alwaysFloatWindow: return .alwaysFloatWindow
        case .switchToApp: return .switchToApp
        case .openAfterRestart: return .openAfterRestart
        case .showDesktop: return .showDesktop
        case .change: return .change
        case .setShortcut: return .setShortcut
        case .clearShortcut: return .clearShortcut
        case .resetShortcuts: return .resetShortcuts
        case .applyConfig: return .applyConfig
        case .openAtLogin: return .openAtLogin
        case .openApp: return .openApp
        case .openChosenApps: return .openChosenApps
        case .openSettings: return .openSettings
        case .closeSettings: return .closeSettings
        case .openLayoutEditor: return .openLayoutEditor
        case .closeLayoutEditor: return .closeLayoutEditor
        case .undoLayoutEdit: return .undoLayoutEdit
        case .openLink: return .openLink
        case .installCommand: return .installCommand
        case .checkForUpdates: return .checkForUpdates
        case .installUpdate: return .installUpdate
        case .undoAI: return .undoAI
        case .undoImport: return .undoImport
        case .quit: return .quit
        }
    }

    public var titleRuleApp: String? {
        switch self {
        case .addTitleRule(let bundleID, _, _), .moveRule(.title(let bundleID, _), _), .setRuleArea(.title(let bundleID, _), _): return bundleID
        default: return nil
        }
    }
}

public enum ActionError: Error, Equatable {
    case refused(String)
    case needsApp

    public var message: String {
        switch self {
        case .refused(let text): return text
        case .needsApp: return "Only the Tabtop app can do this."
        }
    }
}

public struct ActionResult: Equatable {
    public var tab: TabID?
    public var group: GroupID?
    public var note: String?
    public init(tab: TabID? = nil, group: GroupID? = nil, note: String? = nil) {
        self.tab = tab
        self.group = group
        self.note = note
    }
}

extension Desk {
    public func action(for shortcut: ShortcutAction) -> Action? {
        guard let strip = workspaces.focusedStrip, case let active = strip.activeID else { return nil }
        let window = focusedWindow
        switch shortcut {
        case .goTo(let number): return workspaces.tab(numbered: number).map { .selectTab($0) }
        case .last: return workspaces.lastTab.map { .selectTab($0) }
        case .next: return workspaces.tab(offsetFromActive: 1).map { .selectTab($0) }
        case .previous: return workspaces.tab(offsetFromActive: -1).map { .selectTab($0) }
        case .newTab: return action(forNewTabOn: strip.display)
        case .closeTab: return .closeTab(active)
        case .reopen: return .reopenTab
        case .moveRight: return .nudgeTab(active, by: 1)
        case .moveLeft: return .nudgeTab(active, by: -1)
        case .desktop: return .showDesktop(strip.display, !workspaces.desktops.contains(strip.display))
        case .maximize: return window.map { .maximizeWindow($0, !isMaximized($0)) }
        case .fillScreen: return window.map { .fillScreen($0, !isFilling($0)) }
        case .float: return window.map { .floatWindow($0, !isFloating($0)) }
        case .nextLayout: return .setLayout(active, workspaces.layout(of: active).kind.next)
        case .evenOut: return .evenOut(active)
        case .editLayout: return workspaces.isOther(active) ? nil : .openLayoutEditor(active)
        case .focus(let side): return .focusSide(side)
        case .swap(let side): return .swapSide(side)
        case .send(let position):
            guard let focused, let target = workspaces.tabAt(position: position) else { return nil }
            return .dropWindow(focused, .tab(target))
        }
    }

    public func action(forClickOn group: GroupID) -> Action? { workspaces.tab(1, in: group).map { .selectTab($0) } }

    public func action(forNewTabOn display: DisplayID) -> Action {
        workspaces.shownGroup(on: display).map { .newTabInGroup($0) } ?? .newTab(on: display)
    }

    public func action(forDropping tab: TabID, on target: TabDrag.Target) -> Action {
        switch target {
        case .spot(let spot): return .placeTab(tab, spot)
        case .join(let group): return .joinGroup(tab, group)
        }
    }

    @discardableResult
    public mutating func perform(_ action: Action) throws -> ActionResult {
        var copy = self
        let result = try copy.attempt(action)
        self = copy
        return result
    }

    private func need(_ condition: Bool, _ problem: String) throws {
        if !condition { throw ActionError.refused(problem) }
    }

    private func needTab(_ id: TabID) throws {
        try need(workspaces.tab(id) != nil, "That tab is no longer there.")
        try need(!workspaces.isOther(id), "Other is not a normal tab. Tabtop never changes or arranges it.")
    }

    private func needGroup(_ id: GroupID) throws { try need(workspaces.group(id) != nil, "That group is no longer there.") }
    private func needDisplay(_ id: DisplayID) throws { try need(workspaces.strip(on: id) != nil, "That display is not connected.") }

    private func needWindow(_ id: WindowID) throws { try need(records[id] != nil, "Tabtop does not manage that window.") }

    private func needNoDialog(_ id: WindowID) throws {
        try need(!isDialog(id), "That is a dialog. It stays in the tab of its app's window, so it takes no rules.")
    }

    private func needRule(_ rule: AppRule) throws {
        try need(workspaces.rules.contains { $0.rule == rule } || rule == .all(rule.bundleID), "There is no such rule.")
    }

    private mutating func attempt(_ action: Action) throws -> ActionResult {
        switch action {
        case .newTab(let display, let after, let source, let selects):
            if let display { try needDisplay(display) }
            if let after { try needTab(after) }
            if let source { try needTab(source) }
            return ActionResult(tab: workspaces.addTab(on: display, after: after, copying: source, selecting: selects))
        case .newTabInGroup(let group, let selects):
            try needGroup(group)
            return ActionResult(tab: workspaces.members(of: group).last.flatMap { workspaces.addTab(after: $0, selecting: selects) })
        case .newTabInNewGroup(let display, let selects):
            if let display { try needDisplay(display) }
            guard let tab = workspaces.addTab(on: display, selecting: selects) else { throw ActionError.refused("There is no display.") }
            return ActionResult(tab: tab, group: workspaces.addToNewGroup(tab))
        case .closeTab(let tab):
            try needTab(tab)
            try need(workspaces.close(tab), "A display's only tab cannot be closed.")
        case .closeOtherTabs(let tab):
            try needTab(tab)
            workspaces.closeOthers(keeping: tab)
        case .closeTabsToRight(let tab):
            try needTab(tab)
            workspaces.closeToRight(of: tab)
        case .reopenTab:
            guard let tab = workspaces.reopen() else { throw ActionError.refused("There is no closed tab to reopen.") }
            return ActionResult(tab: tab)
        case .selectTab(let tab):
            try need(workspaces.tab(tab) != nil, "That tab is no longer there.")
            try need(!workspaces.isOther(tab) || workspaces.strip(holding: tab).map { workspaces.showsOther(on: $0.display) } == true, "Other is empty.")
            workspaces.select(tab)
        case .renameTab(let tab, let name):
            try needTab(tab)
            workspaces.rename(tab, to: name)
        case .iconTab(let tab, let icon):
            try needTab(tab)
            workspaces.setIcon(icon, for: tab)
        case .placeTab(let tab, let spot):
            try needTab(tab)
            workspaces.place(tab, at: spot)
        case .nudgeTab(let tab, let offset):
            try needTab(tab)
            workspaces.nudge(tab, by: offset)
        case .sendTab(let tab, let display):
            try needTab(tab)
            try needDisplay(display)
            workspaces.moveTab(tab, toDisplay: display)
        case .newGroup(let tab):
            try needTab(tab)
            return ActionResult(tab: tab, group: workspaces.addToNewGroup(tab))
        case .joinGroup(let tab, let group):
            try needTab(tab)
            try needGroup(group)
            workspaces.add(tab, to: group)
        case .leaveGroup(let tab):
            try needTab(tab)
            try need(workspaces.group(of: tab) != nil, "That tab is not in a group.")
            workspaces.removeFromGroup(tab)
        case .renameGroup(let group, let name):
            try needGroup(group)
            workspaces.renameGroup(group, to: name)
        case .iconGroup(let group, let icon):
            try needGroup(group)
            workspaces.setGroupIcon(icon, for: group)
        case .moveGroup(let group, let index):
            try needGroup(group)
            workspaces.moveGroup(group, to: index)
        case .sendGroup(let group, let display):
            try needGroup(group)
            try needDisplay(display)
            workspaces.moveGroup(group, toDisplay: display)
        case .ungroup(let group):
            try needGroup(group)
            workspaces.ungroup(group)
        case .closeGroup(let group):
            try needGroup(group)
            workspaces.closeGroup(group)
        case .focusWindow(let window):
            try needWindow(window)
            bringToFront(window)
        case .dropWindow(let window, let target):
            try needWindow(window)
            if case .newTab(let display, _) = target { try needDisplay(display) }
            if case .dock(let tab, _) = target {
                try needTab(tab)
                try need(records[window]?.info.isResizable == true, "That window cannot be tiled.")
                try need(workspaces.layout(of: tab).kind != .free, "That tab uses the free layout, so nothing in it is tiled.")
            }
            if case .tab(let tab) = target {
                try need(workspaces.tab(tab) != nil, "That tab is no longer there.")
                if workspaces.windows[window] == tab { return ActionResult(tab: tab) }
            }
            try need(drop(window, on: target), "The window could not go there.")
            return ActionResult(tab: workspaces.windows[window])
        case .floatWindow(let window, let value):
            try needWindow(window)
            try need(canFloat(window), "That window cannot switch between floating and tiled. Windows with a fixed size always float, and nothing is tiled in the free layout or in Other.")
            setFloating(window, value, replacing: true)
        case .maximizeWindow(let window, let value):
            try needWindow(window)
            try need(setMaximized(window, value), "That window cannot be maximized.")
        case .fillScreen(let window, let value):
            try needWindow(window)
            try need(!value || records[window]?.info.isFullScreen != true, "That window is in macOS full screen. Leave that first.")
            try need(setFilling(window, value), "That window cannot fill the screen.")
        case .placeWindow(let window, let frame):
            try needWindow(window)
            try place(window, at: frame)
        case .orderWindows(let tab, let places):
            let windows = places.flatMap { $0 }
            try needTab(tab)
            let kind = workspaces.layout(of: tab).kind
            try need(!places.contains(where: \.isEmpty) || kind.keepsAreas && places.count <= kind.capacity, "Only the areas of a layout can stay empty, and even columns have none.")
            try need(!windows.isEmpty && Set(windows).count == windows.count, "Name each window once.")
            try need(workspaces.layout(of: tab).kind != .free, "That tab uses the free layout, so nothing in it is tiled.")
            for window in windows {
                try needWindow(window)
                try need(records[window]!.info.isResizable, "Window \(window) cannot be tiled. Windows with a fixed size always float.")
            }
            order(places, in: tab)
        case .focusSide(let side):
            try need(neighbor(on: side) != nil, "There is no window on that side.")
            focusNeighbor(on: side)
        case .swapSide(let side):
            let before = workspaces
            swapNeighbor(on: side)
            try need(workspaces != before, "There is no tiled window on that side to swap with.")
        case .setLayout(let tab, let kind):
            try needTab(tab)
            setLayout(kind, of: tab)
        case .evenOut(let tab):
            try needTab(tab)
            evenOut(tab)
        case .setGap(let tab, let gap):
            try needTab(tab)
            try need(Config.gaps.contains(gap), "Gaps go from 0 to \(Int(Config.gaps.upperBound)) points.")
            setGap(gap, of: tab)
        case .tileNewWindows(let tab, let value):
            try needTab(tab)
            setTilesNewWindows(value, of: tab)
        case .setColumns(let tab, let sizes):
            try needTab(tab)
            try setShares(sizes, column: nil, of: tab)
        case .setRows(let tab, let column, let sizes):
            try needTab(tab)
            try setShares(sizes, column: column, of: tab)
        case .applyDefaults: applyDefaultsToEveryTab()
        case .assignApp(let bundleID, let tab):
            try needTab(tab)
            assignApp(bundleID, to: tab)
        case .unassignApp(let bundleID):
            try need(workspaces.appRules[bundleID] != nil, "That app has no tab for all of its windows.")
            assignApp(bundleID, to: nil)
        case .assignWindow(let window, let tab, let number):
            try needWindow(window)
            try needNoDialog(window)
            try needTab(tab)
            try need(number.map(Config.windowNumbers.contains) ?? true, "Window numbers go from 1 to \(Config.windowNumbers.upperBound).")
            assignWindow(window, to: tab, number: number)
        case .addWindowRule(let bundleID, let tab, let number):
            try needTab(tab)
            guard let number else { addWindowRule(bundleID, to: tab); break }
            try need(Config.windowNumbers.contains(number), "Window numbers go from 1 to \(Config.windowNumbers.upperBound).")
            try need(!workspaces.slots(for: bundleID).contains { $0.number == number }, "There is already a rule for that window.")
            addWindowRule(bundleID, to: tab, number: number)
        case .setRuleArea(let rule, let area):
            try needRule(rule)
            try need(area.map((1...LayoutKind.mostAreas).contains) ?? true, "Areas go from 1 to \(LayoutKind.mostAreas).")
            switch rule {
            case .all: throw ActionError.refused("A rule for all windows of an app cannot choose an area. Use a window number or a title.")
            case .window(let bundleID, let number): setArea(area, ofWindow: number, of: bundleID)
            case .title(let bundleID, let text): setArea(area, ofTitleRule: text, for: bundleID)
            }
        case .setPages(let bundleID, let number, let typed):
            try need(bundleID == WebPages.app, "Only windows of Google Chrome can open web pages.")
            try need(workspaces.slots(for: bundleID).contains { $0.number == number }, "Choose a tab for that window number first. Tabtop opens the pages in it.")
            workspaces.setPages(try WebPages.checked(typed), ofSlot: number, of: bundleID)
        case .addTitleRule(let bundleID, let text, let tab):
            try needTab(tab)
            try need(!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "The title text is empty.")
            workspaces.addTitleRule(bundleID: bundleID, contains: text, tab: tab)
        case .moveRule(let rule, let tab):
            try needRule(rule)
            try needTab(tab)
            setTab(tab, for: rule)
        case .removeRule(let rule):
            try need(workspaces.rules.contains { $0.rule == rule }, "There is no such rule.")
            removeRule(rule)
        case .floatRule(let rule, let value):
            try needRule(rule)
            setFloats(rule, value)
        case .alwaysFloatWindow(let window, let value):
            try needWindow(window)
            try needNoDialog(window)
            try need(workspaces.windows[window].map(workspaces.isOther) == false, "Windows in Other take no rules. Send it to a tab first.")
            alwaysFloat(window, value)
        case .switchToApp(let bundleID, let value):
            workspaces.setStayPut(bundleID, !value)
        case .openAfterRestart(let bundleID, let value):
            try need(!value || workspaces.rules.contains { $0.rule.bundleID == bundleID && $0.tab != nil }, "Choose a tab for that app first, so that Tabtop knows where it opens.")
            workspaces.setOpensAfterRestart(bundleID, value)
        case .openChosenApps(let closed):
            try need(!workspaces.appsToOpenAfterRestart.isEmpty, "No app is set to open after a restart.")
            openQuietly(workspaces.appsToOpenAfterRestart.filter { closed?.contains($0) ?? true })
        case .showDesktop(let display, let value):
            try needDisplay(display)
            workspaces.setDesktop(value, on: display)
        case .change(let change):
            if case .defaultGap(let gap) = change {
                try need(Config.gaps.contains(gap), "Gaps go from 0 to \(Int(Config.gaps.upperBound)) points.")
            }
            changeSettings {
                switch change {
                case .switchesToOpenedApps(let value): $0.switchesToOpenedApps = value
                case .flashesShortcuts(let value): $0.flashesShortcuts = value
                case .checksForUpdates(let value): $0.checksForUpdates = value
                case .includesPrereleases(let value): $0.includesPrereleases = value
                case .hidesNamesFromViewers(let value): $0.hidesNamesFromViewers = value
                case .defaultLayout(let kind): $0.defaultLayout = kind
                case .defaultGap(let gap): $0.defaultGap = gap
                case .allowsAI(let value): $0.allowsAI = value
                case .sharesTitlesWithAI(let value): $0.sharesTitlesWithAI = value
                case .letsAIChangeProtected(let value): $0.letsAIChangeProtected = value
                }
            }
        case .setShortcut(let action, let shortcut):
            var shortcuts = workspaces.settings.shortcuts
            do { try shortcuts.set(shortcut, for: action) } catch let problem as Shortcuts.Problem { throw ActionError.refused(problem.explained(shortcut)) }
            changeSettings { $0.shortcuts = shortcuts }
        case .clearShortcut(let action): changeSettings { $0.shortcuts.clear(action) }
        case .resetShortcuts: changeSettings { $0.shortcuts = Shortcuts() }
        case .applyConfig(let config): try apply(config)
        case .openAtLogin, .openApp, .openSettings, .closeSettings, .openLayoutEditor, .closeLayoutEditor, .undoLayoutEdit, .openLink, .installCommand, .checkForUpdates, .installUpdate, .undoAI, .undoImport, .quit: throw ActionError.needsApp
        }
        return ActionResult()
    }
}

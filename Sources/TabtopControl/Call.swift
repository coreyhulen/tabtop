// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation
import TileCore

public protocol ControlHost: AnyObject {
    var desk: Desk { get }
    func perform(_ action: Action, asksForFocus: Bool) throws -> ActionResult
    func appName(_ bundleID: String) -> String
    func findApps(named name: String) -> [String]
    func displayName(_ id: DisplayID) -> String
    func iconExists(_ icon: String) -> Bool
    func titles(of windows: [WindowID]) -> [WindowID: String]
    func problem(with shortcut: Shortcut) -> Shortcuts.Problem?
    func adopt(_ desk: Desk, after actions: [Action], asksForFocus: Bool) throws
    func isInstalled(_ bundleID: String) -> Bool
    func installedApps() -> [AppNames.App]
    func icons(matching text: String) -> [String]
    var aiChanges: AIChanges { get }
    var aiConnections: AIConnections { get }
    var command: String { get }
    var problems: [String] { get }
    var isWaitingFor: String? { get }
    var opensAtLogin: String { get }
    var knowsWindows: Bool { get }
    var version: String { get }
    var commit: String { get }
    var updateStatus: UpdateStatus { get }
}

extension ControlHost {
    public var knowsWindows: Bool { true }
    public var isWaitingFor: String? { nil }
    public var problems: [String] { [] }
    public var updateStatus: UpdateStatus { .unknown }
}

public struct Call {
    let host: ControlHost
    let arguments: [String: [String]]

    var desk: Desk { host.desk }
    var workspaces: Workspaces { host.desk.workspaces }

    func has(_ name: String) -> Bool { arguments[name] != nil }
    func text(_ name: String) -> String? { arguments[name]?.first }
    func numbers(_ name: String) -> [CGFloat] { (arguments[name] ?? []).compactMap(Double.init).map { CGFloat($0) } }
    func isOn(_ name: String) -> Bool { text(name) == "on" }

    func whole(_ name: String, from least: Int = 1) throws -> Int? {
        guard let text = text(name) else { return nil }
        guard let value = Int(text), value >= least else { throw ControlError.usage("\(name) must be a whole number of at least \(least).") }
        return value
    }

    @discardableResult
    func act(_ action: Action, asksForFocus: Bool = false) throws -> ActionResult {
        do { return try host.perform(action, asksForFocus: asksForFocus) } catch let error as ActionError { throw ControlError.refused(error.message) }
    }

    func name(of tab: Tab) -> String {
        tab.hasOwnName ? tab.name : TabName.full(shownApps(in: tab.id).map { TabName.short(host.appName($0)) })
    }

    func name(of tab: TabID) -> String { workspaces.tab(tab).map(name) ?? "" }

    private func shownApps(in tab: TabID) -> [String] {
        let open = desk.apps(in: tab)
        return open.isEmpty ? workspaces.assignedApps(to: tab) : open
    }

    func number(of tab: TabID) -> Int? { workspaces.strip(holding: tab)?.index(of: tab).map { $0 + 1 } }

    private func displayNumber(_ id: DisplayID) -> Int { (workspaces.strips.firstIndex { $0.display == id } ?? 0) + 1 }

    func label(_ tab: TabID) -> String {
        let place = number(of: tab).map(String.init) ?? "other"
        let display = workspaces.strips.count > 1 ? "\(displayNumber(workspaces.strip(holding: tab)!.display)):" : ""
        return "\(display)\(place) “\(name(of: tab))”"
    }

    private func focusedStrip() throws -> Strip {
        guard let strip = workspaces.focusedStrip else { throw ControlError.refused("There is no display.") }
        return strip
    }

    private func pick<ID: Hashable>(_ wanted: String, _ what: String, _ all: [(id: ID, key: String, name: String, label: String)]) throws -> ID {
        func isKey(_ key: String, _ text: String) -> Bool { key.count >= text.count && text.count >= 4 && key.lowercased().hasPrefix(text.lowercased()) }
        let byName = wanted.hasPrefix("name:") ? String(wanted.dropFirst(5)) : wanted
        let byKey = wanted.hasPrefix("id:") ? String(wanted.dropFirst(3)) : wanted
        if let exact = all.first(where: { $0.key.caseInsensitiveCompare(byKey) == .orderedSame }) { return exact.id }
        var matches = wanted.hasPrefix("id:") ? [] : all.filter { $0.name.caseInsensitiveCompare(byName) == .orderedSame }
        if matches.isEmpty, !wanted.hasPrefix("name:") { matches = all.filter { isKey($0.key, byKey) } }
        if matches.count == 1 { return matches[0].id }
        if matches.count > 1 { throw ControlError.ambiguous("“\(wanted)” matches several \(what)s. Nothing was changed.", matches: matches.map(\.label)) }
        throw ControlError.notFound("There is no \(what) “\(wanted)”.")
    }

    func tab(_ name: String = "tab") throws -> TabID {
        let wanted = text(name) ?? "current"
        let strip = try focusedStrip()
        switch wanted {
        case "current": return strip.activeID
        case "last": return strip.tabs.last!.id
        case "other":
            guard let other = workspaces.other(on: strip.display) else { throw ControlError.notFound("There is no Other tab.") }
            return other.id
        default: break
        }
        let parts = wanted.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        if parts.count <= 2, let number = parts.last ?? nil, let display = parts.count == 2 ? parts[0] : displayNumber(strip.display) {
            if workspaces.strips.indices.contains(display - 1), case let tabs = workspaces.strips[display - 1].tabs, tabs.indices.contains(number - 1) { return tabs[number - 1].id }
            if parts.count == 2 || wanted.count < 4 { throw ControlError.notFound("There is no tab \(wanted).") }
        }
        return try pick(wanted, "tab", workspaces.strips.flatMap(\.tabs).map { ($0.id, $0.id.uuidString, self.name(of: $0), "\(label($0.id)), id \($0.id.uuidString)") })
    }

    func normalTab(_ name: String = "tab") throws -> TabID {
        let id = try tab(name)
        guard !workspaces.isOther(id) else { throw ControlError.refused("Other is not a normal tab. Tabtop never changes or arranges it.") }
        return id
    }

    var groups: [TabGroup] { workspaces.strips.flatMap { workspaces.groups(on: $0.display) } }

    func group(_ name: String = "group") throws -> GroupID {
        let wanted = text(name) ?? "current"
        if wanted == "current" {
            guard let group = workspaces.group(of: try focusedStrip().activeID) else { throw ControlError.notFound("The current tab is not in a group.") }
            return group.id
        }
        return try pick(wanted, "group", groups.map { ($0.id, $0.id.uuidString, $0.name, "“\($0.name)” with \(workspaces.members(of: $0.id).count) tabs, id \($0.id.uuidString)") })
    }

    func display(_ name: String = "display") throws -> DisplayID {
        let wanted = text(name) ?? "current"
        if wanted == "current" { return try focusedStrip().display }
        if let number = Int(wanted), workspaces.strips.indices.contains(number - 1) { return workspaces.strips[number - 1].display }
        return try pick(wanted, "display", workspaces.strips.enumerated().map { ($1.display, $1.display, host.displayName($1.display), "\($0 + 1) “\(host.displayName($1.display))”") })
    }

    func window(_ name: String = "window") throws -> WindowID {
        let wanted = text(name) ?? "current"
        if wanted == "current" {
            guard let window = desk.focused, desk.records[window] != nil else { throw ControlError.notFound("No window that Tabtop manages has focus.") }
            return window
        }
        if let id = WindowID(wanted) {
            guard desk.records[id] != nil else { throw ControlError.notFound("There is no window \(id).") }
            return id
        }
        let app = try self.app(name)
        let matches = desk.records.values.filter { $0.info.bundleID == app }.map(\.info.id).sorted()
        if matches.count == 1 { return matches[0] }
        guard !matches.isEmpty else { throw ControlError.notFound("\(host.appName(app)) has no window that Tabtop manages.") }
        throw ControlError.ambiguous("\(host.appName(app)) has several windows. Nothing was changed. Use a window id.",
                                     matches: matches.map { id in "\(id) in tab \(workspaces.windows[id].map(label) ?? "none")" })
    }

    static let spots: [(name: String, x: CGFloat, y: CGFloat)] = [
        ("center", 0.5, 0.5), ("top-left", 0, 0), ("top", 0.5, 0), ("top-right", 1, 0), ("left", 0, 0.5), ("right", 1, 0.5),
        ("bottom-left", 0, 1), ("bottom", 0.5, 1), ("bottom-right", 1, 1),
    ]

    func frame(of window: WindowID) throws -> CGRect {
        guard let home = desk.records[window]?.home, let tab = workspaces.windows[window], let area = desk.tabArea(of: tab) else {
            throw ControlError.refused("Window \(window) is not in a tab.")
        }
        guard ["at", "x", "y", "width", "height"].contains(where: has) else { throw ControlError.usage("Give a spot, or at least one of x, y, width and height.") }
        guard !has("at") || !has("x") && !has("y") else { throw ControlError.usage("Give a spot, or x and y, not both.") }
        func length(_ name: String, _ whole: CGFloat) -> CGFloat? { text(name).flatMap(Length.init)?.points(of: whole) }
        let size = CGSize(width: length("width", area.width) ?? min(home.width, area.width), height: length("height", area.height) ?? min(home.height, area.height))
        if let spot = Self.spots.first(where: { $0.name == text("at") }) {
            return CGRect(x: (area.minX + (area.width - size.width) * spot.x).rounded(), y: (area.minY + (area.height - size.height) * spot.y).rounded(),
                          width: size.width, height: size.height)
        }
        return CGRect(x: length("x", area.width).map { area.minX + $0 } ?? home.minX, y: length("y", area.height).map { area.minY + $0 } ?? home.minY,
                      width: size.width, height: size.height)
    }

    func place(of window: WindowID) -> JSONValue {
        guard let home = desk.records[window]?.home, let tab = workspaces.windows[window], let area = desk.tabArea(of: tab) else { return .null }
        return ["x": JSONValue(Int(home.minX - area.minX)), "y": JSONValue(Int(home.minY - area.minY)), "width": JSONValue(Int(home.width)), "height": JSONValue(Int(home.height))]
    }

    func app(_ name: String = "app") throws -> String {
        let wanted = text(name)!
        let found = host.findApps(named: wanted)
        if found.count == 1 { return found[0] }
        if found.count > 1 { throw ControlError.ambiguous("“\(wanted)” matches several apps. Nothing was changed.", matches: found) }
        let parts = wanted.split(separator: ".", omittingEmptySubsequences: false)
        let isBundleID = parts.count > 1 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } }
        guard isBundleID else { throw ControlError.notFound("There is no app “\(wanted)”. Use its name or its bundle id.") }
        return wanted
    }

    func color(_ name: String = "color", allowsNone: Bool = false) throws -> TabColor? {
        guard let text = text(name) else { return nil }
        if allowsNone, text == "none" { return nil }
        guard let color = TabColor(text: text) else {
            throw ControlError.usage("“\(text)” is not a color. Use \(TabColor.allCases.map(\.name).joined(separator: ", ")) or #RRGGBB\(allowsNone ? ", or none" : "").")
        }
        return color
    }

    func icon(_ name: String = "icon") throws -> String? {
        guard let text = text(name), text != "none" else { return nil }
        guard host.iconExists(text) else { throw ControlError.usage("“\(text)” is not an icon. Use one emoji, a symbol name such as star.fill, or none.") }
        return text
    }

    func rule() throws -> AppRule {
        let app = try app()
        if has("number") && has("title") { throw ControlError.usage("Use --number or --title, not both.") }
        if let number = try whole("number") { return .window(app, number: number) }
        if let title = text("title") { return .title(app, contains: title) }
        return .all(app)
    }

    func area(_ name: String = "area", in tab: TabID) throws -> Int? {
        guard let wanted = text(name)?.lowercased(), wanted != "any" else { return nil }
        let kind = workspaces.layout(of: tab).kind
        let names = kind.areaNames
        guard !names.isEmpty else { throw ControlError.refused("Tab \(label(tab)) uses the free layout, so it has no areas.") }
        if let index = names.firstIndex(of: wanted) { return index + 1 }
        if let number = Int(wanted), names.indices.contains(number - 1) { return number }
        throw ControlError.usage("“\(wanted)” is not an area of the \(kind.word) layout. Use \(names.joined(separator: ", ")), a number from 1 to \(names.count), or any.")
    }

    func areaName(_ row: RuleRow) -> String? {
        guard let tab = row.tab, let area = row.area else { return nil }
        return workspaces.layout(of: tab).kind.areaName(area)
    }

    func spot(at number: Int, on display: DisplayID, moving tab: TabID? = nil) throws -> TabSpot {
        let tabs = workspaces.strip(on: display)!.tabs.filter { $0.id != tab }
        let index = min(number - 1, tabs.count)
        if has("group") {
            let group = try group()
            guard let first = tabs.firstIndex(where: { $0.group == group }), let last = tabs.lastIndex(where: { $0.group == group }) else {
                throw ControlError.refused("That group is on another display, or has no other tab.")
            }
            return TabSpot(index: min(max(index, first), last + 1), group: group)
        }
        let split = index > 0 && index < tabs.count && tabs[index - 1].group == tabs[index].group ? tabs[index].group : nil
        guard let tab else { return TabSpot(index: index, group: split) }
        guard let own = workspaces.group(of: tab)?.id else {
            return TabSpot(index: split.map { group in tabs.lastIndex { $0.group == group }! + 1 } ?? index)
        }
        guard let first = tabs.firstIndex(where: { $0.group == own }), let last = tabs.lastIndex(where: { $0.group == own }) else {
            return TabSpot(index: workspaces.strip(on: display)!.index(of: tab)!, group: own)
        }
        return TabSpot(index: min(max(index, first), last + 1), group: own)
    }

    func json(_ tab: TabID) -> JSONValue {
        guard let found = workspaces.tab(tab), let strip = workspaces.strip(holding: tab) else { return .null }
        let group = workspaces.group(of: tab)
        return .object([
            "id": .string(tab.uuidString), "number": number(of: tab).map { JSONValue($0) } ?? .null, "display": .string(strip.display),
            "displayNumber": JSONValue(displayNumber(strip.display)), "name": .string(name(of: found)), "hasOwnName": .bool(found.hasOwnName),
            "color": JSONValue(found.color?.name), "icon": JSONValue(found.icon), "group": JSONValue(group?.id.uuidString), "groupName": JSONValue(group?.name),
            "layout": .string(workspaces.layout(of: tab).kind.word), "windows": host.knowsWindows ? JSONValue(workspaces.windows(in: tab).count) : .null,
            "isShown": .bool(strip.activeID == tab && !workspaces.desktops.contains(strip.display)),
            "isCurrent": .bool(workspaces.focusedStrip?.activeID == tab), "isOther": .bool(workspaces.isOther(tab)),
        ])
    }

    func json(group id: GroupID) -> JSONValue {
        guard let group = workspaces.group(id) else { return .null }
        let members = workspaces.members(of: id)
        let display = members.first.flatMap { workspaces.strip(holding: $0)?.display }
        return .object([
            "id": .string(id.uuidString), "name": .string(group.name), "color": JSONValue(group.color?.name), "icon": JSONValue(group.icon),
            "isShown": .bool(display.map { workspaces.shownGroup(on: $0) == id } ?? false), "tabs": .array(members.map { .string($0.uuidString) }), "count": JSONValue(members.count),
            "display": JSONValue(display),
        ])
    }

    func state(of id: WindowID) -> String {
        guard let record = desk.records[id], let tab = workspaces.windows[id] else { return "" }
        let isFree = workspaces.layout(of: tab).kind == .free
        return record.info.isMinimized ? "minimized" : record.info.isFullScreen ? "full-screen" : desk.isFilling(id) ? "filling" : desk.isMaximized(id) ? "maximized"
            : workspaces.isOther(tab) || isFree ? "free" : record.tile == nil || desk.isFloating(id) ? "floating" : "tiled"
    }

    func json(window id: WindowID, title: String?? = nil) -> JSONValue {
        guard let record = desk.records[id], let tab = workspaces.windows[id] else { return .null }
        var fields: [String: JSONValue] = [
            "id": JSONValue(Int(id)), "app": .string(record.info.bundleID), "appName": .string(host.appName(record.info.bundleID)),
            "tab": .string(tab.uuidString), "tabName": .string(name(of: tab)), "state": .string(state(of: id)), "place": place(of: id),
            "isVisible": .bool(workspaces.isVisible(id) && !record.info.isMinimized), "hasFocus": .bool(desk.focused == id),
            "frame": .object(["x": JSONValue(Int(record.home.minX)), "y": JSONValue(Int(record.home.minY)),
                              "width": JSONValue(Int(record.home.width)), "height": JSONValue(Int(record.home.height))]),
        ]
        if let title { fields["title"] = JSONValue(title) }
        return .object(fields)
    }

    func json(layoutOf tab: TabID) -> JSONValue {
        let layout = workspaces.layout(of: tab)
        let sizes = layout.kind == .free ? nil : desk.sizes(of: tab)
        func percents(_ values: [CGFloat]) -> JSONValue { .array(values.map { .number(Double(($0 * 1000).rounded() / 10)) }) }
        return .object([
            "tab": .string(tab.uuidString), "layout": .string(layout.kind.word), "gap": .number(Double(layout.gap)),
            "newWindows": .string(layout.tilesNewWindows ? "tile" : "float"),
            "widths": sizes.map { percents($0.columns) } ?? .array([]), "heights": .array((sizes?.rows ?? []).map(percents)),
        ])
    }

    var rules: JSONValue {
        .array(workspaces.rules.map { row in
            var kind = "all", number = JSONValue.null, title = JSONValue.null
            if case .window(_, let value) = row.rule { (kind, number) = ("window", JSONValue(value)) }
            if case .title(_, let text) = row.rule { (kind, title) = ("title", .string(text)) }
            return .object([
                "app": .string(row.rule.bundleID), "appName": .string(host.appName(row.rule.bundleID)), "kind": .string(kind), "number": number,
                "area": row.area.map { JSONValue($0) } ?? .null, "areaName": JSONValue(areaName(row)),
                "titleContains": title, "tab": JSONValue(row.tab?.uuidString), "tabName": row.tab.map { .string(name(of: $0)) } ?? .null,
                "alwaysFloats": .bool(row.floats), "switches": .bool(row.switches),
            ])
        })
    }

    static let settingNames = SettingChange.Kind.allCases.filter { !SettingChange.Kind.aiOnly.contains($0) }.map(\.word) + ["open-at-login"] + SettingChange.Kind.aiOnly.map(\.word)

    static let retiredSettings: [String: (value: String, note: String)] = [
        "strip-height": ("compact", "strip-height is no longer a setting, because the strip is always compact. Nothing was changed."),
        "auto-collapse-groups": ("off", "auto-collapse-groups is no longer a setting, because only the tabs of one group show at a time. Nothing was changed."),
    ]

    func setting(_ name: String) -> (value: String, choices: String) {
        let settings = workspaces.settings
        switch name {
        case "switch-to-opened-apps": return (settings.switchesToOpenedApps ? "on" : "off", "on, off")
        case "flash-shortcuts": return (settings.flashesShortcuts ? "on" : "off", "on, off")
        case "check-for-updates": return (settings.checksForUpdates ? "on" : "off", "on, off")
        case "include-pre-releases": return (settings.includesPrereleases ? "on" : "off", "on, off")
        case "hide-names-from-viewers": return (settings.hidesNamesFromViewers ? "on" : "off", "on, off")
        case "new-tab-layout": return (settings.defaultLayout.word, LayoutKind.allCases.map(\.word).joined(separator: ", "))
        case "new-tab-gap": return (JSONValue.number(Double(settings.defaultGap)).plain, "0 to \(Int(Config.gaps.upperBound))")
        case "ai-access": return (settings.allowsAI ? "on" : "off", "on, off")
        case "ai-sees-titles": return (settings.sharesTitlesWithAI ? "on" : "off", "on, off")
        case "ai-changes-protected": return (settings.letsAIChangeProtected ? "on" : "off", "on, off")
        default: return (host.opensAtLogin, "on, off")
        }
    }

    var settings: JSONValue {
        .array(Self.settingNames.map { name in
            let (value, choices) = setting(name)
            return .object(["name": .string(name), "value": .string(value), "choices": .string(choices)])
        })
    }

    func change(setting name: String, to value: String) throws -> Action {
        func onOff() throws -> Bool {
            guard ["on", "off"].contains(value) else { throw ControlError.usage("\(name) is on or off.") }
            return value == "on"
        }
        switch name {
        case "switch-to-opened-apps": return .change(.switchesToOpenedApps(try onOff()))
        case "flash-shortcuts": return .change(.flashesShortcuts(try onOff()))
        case "check-for-updates": return .change(.checksForUpdates(try onOff()))
        case "include-pre-releases": return .change(.includesPrereleases(try onOff()))
        case "hide-names-from-viewers": return .change(.hidesNamesFromViewers(try onOff()))
        case "new-tab-layout":
            guard let kind = LayoutKind(word: value) else { throw ControlError.usage("Layouts are \(LayoutKind.allCases.map(\.word).joined(separator: ", ")).") }
            return .change(.defaultLayout(kind))
        case "new-tab-gap":
            guard let gap = Double(value), gap.isFinite else { throw ControlError.usage("new-tab-gap is a number of points.") }
            return .change(.defaultGap(gap))
        case "ai-access": return .change(.allowsAI(try onOff()))
        case "ai-sees-titles": return .change(.sharesTitlesWithAI(try onOff()))
        case "ai-changes-protected": return .change(.letsAIChangeProtected(try onOff()))
        default: return .openAtLogin(try onOff())
        }
    }

    var tabs: JSONValue {
        .array(workspaces.strips.flatMap { strip in
            strip.tabs.map { json($0.id) } + (workspaces.showsOther(on: strip.display) ? [json(workspaces.other(on: strip.display)!.id)] : [])
        })
    }

    func windows(in tab: TabID? = nil, titles: Bool = false) -> JSONValue {
        let ids = desk.records.keys.sorted().filter { tab == nil || workspaces.windows[$0] == tab }
        let found = titles ? host.titles(of: ids) : [:]
        return .array(ids.map { json(window: $0, title: titles ? .some(found[$0]) : nil) })
    }

    var displays: JSONValue {
        .array(workspaces.strips.enumerated().map { index, strip in
            let area = desk.displays.first { $0.id == strip.display }?.bounds.size ?? .zero
            return .object([
                "id": .string(strip.display), "number": JSONValue(index + 1), "name": .string(host.displayName(strip.display)),
                "width": JSONValue(Int(area.width)), "height": JSONValue(Int(area.height)), "showsDesktop": .bool(workspaces.desktops.contains(strip.display)),
                "isCurrent": .bool(workspaces.focusedStrip?.display == strip.display),
            ])
        })
    }

    var state: JSONValue {
        .object(["displays": displays, "tabs": tabs, "groups": .array(groups.map { json(group: $0.id) }), "windows": windows(),
                 "layouts": .array(workspaces.strips.flatMap(\.tabs).map { json(layoutOf: $0.id) }), "rules": rules, "settings": settings, "shortcuts": shortcuts])
    }

    var shortcuts: JSONValue {
        .array(ShortcutAction.allCases.map { action in
            let shortcut = workspaces.settings.shortcuts[action]
            return .object(["action": .string(action.id), "title": .string(action.title), "keys": JSONValue(shortcut?.text ?? "none")])
        })
    }
}

extension SettingChange.Kind {
    static let aiOnly: [Self] = [.allowsAI, .sharesTitlesWithAI, .letsAIChangeProtected]

    var word: String {
        switch self {
        case .switchesToOpenedApps: return "switch-to-opened-apps"
        case .flashesShortcuts: return "flash-shortcuts"
        case .checksForUpdates: return "check-for-updates"
        case .includesPrereleases: return "include-pre-releases"
        case .hidesNamesFromViewers: return "hide-names-from-viewers"
        case .defaultLayout: return "new-tab-layout"
        case .defaultGap: return "new-tab-gap"
        case .allowsAI: return "ai-access"
        case .sharesTitlesWithAI: return "ai-sees-titles"
        case .letsAIChangeProtected: return "ai-changes-protected"
        }
    }

    var title: String {
        switch self {
        case .switchesToOpenedApps: return "Switch to an app's tab when it opens"
        case .flashesShortcuts: return "Flash keyboard shortcuts"
        case .checksForUpdates: return "Check for updates every day"
        case .includesPrereleases: return "Include pre-releases in updates"
        case .hidesNamesFromViewers: return "Hide tab and group names in recordings and shared screens"
        case .defaultLayout: return "Layout of new tabs"
        case .defaultGap: return "Gaps of new tabs"
        case .allowsAI: return "Access for AI apps"
        case .sharesTitlesWithAI: return "Window titles for AI apps"
        case .letsAIChangeProtected: return "Protected changes by AI apps"
        }
    }
}

// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public struct Config: Codable, Equatable {
    public struct Settings: Codable, Equatable {
        public var stripHeight: String
        public var switchToOpenedApps: Bool
        public var autoCollapseGroups: Bool?
        public var newTabLayout: String
        public var newTabGap: Double
    }

    public struct Group: Codable, Equatable {
        public var id: String
        public var name: String?
        public var color: String?
        public var icon: String?
        public var collapsed: Bool?
    }

    public struct Tab: Codable, Equatable {
        public var id: String
        public var name: String?
        public var color: String?
        public var icon: String?
        public var group: String?
        public var layout: String?
        public var gap: Double?
        public var newWindows: String?
        var sizes: [String: Shares]?
    }

    public struct Display: Codable, Equatable {
        public var id: String
        public var tabs: [Tab]
    }

    public struct Rule: Codable, Equatable {
        public var app: String
        public var tab: String?
        public var window: Int?
        public var titleContains: String?
        public var floats: Bool?
        public var area: Int?
    }

    public var version = 1
    public var settings: Settings?
    public var shortcuts: [String: String]?
    public var displays: [Display]?
    public var groups: [Group]?
    public var rules: [Rule]?
    public var staysPut: [String]?

    public static let gaps: ClosedRange<CGFloat> = 0...100
    static let windowNumbers = 1...999
    static let longestName = 200
    static let mostTabs = 200

    private struct Version: Decodable { let version: Int }

    public static func decode(_ text: String) throws -> Config {
        if let found = try? JSONDecoder().decode(Version.self, from: Data(text.utf8)), found.version > 1 {
            throw ActionError.refused("Nothing was changed. This file is from a newer Tabtop: it has version \(found.version), and this Tabtop reads version 1.")
        }
        do { return try JSONDecoder().decode(Config.self, from: Data(text.utf8)) } catch let error as DecodingError {
            throw ActionError.refused("Nothing was changed. This is not a Tabtop setup file, or it is damaged. \(explain(error))")
        }
    }

    private static func explain(_ error: DecodingError) -> String {
        func place(_ context: DecodingError.Context) -> String {
            context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
        }
        switch error {
        case .keyNotFound(let key, let context): return "“\(key.stringValue)” is missing in “\(place(context))”."
        case .typeMismatch(_, let context), .valueNotFound(_, let context): return "“\(place(context))” has the wrong type."
        case .dataCorrupted: return "It is not valid JSON."
        @unknown default: return ""
        }
    }

    public func encoded() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }

    public var icons: [String] { (displays ?? []).flatMap(\.tabs).compactMap(\.icon) + (groups ?? []).compactMap(\.icon) }
}

extension LayoutKind {
    public var word: String {
        switch self {
        case .halves: return "50-50"
        case .narrowWide: return "33-67"
        case .wideNarrow: return "67-33"
        case .thirds: return "33-33-33"
        case .widePlusTwo: return "wide-plus-two"
        case .wideMiddle: return "25-50-25"
        case .wideRight: return "25-25-50"
        case .largeLeft: return "large-left"
        case .largeRight: return "large-right"
        case .even, .grid, .rows, .free: return rawValue
        }
    }

    public static let explained = """
        even: up to four equal columns. 50-50, 33-67, 67-33 and 33-33-33: columns of those widths. wide-plus-two: 50, 25 and 25. \
        25-50-25 and 25-25-50: the same with the wide one elsewhere. grid: two by two. large-left and large-right: one large, two stacked beside it. \
        rows: two rows. free: nothing is tiled.
        """

    public init?(word: String) {
        guard let kind = Self.allCases.first(where: { $0.word == word || $0.rawValue == word }) else { return nil }
        self = kind
    }
}

extension TabColor {
    public init?(text: String) {
        if let color = Self.allCases.first(where: { $0.name == text.lowercased() }) { self = color; return }
        guard let rgb = RGB(hex: text) else { return nil }
        self.init(custom: rgb)
    }
}

extension Desk {
    public var config: Config {
        let settings = workspaces.settings
        var config = Config()
        config.settings = .init(stripHeight: settings.usesTallStrip ? "regular" : "compact", switchToOpenedApps: settings.switchesToOpenedApps,
                                autoCollapseGroups: settings.autoCollapsesGroups, newTabLayout: settings.defaultLayout.word, newTabGap: settings.defaultGap)
        config.shortcuts = Dictionary(uniqueKeysWithValues: ShortcutAction.allCases.map { ($0.id, settings.shortcuts[$0]?.text ?? "none") })
        config.displays = workspaces.strips.map { strip in
            Config.Display(id: strip.display, tabs: strip.tabs.map { tab in
                let layout = workspaces.layout(of: tab.id)
                return Config.Tab(id: tab.id.uuidString, name: tab.hasOwnName ? tab.name : nil, color: tab.color?.name, icon: tab.icon,
                                  group: tab.group?.uuidString, layout: layout.kind.word, gap: layout.gap,
                                  newWindows: layout.tilesNewWindows ? "tile" : "float", sizes: layout.shares.isEmpty ? nil : layout.shares)
            })
        }
        config.groups = workspaces.strips.flatMap { workspaces.groups(on: $0.display) }.map {
            Config.Group(id: $0.id.uuidString, name: $0.name.isEmpty ? nil : $0.name, color: $0.color.name, icon: $0.icon, collapsed: $0.isCollapsed)
        }
        config.rules = workspaces.rules.map { row in
            var rule = Config.Rule(app: row.rule.bundleID, tab: row.tab?.uuidString, floats: row.floats)
            if case .window(_, let number) = row.rule { (rule.window, rule.area) = (number, row.area) }
            if case .title(_, let text) = row.rule { rule.titleContains = text }
            return rule
        }
        config.staysPut = workspaces.stayPut.sorted()
        return config
    }

    mutating func apply(_ config: Config) throws {
        func fail(_ problem: String) -> ActionError { .refused("Nothing was changed. " + problem) }
        guard config.version == 1 else { throw fail("This config has version \(config.version), and this Tabtop reads version 1.") }
        func layout(_ word: String) throws -> LayoutKind {
            guard let kind = LayoutKind(word: word) else { throw fail("“\(word)” is not a layout. Use \(LayoutKind.allCases.map(\.word).joined(separator: ", ")).") }
            return kind
        }
        func gap(_ value: Double) throws -> CGFloat {
            guard Config.gaps.contains(value) else { throw fail("Gaps go from 0 to \(Int(Config.gaps.upperBound)) points.") }
            return value
        }
        func color(_ text: String) throws -> TabColor {
            guard let color = TabColor(text: text) else { throw fail("“\(text)” is not a color. Use a built-in name or #RRGGBB.") }
            return color
        }
        func name(_ text: String?) throws -> String {
            guard (text ?? "").count <= Config.longestName else { throw fail("A name is longer than \(Config.longestName) characters.") }
            return text ?? ""
        }

        var preferences = workspaces.settings
        if let settings = config.settings {
            guard ["compact", "regular"].contains(settings.stripHeight) else { throw fail("The strip height is compact or regular.") }
            preferences.usesTallStrip = settings.stripHeight == "regular"
            preferences.switchesToOpenedApps = settings.switchToOpenedApps
            preferences.autoCollapsesGroups = settings.autoCollapseGroups ?? preferences.autoCollapsesGroups
            preferences.defaultLayout = try layout(settings.newTabLayout)
            preferences.defaultGap = try gap(settings.newTabGap)
        }
        if let wanted = config.shortcuts {
            var shortcuts = Shortcuts()
            for id in wanted.keys where ShortcutAction(id: id) == nil { throw fail("“\(id)” is not a shortcut action.") }
            ShortcutAction.allCases.forEach { shortcuts.clear($0) }
            for action in ShortcutAction.allCases {
                let text = wanted.first { $0.key.caseInsensitiveCompare(action.id) == .orderedSame }?.value ?? preferences.shortcuts[action]?.text ?? "none"
                if text == "none" { continue }
                guard let shortcut = Shortcut(text: text) else { throw fail("“\(text)” is not a shortcut. Write it like ctrl+cmd+t.") }
                do { try shortcuts.set(shortcut, for: action) } catch let problem as Shortcuts.Problem { throw fail(problem.explained(shortcut)) }
            }
            preferences.shortcuts = shortcuts
        }

        var tabIDs: [String: TabID] = [:]
        for strip in workspaces.strips { for tab in strip.tabs { tabIDs[tab.id.uuidString] = tab.id } }
        var arrangement: [(display: DisplayID, tabs: [(tab: Tab, layout: TabLayout)])]?
        var newGroups: [TabGroup] = []
        if let displays = config.displays {
            var groupIDs: [String: GroupID] = [:]
            for group in config.groups ?? [] {
                guard groupIDs[group.id] == nil else { throw fail("Two groups have the id “\(group.id)”.") }
                let id = UUID(uuidString: group.id) ?? UUID()
                groupIDs[group.id] = id
                var new = TabGroup(id: id, color: try color(group.color ?? "blue"))
                new.name = try name(group.name)
                new.icon = group.icon
                new.isCollapsed = group.collapsed ?? false
                newGroups.append(new)
            }
            guard !displays.isEmpty else { throw fail("“displays” is empty.") }
            guard displays.map(\.tabs.count).reduce(0, +) <= Config.mostTabs else { throw fail("There are more than \(Config.mostTabs) tabs.") }
            tabIDs = [:]
            var places: [(display: DisplayID, tabs: [(tab: Tab, layout: TabLayout)])] = []
            for display in displays {
                let home = workspaces.strip(on: display.id)?.display ?? workspaces.strips[0].display
                var tabs: [(tab: Tab, layout: TabLayout)] = []
                for wanted in display.tabs {
                    guard tabIDs[wanted.id] == nil else { throw fail("Two tabs have the id “\(wanted.id)”.") }
                    let id = UUID(uuidString: wanted.id) ?? UUID()
                    guard !workspaces.isOther(id) else { throw fail("Other cannot be a normal tab.") }
                    tabIDs[wanted.id] = id
                    let named = try name(wanted.name)
                    var tab = Tab(id: id, name: named.isEmpty ? Tab.defaultName : named, color: try wanted.color.map(color), icon: wanted.icon)
                    if let group = wanted.group {
                        guard let known = groupIDs[group] else { throw fail("The tab “\(named.isEmpty ? wanted.id : named)” is in a group that is not listed.") }
                        tab.group = known
                    }
                    var plan = workspaces.tab(id) == nil ? TabLayout(kind: preferences.defaultLayout) : workspaces.layout(of: id)
                    if let kind = try wanted.layout.map(layout), kind != plan.kind { plan.setKind(kind, focused: nil) }
                    if let value = try wanted.gap.map(gap) { plan.gap = value }
                    if let word = wanted.newWindows {
                        guard ["tile", "float"].contains(word) else { throw fail("New windows either tile or float.") }
                        plan.tilesNewWindows = word == "tile"
                    }
                    if let sizes = wanted.sizes {
                        guard sizes.values.allSatisfy(\.isUsable) else { throw fail("Some saved sizes are not usable.") }
                        plan.shares = sizes
                    }
                    tabs.append((tab, plan))
                }
                if let index = places.firstIndex(where: { $0.display == home }) { places[index].tabs += tabs } else { places.append((home, tabs)) }
            }
            for place in places where place.tabs.isEmpty { throw fail("Every display needs at least one tab.") }
            arrangement = places
        }

        func tabID(_ text: String?, for app: String) throws -> TabID {
            guard let text, let id = tabIDs[text] else { throw fail("A rule for \(app) names a tab that is not listed.") }
            return id
        }
        for rule in config.rules ?? [] {
            guard !rule.app.isEmpty, rule.app != Workspaces.finder else { throw fail("Finder takes no rules.") }
            if rule.tab != nil || rule.window != nil || rule.titleContains != nil { _ = try tabID(rule.tab, for: rule.app) }
            guard rule.window == nil || rule.titleContains == nil else { throw fail("A rule for \(rule.app) names both a window and a title.") }
            if let number = rule.window, !Config.windowNumbers.contains(number) { throw fail("Window numbers go from 1 to \(Config.windowNumbers.upperBound).") }
            if let area = rule.area {
                guard rule.window != nil else { throw fail("A rule for \(rule.app) has an area but no window number.") }
                guard (1...LayoutKind.mostAreas).contains(area) else { throw fail("Areas go from 1 to \(LayoutKind.mostAreas).") }
            }
            if let text = rule.titleContains, text.trimmingCharacters(in: .whitespaces).isEmpty { throw fail("A title rule for \(rule.app) is empty.") }
        }

        changeSettings { $0 = preferences }
        if let arrangement { workspaces.replaceTabs(arrangement, groups: newGroups) }
        if let rules = config.rules {
            workspaces.replaceRules(rules.map { rule in
                let tab = rule.tab.flatMap { tabIDs[$0] }
                let kind: AppRule = rule.window.map { .window(rule.app, number: $0) }
                    ?? rule.titleContains.map { .title(rule.app, contains: $0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? .all(rule.app)
                return (kind, tab, rule.floats, rule.area)
            }, staysPut: Set(config.staysPut ?? Array(workspaces.stayPut)))
        } else if let staysPut = config.staysPut {
            workspaces.replaceStayPut(Set(staysPut))
        }
        for (window, record) in records where workspaces.windows[window] == nil {
            let info = record.info
            let home = workspaces.titleRule(for: info.bundleID, title: info.title)?.tab ?? workspaces.slot(of: window)?.slot.tab
                ?? workspaces.appRules[info.bundleID]
            let display = workspaces.focusedStrip!.display
            let fallback = record.isFinder ? workspaces.currentTab(on: display) : workspaces.other(on: display)?.id
            if let tab = home ?? fallback { workspaces.assign(window, to: tab) }
            resend(window)
        }
    }
}

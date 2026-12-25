// SPDX-License-Identifier: MIT

import CoreGraphics
import CoreText
import Foundation

public typealias GroupID = UUID

public enum TabSection: Hashable {
    case group(GroupID), ungrouped

    public static let ungroupedName = "Ungrouped"

    public var group: GroupID? {
        if case .group(let id) = self { return id }
        return nil
    }
}

public struct TabGroup: Codable, Equatable, Identifiable {
    public let id: GroupID
    public internal(set) var name = ""
    public internal(set) var color: TabColor
    public internal(set) var icon: String?
    private var isCollapsed = false
    var lastUsed: TabID?

    init(id: GroupID = GroupID(), color: TabColor) {
        self.id = id
        self.color = color
    }

    public static let iconSpace: CGFloat = 15

    public var chipWidth: CGFloat { name.isEmpty ? 22 : Self.width(of: name) + (icon == nil ? 0 : Self.iconSpace) }

    static func width(of name: String) -> CGFloat {
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, 11, nil)!
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: name, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)).rounded(.up) + 20
    }
}

public struct TabSpot: Equatable {
    public let index: Int
    public let group: GroupID?

    public init(index: Int, group: GroupID? = nil) {
        self.index = index
        self.group = group
    }
}

extension Workspaces {
    public func members(of group: GroupID) -> [TabID] { strips.flatMap(\.tabs).filter { $0.group == group }.map(\.id) }

    public func members(of section: TabSection, on display: DisplayID) -> [TabID] {
        (strip(on: display)?.tabs ?? []).filter { $0.group == section.group }.map(\.id)
    }

    public func tab(_ number: Int, in group: GroupID) -> TabID? {
        let members = members(of: group)
        return members.indices.contains(number - 1) ? members[number - 1] : nil
    }

    public func tab(_ number: Int, in section: TabSection, on display: DisplayID) -> TabID? {
        let members = members(of: section, on: display)
        return members.indices.contains(number - 1) ? members[number - 1] : nil
    }

    public func tab(numbered number: Int) -> TabID? {
        guard let strip = focusedStrip else { return nil }
        guard hasGroups(on: strip.display) else { return tab(number, in: .ungrouped, on: strip.display) }
        let sections = sections(on: strip.display)
        return sections.indices.contains(number - 1) ? tab(1, in: sections[number - 1], on: strip.display) : nil
    }

    public func group(of tab: TabID) -> TabGroup? { self.tab(tab)?.group.flatMap { group($0) } }
    public func groups(on display: DisplayID) -> [TabGroup] {
        var seen: Set<GroupID> = []
        return (strip(on: display)?.tabs ?? []).compactMap { tab in tab.group.flatMap { seen.insert($0).inserted ? group($0) : nil } }
    }

    public func hasGroups(on display: DisplayID) -> Bool { strip(on: display)?.tabs.contains { $0.group != nil } ?? false }

    public func section(of tab: TabID) -> TabSection { group(of: tab).map { .group($0.id) } ?? .ungrouped }

    public func sections(on display: DisplayID) -> [TabSection] {
        let hasUngrouped = strip(on: display)?.tabs.contains { $0.group == nil } ?? false
        return groups(on: display).map { .group($0.id) } + (hasUngrouped ? [.ungrouped] : [])
    }

    public func shownSection(on display: DisplayID) -> TabSection { currentTab(on: display).map(section) ?? .ungrouped }

    public func stripSections(on display: DisplayID) -> [StripSection] {
        var start = 0
        return sections(on: display).map { section in
            let end = start + members(of: section, on: display).count
            defer { start = end }
            return StripSection(group: section.group.flatMap { group($0) }, tabs: start..<end)
        }
    }

    public func lastUsedTab(in section: TabSection, on display: DisplayID) -> TabID? {
        let members = members(of: section, on: display)
        let last = section.group.map { group($0)?.lastUsed } ?? currentTab(on: display)
        return last.flatMap { members.contains($0) ? $0 : nil } ?? members.first
    }

    func neighbor(of index: Int, in strip: Strip, where eligible: (Tab) -> Bool = { _ in true }) -> TabID? {
        let nearest = strip.tabs.indices.filter { $0 > index } + strip.tabs.indices.filter { $0 < index }.reversed()
        let choices = nearest.map { strip.tabs[$0] }.filter(eligible)
        return (choices.first { $0.group == strip.tabs[index].group } ?? choices.first)?.id
    }

    @discardableResult
    mutating func addToNewGroup(_ tab: TabID) -> GroupID? {
        guard strip(holding: tab)?.index(of: tab) != nil else { return nil }
        let used = allGroups.map(\.color)
        let choices = TabColor.allCases.filter { $0 != .gunmetal }
        let color = choices.min { a, b in used.filter { $0 == a }.count < used.filter { $0 == b }.count }!
        var group = TabGroup(color: color)
        group.icon = GroupEmoji.random(avoiding: allGroups.compactMap(\.icon))
        saveGroup(group)
        editTab(tab) { $0.group = group.id }
        tidyGroups()
        return group.id
    }

    mutating func add(_ tab: TabID, to group: GroupID) {
        guard self.group(group) != nil, let last = members(of: group).last(where: { $0 != tab }),
              let source = strip(holding: tab), let target = strip(holding: last), source.index(of: tab) != nil else { return }
        if source.display != target.display { moveTab(tab, toDisplay: target.display) }
        let tabs = strip(on: target.display)!.tabs.filter { $0.id != tab }
        place(tab, at: TabSpot(index: tabs.firstIndex { $0.id == last }! + 1, group: group))
    }

    mutating func removeFromGroup(_ tab: TabID) {
        guard group(of: tab) != nil, let strip = strip(holding: tab) else { return }
        place(tab, at: TabSpot(index: strip.tabs.count))
    }

    mutating func renameGroup(_ id: GroupID, to name: String) {
        editGroup(id) { $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    mutating func setGroupColor(_ color: TabColor, for id: GroupID) { editGroup(id) { $0.color = color } }
    mutating func setGroupIcon(_ icon: String?, for id: GroupID) { editGroup(id) { $0.icon = icon } }

    mutating func ungroup(_ id: GroupID) {
        members(of: id).forEach { editTab($0) { $0.group = nil } }
        forgetClosed(id)
        tidyGroups()
    }

    mutating func closeGroup(_ id: GroupID) {
        let members = members(of: id)
        guard let first = members.first, let strip = strip(holding: first), let end = strip.index(of: members.last!) else { return }
        let wasActive = members.contains(strip.activeID)
        let outside = neighbor(of: end, in: strip) { $0.group != id } ?? addTab(on: strip.display, selecting: false)!
        members.forEach { close($0, into: outside) }
        if wasActive { show(outside) }
        tidyGroups()
    }

    @discardableResult
    mutating func addTab(in group: GroupID) -> TabID? { members(of: group).last.flatMap { addTab(after: $0) } }
}

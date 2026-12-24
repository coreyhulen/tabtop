// SPDX-License-Identifier: MIT

import CoreGraphics
import CoreText
import Foundation

public typealias GroupID = UUID

public struct TabGroup: Codable, Equatable, Identifiable {
    public let id: GroupID
    public internal(set) var name = ""
    public internal(set) var color: TabColor
    public internal(set) var icon: String?
    public internal(set) var isCollapsed = false
    var lastUsed: TabID?

    init(id: GroupID = GroupID(), color: TabColor) {
        self.id = id
        self.color = color
    }

    public static let iconSpace: CGFloat = 15

    public var chipWidth: CGFloat {
        if name.isEmpty { return 22 }
        let space = icon == nil ? 0 : Self.iconSpace
        let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, 11, nil)!
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: name, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)).rounded(.up) + 20 + space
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
    public func tab(_ number: Int, in group: GroupID) -> TabID? {
        let members = members(of: group)
        return members.indices.contains(number - 1) ? members[number - 1] : nil
    }

    public func tab(numbered number: Int) -> TabID? {
        guard let strip = focusedStrip else { return nil }
        let targets = groups(on: strip.display).compactMap { members(of: $0.id).first } + strip.tabs.filter { $0.group == nil }.map(\.id)
        return targets.indices.contains(number - 1) ? targets[number - 1] : nil
    }

    public func group(of tab: TabID) -> TabGroup? { self.tab(tab)?.group.flatMap { group($0) } }
    public func groups(on display: DisplayID) -> [TabGroup] {
        var seen: Set<GroupID> = []
        return (strip(on: display)?.tabs ?? []).compactMap { tab in tab.group.flatMap { seen.insert($0).inserted ? group($0) : nil } }
    }

    public func stripGroups(on display: DisplayID) -> [StripGroup] {
        let tabs = strip(on: display)?.tabs ?? []
        return groups(on: display).map { group in
            StripGroup(group: group, first: tabs.firstIndex { $0.group == group.id }!, count: tabs.filter { $0.group == group.id }.count)
        }
    }

    public func isVisibleInStrip(_ tab: TabID) -> Bool { group(of: tab)?.isCollapsed != true }

    func hasVisibleTab(outside group: GroupID, in strip: Strip) -> Bool {
        strip.tabs.contains { $0.group != group && isVisibleInStrip($0.id) }
    }

    public func lastUsedTab(in group: GroupID) -> TabID? {
        let members = members(of: group)
        return self.group(group)?.lastUsed.flatMap { members.contains($0) ? $0 : nil } ?? members.first
    }

    func nearestVisible(to index: Int, in strip: Strip, where eligible: (Tab) -> Bool) -> TabID? {
        let after = strip.tabs.indices.filter { $0 > index }
        let before = strip.tabs.indices.filter { $0 < index }.reversed()
        return (after + before).map { strip.tabs[$0] }.first { isVisibleInStrip($0.id) && eligible($0) }?.id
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
        guard let group = group(of: tab)?.id, let strip = strip(holding: tab),
              let last = strip.tabs.lastIndex(where: { $0.group == group }) else { return }
        place(tab, at: TabSpot(index: last))
    }

    mutating func renameGroup(_ id: GroupID, to name: String) {
        editGroup(id) { $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    mutating func setGroupColor(_ color: TabColor, for id: GroupID) { editGroup(id) { $0.color = color } }
    mutating func setGroupIcon(_ icon: String?, for id: GroupID) { editGroup(id) { $0.icon = icon } }

    mutating func setCollapsed(_ isCollapsed: Bool, _ id: GroupID) {
        guard group(id) != nil else { return }
        if isCollapsed, let member = members(of: id).first, let strip = strip(holding: member),
           let active = strip.activeIndex, strip.tabs[active].group == id {
            guard let next = nearestVisible(to: active, in: strip, where: { $0.group != id }) else { return }
            show(next)
        }
        editGroup(id) { $0.isCollapsed = isCollapsed }
    }

    mutating func ungroup(_ id: GroupID) {
        members(of: id).forEach { editTab($0) { $0.group = nil } }
        forgetClosed(id)
        tidyGroups()
    }

    mutating func closeGroup(_ id: GroupID) {
        let members = members(of: id)
        guard let first = members.first, let strip = strip(holding: first), let end = strip.index(of: members.last!) else { return }
        let wasActive = members.contains(strip.activeID)
        let outside = nearestVisible(to: end, in: strip) { $0.group != id }
            ?? strip.tabs.first { $0.group != id }?.id ?? addTab(on: strip.display, selecting: false)!
        members.forEach { close($0, into: outside) }
        if wasActive { show(outside) }
        tidyGroups()
    }

    @discardableResult
    mutating func addTab(in group: GroupID) -> TabID? { members(of: group).last.flatMap { addTab(after: $0) } }
}

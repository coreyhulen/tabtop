// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public typealias WindowID = UInt32
public typealias TabID = UUID
public typealias DisplayID = String

public struct Away: Codable, Equatable {
    public let display: DisplayID
    public let index: Int
    public let wasActive: Bool
}

public struct Tab: Codable, Equatable, Identifiable {
    public let id: TabID
    public var name: String
    public var color: TabColor?
    public var icon: String?
    public var away: Away?
    public internal(set) var group: GroupID?

    public static let defaultName = "New Tab"
    public var hasOwnName: Bool { name != Self.defaultName }

    public init(id: TabID = TabID(), name: String = Tab.defaultName, color: TabColor? = nil, icon: String? = nil) {
        self.id = id
        self.name = name
        self.color = color
        self.icon = icon
    }
}

public struct Strip: Codable, Equatable {
    public let display: DisplayID
    public internal(set) var tabs: [Tab]
    public internal(set) var activeID: TabID

    init(display: DisplayID, tabs: [Tab]) {
        self.display = display
        self.tabs = tabs
        activeID = tabs[0].id
    }

    public var activeIndex: Int? { index(of: activeID) }
    public func index(of id: TabID) -> Int? { tabs.firstIndex { $0.id == id } }
}

public struct TitleRule: Codable, Equatable {
    public let bundleID: String
    public let contains: String
    public var tab: TabID
    var floats: Bool?
    public internal(set) var area: Int?
}

public struct ClosedTab: Codable, Equatable {
    public let tab: Tab
    public let display: DisplayID
    public let index: Int
    public var windows: [WindowID]
    public let appRules: [String]
    public let titleRules: [TitleRule]
    var layout: TabLayout?
    var slots: [SlotName]?
    var group: TabGroup?

    struct SlotName: Codable, Equatable {
        let bundleID: String
        let number: Int
        var area: Int?
    }
}

struct Joined: Codable, Equatable {
    let tab: TabID
    let order: Int
}

public struct Workspaces: Codable, Equatable {
    public private(set) var strips: [Strip] = []
    public private(set) var focusedDisplay: DisplayID = ""
    public private(set) var windows: [WindowID: TabID] = [:]
    public private(set) var recent: [WindowID] = []
    public private(set) var appRules: [String: TabID] = [:]
    public private(set) var titleRules: [TitleRule] = []
    public private(set) var stayPut: Set<String> = []
    public private(set) var closed: [ClosedTab] = []
    private var layouts: [TabID: TabLayout]?
    private var others: [DisplayID: Tab]?
    private var beforeOther: [DisplayID: TabID]?
    private var displaced: [WindowID: DisplayID]?
    private var othersToShow: Set<DisplayID>?
    private var slots: [String: [WindowSlot]]?
    private var salt: String?
    private var joined: [WindowID: Joined]?
    private var hasEvenDefault: Bool?
    private var savedSettings: Preferences?
    private var floatingApps: Set<String>?
    private var floatPlaces: [FloatPlace]?
    private var groups: [GroupID: TabGroup]?
    public private(set) var desktops: Set<DisplayID> = []
    private var visitors: Set<WindowID> = []

    private enum CodingKeys: String, CodingKey {
        case strips, focusedDisplay, windows, recent, appRules, titleRules, stayPut, closed
        case layouts, others, beforeOther, displaced, othersToShow, slots, salt, joined, hasEvenDefault
        case savedSettings, floatingApps, floatPlaces, groups
    }

    public static let finder = "com.apple.finder"

    static let closedLimit = 25

    public internal(set) var settings: Preferences {
        get { savedSettings ?? Preferences() }
        set { savedSettings = newValue }
    }

    public init(displays: [DisplayID]) {
        hasEvenDefault = true
        showDisplays(displays)
    }

    mutating func switchToEvenDefaultOnce() {
        guard hasEvenDefault != true else { return }
        hasEvenDefault = true
        layouts = layouts?.mapValues(Self.evenInsteadOfFree)
        for index in closed.indices { closed[index].layout = closed[index].layout.map(Self.evenInsteadOfFree) }
    }

    private static func evenInsteadOfFree(_ layout: TabLayout) -> TabLayout {
        var layout = layout
        if layout.kind == .free { layout.kind = .even }
        return layout
    }

    public func layout(of tab: TabID) -> TabLayout {
        isOther(tab) ? TabLayout(kind: .free) : layouts?[tab] ?? TabLayout(kind: .even)
    }

    mutating func removeLayoutsOfOthers() -> Set<WindowID> {
        var windows: Set<WindowID> = []
        for tab in (others ?? [:]).values {
            if let old = layouts?.removeValue(forKey: tab.id) { windows.formUnion(old.slots.joined()) }
        }
        return windows
    }

    mutating func setLayout(_ layout: TabLayout, of tab: TabID) {
        guard !isOther(tab) else { return }
        var all = layouts ?? [:]
        all[tab] = layout
        layouts = all
    }

    public func group(_ id: GroupID) -> TabGroup? { groups?[id] }
    var allGroups: [TabGroup] { (groups ?? [:]).values.sorted { $0.id.uuidString < $1.id.uuidString } }

    mutating func saveGroup(_ group: TabGroup) { groups = (groups ?? [:]).merging([group.id: group]) { $1 } }
    mutating func editGroup(_ id: GroupID, _ change: (inout TabGroup) -> Void) {
        guard var group = groups?[id] else { return }
        change(&group)
        groups?[id] = group
    }
    mutating func editTab(_ id: TabID, _ change: (inout Tab) -> Void) { edit(id, change) }

    mutating func tidyGroups() {
        var home: [GroupID: DisplayID] = [:]
        for s in strips.indices {
            let display = strips[s].display
            var copies: [GroupID: GroupID] = [:]
            for t in strips[s].tabs.indices {
                guard let id = strips[s].tabs[t].group else { continue }
                if let copy = copies[id] {
                    strips[s].tabs[t].group = copy
                } else if groups?[id] == nil {
                    strips[s].tabs[t].group = nil
                } else if home[id] == nil {
                    home[id] = display
                    copies[id] = id
                } else {
                    var copy = TabGroup(color: groups![id]!.color)
                    copy.name = groups![id]!.name
                    copy.icon = groups![id]!.icon
                    saveGroup(copy)
                    home[copy.id] = display
                    copies[id] = copy.id
                    strips[s].tabs[t].group = copy.id
                }
            }
            var ordered: [Tab] = []
            var done: Set<GroupID> = []
            for tab in strips[s].tabs {
                guard let id = tab.group else { ordered.append(tab); continue }
                if done.insert(id).inserted { ordered += strips[s].tabs.filter { $0.group == id } }
            }
            strips[s].tabs = ordered
            if let id = strips[s].tabs.first(where: { $0.id == strips[s].activeID })?.group {
                groups?[id]?.isCollapsed = false
                groups?[id]?.lastUsed = strips[s].activeID
            }
        }
        groups = groups?.filter { home[$0.key] != nil }
    }

    mutating func place(_ id: TabID, at spot: TabSpot) {
        guard let s = strips.firstIndex(where: { $0.index(of: id) != nil }), let from = strips[s].index(of: id) else { return }
        var moved = strips[s].tabs.remove(at: from)
        moved.group = strips[s].tabs.contains { $0.group == spot.group } || moved.group == spot.group ? spot.group : nil
        strips[s].tabs.insert(moved, at: min(max(spot.index, 0), strips[s].tabs.count))
        tidyGroups()
    }

    mutating func moveGroup(_ id: GroupID, to index: Int) {
        guard let s = strips.firstIndex(where: { $0.tabs.contains { $0.group == id } }) else { return }
        let members = strips[s].tabs.filter { $0.group == id }
        var others = strips[s].tabs.filter { $0.group != id }
        var index = min(max(index, 0), others.count)
        while index > 0, index < others.count, let group = others[index].group, others[index - 1].group == group { index += 1 }
        others.insert(contentsOf: members, at: index)
        strips[s].tabs = others
    }

    mutating func moveGroup(_ id: GroupID, toDisplay display: DisplayID) {
        guard let source = strips.firstIndex(where: { $0.tabs.contains { $0.group == id } }),
              let target = strips.firstIndex(where: { $0.display == display }), source != target else { return }
        let members = strips[source].tabs.filter { $0.group == id }.map(\.id)
        let active = members.contains(strips[source].activeID) ? strips[source].activeID : members[0]
        for member in members {
            var moved = detach(member, from: source)
            moved.away = nil
            strips[target].tabs.append(moved)
        }
        select(active)
        tidyGroups()
    }

    private mutating func freshTab() -> Tab {
        let tab = Tab()
        setLayout(settings.newTabLayout, of: tab.id)
        return tab
    }

    public var focusedStrip: Strip? { strip(on: focusedDisplay) ?? strips.first }
    public func strip(on display: DisplayID) -> Strip? { strips.first { $0.display == display } }
    public func strip(holding tab: TabID) -> Strip? { strips.first { holds($0, tab) } }
    public func tab(_ id: TabID) -> Tab? {
        guard let strip = strip(holding: id) else { return nil }
        return strip.tabs.first { $0.id == id } ?? others?[strip.display]
    }

    private func holds(_ strip: Strip, _ tab: TabID) -> Bool { strip.index(of: tab) != nil || others?[strip.display]?.id == tab }

    public func other(on display: DisplayID) -> Tab? { others?[display] }
    public func isOther(_ tab: TabID) -> Bool { others?.values.contains { $0.id == tab } ?? false }

    public func showsOther(on display: DisplayID) -> Bool {
        guard let other = other(on: display) else { return false }
        return strip(on: display)?.activeID == other.id || windows.values.contains(other.id)
    }

    public var allTabs: [TabID] { strips.flatMap { $0.tabs.map(\.id) + [other(on: $0.display)?.id].compactMap { $0 } } }

    public func currentTab(on display: DisplayID) -> TabID? {
        guard let strip = strip(on: display) else { return nil }
        if strip.index(of: strip.activeID) != nil { return strip.activeID }
        if let before = beforeOther?[display], strip.index(of: before) != nil { return before }
        return strip.tabs.last?.id
    }

    mutating func leaveOther(on display: DisplayID) {
        guard let s = strips.firstIndex(where: { $0.display == display }), isOther(strips[s].activeID),
              let tab = currentTab(on: display) else { return }
        strips[s].activeID = tab
        dropVisitors()
        tidyGroups()
    }

    mutating func show(_ id: TabID) {
        guard let holder = strip(holding: id), let s = strips.firstIndex(of: holder) else { return }
        if isOther(id), !isOther(holder.activeID) {
            beforeOther = (beforeOther ?? [:]).merging([holder.display: holder.activeID]) { $1 }
        }
        let left = group(of: holder.activeID)?.id
        let entered = group(of: id)?.id
        strips[s].activeID = id
        dropVisitors()
        if let entered {
            editGroup(entered) {
                $0.isCollapsed = false
                $0.lastUsed = id
            }
        }
        if let left, left != entered, settings.autoCollapsesGroups, hasVisibleTab(outside: left, in: strips[s]) {
            editGroup(left) { $0.isCollapsed = true }
        }
    }

    mutating func setDesktop(_ isShown: Bool, on display: DisplayID) {
        guard strip(on: display) != nil else { return }
        if isShown {
            visitors = visitors.filter { windows[$0].flatMap(strip(holding:))?.display != display }
            desktops.insert(display)
        } else {
            desktops.remove(display)
            focusedDisplay = display
            dropVisitors()
        }
    }

    mutating func showOverCurrent(_ window: WindowID) {
        if !isVisible(window) { visitors.insert(window) }
    }

    mutating func dropVisitors() {
        visitors = visitors.filter { window in
            guard let strip = windows[window].flatMap(strip(holding:)) else { return false }
            return desktops.contains(strip.display) || isOther(strip.activeID)
        }
    }

    public func slots(for bundleID: String) -> [WindowSlot] { slots?[bundleID] ?? [] }
    public func slot(of window: WindowID) -> (bundleID: String, slot: WindowSlot)? {
        for (bundleID, list) in slots ?? [:] {
            if let slot = list.first(where: { $0.window == window }) { return (bundleID, slot) }
        }
        return nil
    }
    public func assignedApps(to tab: TabID) -> [String] {
        let all = appRules.filter { $0.value == tab }.map(\.key) + titleRules.filter { $0.tab == tab }.map(\.bundleID)
            + slottedApps.filter { slots(for: $0).contains { $0.tab == tab } }
        return Set(all).sorted()
    }

    public var slottedApps: [String] { (slots ?? [:]).keys.sorted() }
    public func isAssigned(_ bundleID: String) -> Bool { appRules[bundleID] != nil || !slots(for: bundleID).isEmpty }

    private mutating func editSlots(_ change: (String, inout WindowSlot) -> Void) {
        guard var all = slots else { return }
        for (bundleID, list) in all {
            all[bundleID] = list.map { slot in
                var slot = slot
                change(bundleID, &slot)
                return slot
            }
        }
        slots = all
    }

    private mutating func forgetClosedSlot(_ bundleID: String, _ number: Int) {
        for index in closed.indices { closed[index].slots?.removeAll { $0.bundleID == bundleID && $0.number == number } }
    }

    @discardableResult
    mutating func setSlot(_ window: WindowID, of bundleID: String, to tab: TabID) -> Int {
        guard let slot = slots(for: bundleID).first(where: { $0.window == window }) else {
            return addSlot(of: bundleID, to: tab, window: window)
        }
        moveSlot(slot.number, of: bundleID, to: tab)
        return slot.number
    }

    @discardableResult
    mutating func addSlot(of bundleID: String, to tab: TabID, number: Int? = nil) -> Int? {
        guard bundleID != Self.finder, self.tab(tab) != nil, !isOther(tab) else { return nil }
        return addSlot(of: bundleID, to: tab, window: nil, number: number)
    }

    private mutating func addSlot(of bundleID: String, to tab: TabID, window: WindowID?, number wanted: Int? = nil) -> Int {
        var list = slots(for: bundleID)
        let number = wanted ?? (1...).first { candidate in !list.contains { $0.number == candidate } }!
        list.append(WindowSlot(number: number, tab: tab, window: window))
        slots = (slots ?? [:]).merging([bundleID: list.sorted { $0.number < $1.number }]) { $1 }
        forgetClosedSlot(bundleID, number)
        return number
    }

    mutating func giveSlot(_ number: Int, of bundleID: String, to window: WindowID, in tab: TabID) {
        if let own = slots(for: bundleID).first(where: { $0.window == window }), own.number != number { removeSlot(own.number, of: bundleID) }
        guard slots(for: bundleID).contains(where: { $0.number == number }) else {
            _ = addSlot(of: bundleID, to: tab, window: window, number: number)
            return
        }
        fillSlots(of: bundleID, [number: window])
        moveSlot(number, of: bundleID, to: tab)
    }

    mutating func moveSlot(_ number: Int, of bundleID: String, to tab: TabID) {
        editSlots { if $0 == bundleID && $1.number == number { $1.move(to: tab) } }
        forgetClosedSlot(bundleID, number)
    }

    mutating func setArea(_ area: Int?, ofSlot number: Int, of bundleID: String) {
        editSlots { if $0 == bundleID && $1.number == number { $1.area = area } }
    }

    func areas(in tab: TabID) -> [WindowID: Int] {
        var areas: [WindowID: Int] = [:]
        for list in (slots ?? [:]).values {
            for slot in list where slot.tab == tab { if let window = slot.window { areas[window] = slot.area } }
        }
        return areas
    }

    mutating func removeSlot(_ number: Int, of bundleID: String) {
        let left = slots(for: bundleID).filter { $0.number != number }
        slots?[bundleID] = left.isEmpty ? nil : left
        forgetClosedSlot(bundleID, number)
    }

    mutating func fillSlots(of bundleID: String, _ matches: [Int: WindowID]) {
        editSlots { if $0 == bundleID, let window = matches[$1.number] { $1.window = window } }
    }

    mutating func freeSlot(of window: WindowID, leaving last: Fingerprint? = nil) {
        editSlots { _, slot in
            guard slot.window == window else { return }
            slot.window = nil
            slot.last = last ?? slot.last
        }
    }

    mutating func forgetWindows(except known: Set<WindowID>) {
        joined = joined?.filter { known.contains($0.key) }
        displaced = displaced?.filter { known.contains($0.key) }
        editSlots { _, slot in if let window = slot.window, !known.contains(window) { slot.window = nil } }
    }

    mutating func remember(_ last: Fingerprint, for window: WindowID) {
        editSlots { _, slot in if slot.window == window { slot.last = last } }
    }

    func titleHash(_ title: String?) -> String? { salt.flatMap { Fingerprint.hash(title, salt: $0) } }
    public func isActive(_ tab: TabID) -> Bool { strips.contains { $0.activeID == tab } }
    public func isVisible(_ window: WindowID) -> Bool {
        guard let tab = windows[window], let strip = strip(holding: tab) else { return false }
        return visitors.contains(window) || strip.activeID == tab && !desktops.contains(strip.display)
    }
    public func display(of window: WindowID) -> DisplayID? { windows[window].flatMap(strip(holding:))?.display }
    public func windows(in tab: TabID) -> [WindowID] { windows.filter { $0.value == tab }.keys.sorted() }

    public func mostRecent(in tab: TabID, where eligible: (WindowID) -> Bool = { _ in true }) -> WindowID? {
        recent.first { windows[$0] == tab && eligible($0) }
            ?? windows(in: tab).first(where: eligible)
    }

    @discardableResult
    mutating func addTab(on display: DisplayID? = nil, after neighbor: TabID? = nil,
                                copying source: TabID? = nil, selecting: Bool = true) -> TabID? {
        let target = neighbor.flatMap { strip(holding: $0)?.display } ?? display ?? focusedStrip?.display
        guard let s = strips.firstIndex(where: { $0.display == target }) else { return nil }
        let look = source.flatMap { isOther($0) ? nil : tab($0) }
        var new = Tab(name: look?.name ?? "New Tab", color: look?.color, icon: look?.icon)
        new.group = neighbor.flatMap { tab($0)?.group }
        let index = neighbor.flatMap { strips[s].index(of: $0) }.map { $0 + 1 } ?? strips[s].tabs.count
        strips[s].tabs.insert(new, at: index)
        setLayout(settings.newTabLayout, of: new.id)
        if selecting { select(new.id) }
        return new.id
    }

    mutating func select(_ id: TabID) {
        guard let display = strip(holding: id)?.display else { return }
        desktops.remove(display)
        show(id)
        focusedDisplay = display
    }

    public func tabAt(position: Int) -> TabID? {
        guard let tabs = focusedStrip?.tabs.filter({ isVisibleInStrip($0.id) }), tabs.indices.contains(position - 1) else { return nil }
        return tabs[position - 1].id
    }

    public var lastTab: TabID? { focusedStrip.flatMap { reachableTabs(on: $0).last } }

    private func reachableTabs(on strip: Strip) -> [TabID] {
        strip.tabs.map(\.id).filter(isVisibleInStrip) + (showsOther(on: strip.display) ? [other(on: strip.display)!.id] : [])
    }

    public func tab(offsetFromActive offset: Int) -> TabID? {
        guard let strip = focusedStrip else { return nil }
        let tabs = reachableTabs(on: strip)
        let index = tabs.firstIndex(of: strip.activeID) ?? 0
        return tabs[((index + offset) % tabs.count + tabs.count) % tabs.count]
    }

    mutating func rename(_ id: TabID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        edit(id) { $0.name = trimmed.isEmpty ? Tab.defaultName : trimmed }
    }

    mutating func setColor(_ color: TabColor?, for id: TabID) { edit(id) { $0.color = color } }
    mutating func setIcon(_ icon: String?, for id: TabID) { edit(id) { $0.icon = icon } }

    private mutating func edit(_ id: TabID, _ change: (inout Tab) -> Void) {
        for s in strips.indices {
            if let t = strips[s].index(of: id) { change(&strips[s].tabs[t]) }
        }
    }

    mutating func nudge(_ id: TabID, by offset: Int) {
        guard let strip = strip(holding: id), let index = strip.index(of: id) else { return }
        let step = offset < 0 ? -1 : 1
        let own = strip.tabs[index].group
        let next = strip.tabs.indices.contains(index + step) ? strip.tabs[index + step] : nil
        if own != nil && next?.group != own { return place(id, at: TabSpot(index: index)) }
        guard let next else { return }
        guard let group = next.group, own == nil else { return place(id, at: TabSpot(index: index + step, group: own)) }
        if self.group(group)?.isCollapsed == true {
            place(id, at: TabSpot(index: index + step * members(of: group).count))
        } else {
            place(id, at: TabSpot(index: index, group: group))
        }
    }

    mutating func moveTab(_ id: TabID, toDisplay display: DisplayID) {
        guard let source = strips.firstIndex(where: { $0.index(of: id) != nil }),
              let target = strips.firstIndex(where: { $0.display == display }), source != target else { return }
        var moved = detach(id, from: source)
        moved.away = nil
        moved.group = nil
        strips[target].tabs.append(moved)
        select(id)
        tidyGroups()
    }

    private mutating func detach(_ id: TabID, from s: Int) -> Tab {
        let index = strips[s].index(of: id)!
        let removed = strips[s].tabs.remove(at: index)
        if strips[s].tabs.isEmpty { strips[s].tabs = [freshTab()] }
        if !holds(strips[s], strips[s].activeID) {
            strips[s].activeID = strips[s].tabs[min(index, strips[s].tabs.count - 1)].id
        }
        return removed
    }

    public func canClose(_ id: TabID) -> Bool { !isOther(id) && (strip(holding: id)?.tabs.count ?? 0) > 1 }

    @discardableResult
    mutating func close(_ id: TabID, into destination: TabID? = nil) -> Bool {
        guard canClose(id), let s = strips.firstIndex(where: { $0.index(of: id) != nil }),
              let index = strips[s].index(of: id) else { return false }
        let neighbor = destination ?? nearestVisible(to: index, in: strips[s], where: { _ in true })
            ?? strips[s].tabs[index + 1 < strips[s].tabs.count ? index + 1 : index - 1].id
        guard neighbor != id else { return false }
        let moving = windows(in: id).sorted { (joinOrder($0), $0) < (joinOrder($1), $1) }
        closed.append(ClosedTab(tab: strips[s].tabs[index], display: strips[s].display, index: index, windows: moving,
                                appRules: appRules.filter { $0.value == id }.keys.sorted(),
                                titleRules: titleRules.filter { $0.tab == id }, layout: layout(of: id),
                                slots: slottedApps.flatMap { app in
                                    slots(for: app).filter { $0.tab == id }.map { .init(bundleID: app, number: $0.number, area: $0.area) }
                                }, group: group(of: id)))
        editSlots { _, slot in if slot.tab == id { slot.move(to: neighbor) } }
        if beforeOther?[strips[s].display] == id { beforeOther?[strips[s].display] = neighbor }
        layouts?[id] = nil
        if closed.count > Self.closedLimit { closed.removeFirst() }
        appRules = appRules.filter { $0.value != id }
        titleRules.removeAll { $0.tab == id }
        for window in moving { assign(window, to: neighbor) }
        let wasActive = strips[s].activeID == id
        strips[s].tabs.remove(at: index)
        if wasActive { strips[s].activeID = neighbor }
        tidyGroups()
        return true
    }

    mutating func rememberColor(_ color: TabColor) { settings.remember(color) }

    mutating func forgetClosed(_ group: GroupID) {
        for index in closed.indices where closed[index].group?.id == group { closed[index].group = nil }
    }

    mutating func closeOthers(keeping id: TabID) {
        guard !isOther(id), let strip = strip(holding: id) else { return }
        for tab in strip.tabs where tab.id != id { close(tab.id, into: id) }
    }

    mutating func closeToRight(of id: TabID) {
        guard let strip = strip(holding: id), let index = strip.index(of: id) else { return }
        for tab in strip.tabs[(index + 1)...] { close(tab.id, into: id) }
    }

    @discardableResult
    mutating func reopen() -> TabID? {
        guard !strips.isEmpty, let last = closed.popLast() else { return nil }
        if var group = last.group, self.group(group.id) == nil {
            group.isCollapsed = false
            saveGroup(group)
        }
        let mates = last.tab.group.map { group in strips.firstIndex { $0.tabs.contains { $0.group == group } } } ?? nil
        let s = mates ?? strips.firstIndex { $0.display == last.display }
            ?? strips.firstIndex { $0.display == focusedDisplay } ?? 0
        var index = min(last.index, strips[s].tabs.count)
        if mates != nil {
            let places = strips[s].tabs.indices.filter { strips[s].tabs[$0].group == last.tab.group }
            index = min(max(index, places.first!), places.last! + 1)
        }
        strips[s].tabs.insert(last.tab, at: index)
        tidyGroups()
        if let layout = last.layout { setLayout(layout, of: last.tab.id) }
        for window in last.windows where windows[window] != nil { assign(window, to: last.tab.id) }
        editSlots { bundleID, slot in
            guard let old = last.slots?.first(where: { $0.bundleID == bundleID && $0.number == slot.number }) else { return }
            slot.tab = last.tab.id
            slot.area = old.area
        }
        for bundleID in last.appRules where appRules[bundleID] == nil { appRules[bundleID] = last.tab.id }
        for rule in last.titleRules
        where !titleRules.contains(where: { $0.bundleID == rule.bundleID && $0.contains == rule.contains }) {
            titleRules.append(rule)
        }
        select(last.tab.id)
        return last.tab.id
    }

    mutating func assign(_ window: WindowID, to tab: TabID) {
        windows[window] = tab
        guard joined?[window]?.tab != tab else { return }
        let next = (joined?.values.map(\.order).max() ?? 0) + 1
        joined = (joined ?? [:]).merging([window: Joined(tab: tab, order: next)]) { $1 }
    }

    public func joinOrder(_ window: WindowID) -> Int { joined?[window]?.order ?? Int.max }

    mutating func moveByHand(_ window: WindowID, to tab: TabID) {
        assign(window, to: tab)
        displaced?[window] = nil
        visitors.remove(window)
        for index in closed.indices { closed[index].windows.removeAll { $0 == window } }
    }

    mutating func forget(_ window: WindowID) {
        windows[window] = nil
        joined?[window] = nil
        displaced?[window] = nil
        visitors.remove(window)
        freeSlot(of: window)
        recent.removeAll { $0 == window }
        for index in closed.indices { closed[index].windows.removeAll { $0 == window } }
    }

    mutating func touch(_ window: WindowID) {
        recent.removeAll { $0 == window }
        recent.insert(window, at: 0)
        if let tab = windows[window], let strip = strip(holding: tab) { focusedDisplay = strip.display }
    }

    mutating func detachWindows() -> [WindowID: TabID] {
        defer { windows = [:] }
        return windows
    }

    mutating func setAppRule(_ bundleID: String, tab: TabID?) {
        if bundleID != Self.finder && !(tab.map(isOther) ?? false) { appRules[bundleID] = tab }
    }

    mutating func setStayPut(_ bundleID: String, _ value: Bool) {
        if value { stayPut.insert(bundleID) } else { stayPut.remove(bundleID) }
    }

    mutating func addTitleRule(bundleID: String, contains text: String, tab: TabID) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, bundleID != Self.finder, !isOther(tab) else { return }
        func isSame(_ rule: TitleRule) -> Bool { rule.bundleID == bundleID && rule.contains.caseInsensitiveCompare(text) == .orderedSame }
        let old = titleRules.first(where: isSame)
        titleRules.removeAll(where: isSame)
        titleRules.append(TitleRule(bundleID: bundleID, contains: text, tab: tab, floats: old?.floats, area: old?.tab == tab ? old?.area : nil))
    }

    mutating func removeTitleRule(_ rule: TitleRule) { titleRules.removeAll { $0 == rule } }

    mutating func moveTitleRule(_ bundleID: String, contains text: String, to tab: TabID) {
        guard !isOther(tab), let index = titleRules.firstIndex(where: { $0.bundleID == bundleID && $0.contains == text }) else { return }
        if titleRules[index].tab != tab { titleRules[index].area = nil }
        titleRules[index].tab = tab
    }

    mutating func setArea(_ area: Int?, ofTitleRule text: String, for bundleID: String) {
        for index in titleRules.indices where titleRules[index].bundleID == bundleID && titleRules[index].contains == text { titleRules[index].area = area }
    }

    func rule(for bundleID: String, title: String?, window: WindowID) -> AppRule {
        if let rule = titleRule(for: bundleID, title: title) { return .title(bundleID, contains: rule.contains) }
        if let slot = slots(for: bundleID).first(where: { $0.window == window }) { return .window(bundleID, number: slot.number) }
        return .all(bundleID)
    }

    public func floats(_ rule: AppRule) -> Bool {
        let everyWindow = floatingApps?.contains(rule.bundleID) ?? false
        switch rule {
        case .all: return everyWindow
        case .window(let bundleID, let number): return slots(for: bundleID).first { $0.number == number }?.floats ?? everyWindow
        case .title(let bundleID, let text):
            return titleRules.first { $0.bundleID == bundleID && $0.contains == text }?.floats ?? everyWindow
        }
    }

    mutating func setFloats(_ rule: AppRule, _ value: Bool) {
        guard rule.bundleID != Self.finder else { return }
        let everyWindow = floats(.all(rule.bundleID))
        switch rule {
        case .all(let bundleID):
            var apps = floatingApps ?? []
            if value { apps.insert(bundleID) } else { apps.remove(bundleID) }
            floatingApps = apps
            editSlots { if $0 == bundleID { $1.floats = nil } }
            for index in titleRules.indices where titleRules[index].bundleID == bundleID { titleRules[index].floats = nil }
        case .window(let bundleID, let number):
            editSlots { if $0 == bundleID && $1.number == number { $1.floats = value == everyWindow ? nil : value } }
        case .title(let bundleID, let text):
            for index in titleRules.indices where titleRules[index].bundleID == bundleID && titleRules[index].contains == text {
                titleRules[index].floats = value == everyWindow ? nil : value
            }
        }
    }

    func floatPlace(_ rule: AppRule, in tab: TabID, setup: String) -> CGRect? {
        floatPlaces?.first { $0.rule == rule.key && $0.tab == tab && $0.setup == setup }?.frame
    }

    mutating func rememberFloatPlace(_ frame: CGRect, _ rule: AppRule, in tab: TabID, setup: String) {
        var places = floatPlaces ?? []
        places.removeAll { $0.rule == rule.key && $0.tab == tab && $0.setup == setup || !isKept($0.tab) }
        places.append(FloatPlace(rule: rule.key, tab: tab, setup: setup, frame: frame))
        floatPlaces = places
    }

    mutating func forgetFloatPlaces(of rule: AppRule) { floatPlaces?.removeAll { $0.rule == rule.key } }

    private func isKept(_ tab: TabID) -> Bool { self.tab(tab) != nil || closed.contains { $0.tab.id == tab } }

    public var rules: [RuleRow] {
        let apps = Set(appRules.keys).union(floatingApps ?? []).union(slottedApps).union(titleRules.map(\.bundleID))
        return apps.sorted().flatMap { bundleID -> [RuleRow] in
            func row(_ rule: AppRule, _ tab: TabID?, area: Int? = nil) -> RuleRow {
                RuleRow(rule: rule, tab: tab, floats: floats(rule), switches: !stayPut.contains(bundleID), area: area)
            }
            let every = appRules[bundleID] != nil || floats(.all(bundleID)) ? [row(.all(bundleID), appRules[bundleID])] : []
            return every + slots(for: bundleID).map { row(.window(bundleID, number: $0.number), $0.tab, area: $0.area) }
                + titleRules.filter { $0.bundleID == bundleID }.map { row(.title(bundleID, contains: $0.contains), $0.tab, area: $0.area) }
        }
    }

    func staysPut(_ bundleID: String, in tab: TabID) -> Bool {
        stayPut.contains(bundleID) || !settings.switchesToOpenedApps && assignedApps(to: tab).contains(bundleID)
    }

    public func titleRule(for bundleID: String, title: String?) -> TitleRule? {
        guard let title, bundleID != Self.finder else { return nil }
        return titleRules.first { $0.bundleID == bundleID && title.range(of: $0.contains, options: .caseInsensitive) != nil }
    }

    public func home(for bundleID: String, title: String?) -> TabID? {
        bundleID == Self.finder ? nil : titleRule(for: bundleID, title: title)?.tab ?? appRules[bundleID]
    }

    func isClaimed(_ tab: TabID) -> Bool {
        appRules.values.contains(tab) || titleRules.contains { $0.tab == tab }
            || (slots ?? [:]).values.contains { $0.contains { $0.tab == tab } }
    }

    private func isUntouched(_ tab: Tab) -> Bool {
        !tab.hasOwnName && tab.group == nil && tab.color == nil && tab.icon == nil && !windows.values.contains(tab.id)
            && !isClaimed(tab.id)
    }

    mutating func showDisplays(_ present: [DisplayID]) {
        guard let main = present.first else { return }
        if salt == nil { salt = UUID().uuidString }
        let currentTabs = Dictionary(uniqueKeysWithValues: strips.map { ($0.display, currentTab(on: $0.display)) })
        let leaving = strips.filter { !present.contains($0.display) }
        var staying = strips.filter { present.contains($0.display) }

        for display in present where !staying.contains(where: { $0.display == display }) {
            var returning: [Tab] = []
            for s in staying.indices {
                for t in staying[s].tabs.indices where staying[s].tabs[t].away == nil {
                    guard let group = staying[s].tabs[t].group,
                          let mate = staying[s].tabs.last(where: { $0.group == group && $0.away?.display == display })?.away else { continue }
                    staying[s].tabs[t].away = Away(display: display, index: mate.index, wasActive: false)
                }
            }
            for s in staying.indices {
                returning += staying[s].tabs.filter { $0.away?.display == display }
                staying[s].tabs.removeAll { $0.away?.display == display }
            }
            var orphans: [Tab] = []
            for strip in leaving { orphans += strip.tabs.filter { $0.away?.display == display } }
            returning += orphans
            returning = returning.enumerated().sorted { ($0.element.away!.index, $0.offset) < ($1.element.away!.index, $1.offset) }.map(\.element)
            let active = returning.first { $0.away!.wasActive }?.id
            for index in returning.indices { returning[index].away = nil }
            if returning.isEmpty { returning = [strips.isEmpty ? Tab() : freshTab()] }
            var strip = Strip(display: display, tabs: returning)
            if let active { strip.activeID = active }
            staying.append(strip)
        }

        let returned = Set(staying.flatMap(\.tabs).map(\.id))
        let host = staying.firstIndex { $0.display == main }!
        for strip in leaving {
            if strip.tabs.count == 1, isUntouched(strip.tabs[0]) { continue }
            for (index, tab) in strip.tabs.enumerated() where !returned.contains(tab.id) {
                var tab = tab
                if tab.away == nil {
                    tab.away = Away(display: strip.display, index: index, wasActive: currentTabs[strip.display] == tab.id)
                }
                staying[host].tabs.append(tab)
            }
        }
        for s in staying.indices {
            if staying[s].tabs.isEmpty { staying[s].tabs = [freshTab()] }
            if !holds(staying[s], staying[s].activeID) { staying[s].activeID = staying[s].tabs[0].id }
        }
        strips = present.compactMap { display in staying.first { $0.display == display } }
        if !present.contains(focusedDisplay) { focusedDisplay = main }
        gatherOthers(present, leaving: leaving, main: main)
        desktops.formIntersection(present)
        dropVisitors()
        tidyGroups()
    }

    private mutating func gatherOthers(_ present: [DisplayID], leaving: [Strip], main: DisplayID) {
        var tabs = others ?? [:]
        for display in present where tabs[display] == nil { tabs[display] = Tab(name: "Other", icon: "tray.full.fill") }
        others = tabs
        var toShow = othersToShow ?? []
        for strip in leaving where strip.activeID == tabs[strip.display]?.id { toShow.insert(strip.display) }

        for (display, tab) in tabs {
            for window in windows(in: tab.id).sorted(by: { joinOrder($0) < joinOrder($1) }) {
                let home = displaced?[window] ?? display
                if present.contains(home) {
                    assign(window, to: tabs[home]!.id)
                    displaced?[window] = nil
                } else {
                    if !present.contains(display) { assign(window, to: tabs[main]!.id) }
                    displaced = (displaced ?? [:]).merging([window: home]) { $1 }
                }
            }
        }
        for display in present where toShow.remove(display) != nil {
            if let tab = tabs[display], windows.values.contains(tab.id) { show(tab.id) }
        }
        othersToShow = toShow
    }
}

extension Workspaces {
    func putBack(_ before: Workspaces, changedTo after: Workspaces) -> Workspaces {
        var old = before
        old.settings = before.settings.keepingPersonalChoices(of: settings)
        old.showDisplays(strips.map(\.display))
        for strip in strips where strip.activeID != after.strip(on: strip.display)?.activeID && old.strip(on: strip.display)?.index(of: strip.activeID) != nil {
            old.show(strip.activeID)
        }
        if focusedDisplay != after.focusedDisplay { old.focusedDisplay = focusedDisplay }
        for window in old.windows.keys where windows[window] == nil { old.forget(window) }
        for (window, tab) in windows where old.windows[window] == nil {
            if let home = old.tab(tab) != nil ? tab : old.other(on: old.focusedDisplay)?.id { old.assign(window, to: home) }
        }
        old.recent = recent
        old.desktops = desktops
        old.visitors = visitors
        old.dropVisitors()
        return old
    }

    mutating func replaceTabs(_ places: [(display: DisplayID, tabs: [(tab: Tab, layout: TabLayout)])], groups new: [TabGroup]) {
        let replaced = Set(places.map(\.display))
        let wanted = Set(places.flatMap { $0.tabs.map(\.tab.id) })
        new.forEach { saveGroup($0) }
        for s in strips.indices where !replaced.contains(strips[s].display) { strips[s].tabs.removeAll { wanted.contains($0.id) } }
        for place in places {
            guard let s = strips.firstIndex(where: { $0.display == place.display }) else { continue }
            strips[s].tabs = place.tabs.map(\.tab)
            place.tabs.forEach { setLayout($0.layout, of: $0.tab.id) }
        }
        for s in strips.indices {
            if strips[s].tabs.isEmpty { strips[s].tabs = [freshTab()] }
            if !holds(strips[s], strips[s].activeID) { strips[s].activeID = strips[s].tabs[0].id }
        }
        let kept = Set(allTabs)
        layouts = layouts?.filter { kept.contains($0.key) }
        beforeOther = beforeOther?.filter { kept.contains($0.value) }
        for (window, tab) in windows where !kept.contains(tab) {
            windows[window] = nil
            joined?[window] = nil
        }
        appRules = appRules.filter { kept.contains($0.value) }
        titleRules.removeAll { !kept.contains($0.tab) }
        slots = slots?.mapValues { $0.filter { kept.contains($0.tab) } }.filter { !$0.value.isEmpty }
        closed.removeAll { kept.contains($0.tab.id) }
        dropVisitors()
        tidyGroups()
    }

    mutating func replaceStayPut(_ apps: Set<String>) { stayPut = apps }

    mutating func replaceRules(_ rules: [(rule: AppRule, tab: TabID?, floats: Bool?, area: Int?)], staysPut: Set<String>) {
        let old = slots ?? [:]
        appRules = [:]
        titleRules = []
        slots = [:]
        floatingApps = []
        stayPut = staysPut
        for (rule, tab, floats, area) in rules {
            switch rule {
            case .all(let bundleID):
                if let tab { appRules[bundleID] = tab }
                if floats == true { floatingApps?.insert(bundleID) }
            case .window(let bundleID, let number):
                guard let tab, slots?[bundleID]?.contains(where: { $0.number == number }) != true else { continue }
                var slot = old[bundleID]?.first { $0.number == number } ?? WindowSlot(number: number, tab: tab)
                slot.tab = tab
                slot.area = area
                slots?[bundleID, default: []].append(slot)
                slots?[bundleID]?.sort { $0.number < $1.number }
            case .title(let bundleID, let text):
                if let tab { addTitleRule(bundleID: bundleID, contains: text, tab: tab) }
                setArea(area, ofTitleRule: text, for: bundleID)
            }
        }
        for (rule, _, floats, _) in rules {
            if case .all = rule { continue }
            if let floats { setFloats(rule, floats) }
        }
    }
}

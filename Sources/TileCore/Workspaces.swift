import CoreGraphics
import Foundation

public typealias WindowID = UInt32
public typealias TabID = UUID
public typealias DisplayID = String

public enum TabColor: String, Codable, CaseIterable {
    case gray, blue, red, yellow, green, pink, purple, cyan
}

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

    public init(id: TabID = TabID(), name: String = "New Tab", color: TabColor? = nil, icon: String? = nil) {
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

    public var activeIndex: Int { index(of: activeID) ?? 0 }
    public func index(of id: TabID) -> Int? { tabs.firstIndex { $0.id == id } }
}

public struct TitleRule: Codable, Equatable {
    public let bundleID: String
    public let contains: String
    public var tab: TabID
}

public struct ClosedTab: Codable, Equatable {
    public let tab: Tab
    public let display: DisplayID
    public let index: Int
    public var windows: [WindowID]
    public let appRules: [String]
    public let titleRules: [TitleRule]
    var layout: TabLayout?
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

    static let closedLimit = 25

    public init(displays: [DisplayID]) { showDisplays(displays) }

    public func layout(of tab: TabID) -> TabLayout { layouts?[tab] ?? TabLayout(kind: .free) }

    mutating func setLayout(_ layout: TabLayout, of tab: TabID) {
        var all = layouts ?? [:]
        all[tab] = layout
        layouts = all
    }

    private mutating func freshTab() -> Tab {
        let tab = Tab()
        setLayout(TabLayout(kind: .even), of: tab.id)
        return tab
    }

    public var focusedStrip: Strip? { strip(on: focusedDisplay) ?? strips.first }
    public func strip(on display: DisplayID) -> Strip? { strips.first { $0.display == display } }
    public func strip(holding tab: TabID) -> Strip? { strips.first { $0.index(of: tab) != nil } }
    public func tab(_ id: TabID) -> Tab? { strip(holding: id)?.tabs.first { $0.id == id } }
    public func isActive(_ tab: TabID) -> Bool { strips.contains { $0.activeID == tab } }
    public func isVisible(_ window: WindowID) -> Bool { windows[window].map(isActive) ?? false }
    public func windows(in tab: TabID) -> [WindowID] { windows.filter { $0.value == tab }.keys.sorted() }

    public func mostRecent(in tab: TabID, where eligible: (WindowID) -> Bool = { _ in true }) -> WindowID? {
        recent.first { windows[$0] == tab && eligible($0) }
            ?? windows(in: tab).first(where: eligible)
    }

    @discardableResult
    public mutating func addTab(on display: DisplayID? = nil, after neighbor: TabID? = nil,
                                copying source: TabID? = nil) -> TabID? {
        let target = neighbor.flatMap { strip(holding: $0)?.display } ?? display ?? focusedStrip?.display
        guard let s = strips.firstIndex(where: { $0.display == target }) else { return nil }
        let look = source.flatMap(tab)
        let new = Tab(name: look?.name ?? "New Tab", color: look?.color, icon: look?.icon)
        let index = neighbor.flatMap { strips[s].index(of: $0) }.map { $0 + 1 } ?? strips[s].tabs.count
        strips[s].tabs.insert(new, at: index)
        setLayout(TabLayout(kind: .even), of: new.id)
        select(new.id)
        return new.id
    }

    public mutating func select(_ id: TabID) {
        guard let s = strips.firstIndex(where: { $0.index(of: id) != nil }) else { return }
        strips[s].activeID = id
        focusedDisplay = strips[s].display
    }

    public func tabAt(position: Int) -> TabID? {
        guard let tabs = focusedStrip?.tabs, tabs.indices.contains(position - 1) else { return nil }
        return tabs[position - 1].id
    }

    public var lastTab: TabID? { focusedStrip?.tabs.last?.id }

    public func tab(offsetFromActive offset: Int) -> TabID? {
        guard let strip = focusedStrip else { return nil }
        let count = strip.tabs.count
        return strip.tabs[((strip.activeIndex + offset) % count + count) % count].id
    }

    public mutating func rename(_ id: TabID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        edit(id) { $0.name = trimmed }
    }

    public mutating func setColor(_ color: TabColor?, for id: TabID) { edit(id) { $0.color = color } }
    public mutating func setIcon(_ icon: String?, for id: TabID) { edit(id) { $0.icon = icon } }

    private mutating func edit(_ id: TabID, _ change: (inout Tab) -> Void) {
        for s in strips.indices {
            if let t = strips[s].index(of: id) { change(&strips[s].tabs[t]) }
        }
    }

    public mutating func reorder(_ id: TabID, to index: Int) {
        guard let s = strips.firstIndex(where: { $0.index(of: id) != nil }), let from = strips[s].index(of: id) else { return }
        let moved = strips[s].tabs.remove(at: from)
        strips[s].tabs.insert(moved, at: min(max(index, 0), strips[s].tabs.count))
    }

    public mutating func nudge(_ id: TabID, by offset: Int) {
        guard let index = strip(holding: id)?.index(of: id) else { return }
        reorder(id, to: index + offset)
    }

    public mutating func moveTab(_ id: TabID, toDisplay display: DisplayID) {
        guard let source = strips.firstIndex(where: { $0.index(of: id) != nil }),
              let target = strips.firstIndex(where: { $0.display == display }), source != target else { return }
        var moved = detach(id, from: source)
        moved.away = nil
        strips[target].tabs.append(moved)
        select(id)
    }

    private mutating func detach(_ id: TabID, from s: Int) -> Tab {
        let index = strips[s].index(of: id)!
        let removed = strips[s].tabs.remove(at: index)
        if strips[s].tabs.isEmpty { strips[s].tabs = [freshTab()] }
        if strips[s].index(of: strips[s].activeID) == nil {
            strips[s].activeID = strips[s].tabs[min(index, strips[s].tabs.count - 1)].id
        }
        return removed
    }

    public func canClose(_ id: TabID) -> Bool { (strip(holding: id)?.tabs.count ?? 0) > 1 }

    @discardableResult
    public mutating func close(_ id: TabID, into destination: TabID? = nil) -> Bool {
        guard canClose(id), let s = strips.firstIndex(where: { $0.index(of: id) != nil }),
              let index = strips[s].index(of: id) else { return false }
        let neighbor = destination ?? strips[s].tabs[index + 1 < strips[s].tabs.count ? index + 1 : index - 1].id
        guard neighbor != id else { return false }
        let moving = windows(in: id)
        closed.append(ClosedTab(tab: strips[s].tabs[index], display: strips[s].display, index: index, windows: moving,
                                appRules: appRules.filter { $0.value == id }.keys.sorted(),
                                titleRules: titleRules.filter { $0.tab == id }, layout: layout(of: id)))
        layouts?[id] = nil
        if closed.count > Self.closedLimit { closed.removeFirst() }
        appRules = appRules.filter { $0.value != id }
        titleRules.removeAll { $0.tab == id }
        for window in moving { windows[window] = neighbor }
        let wasActive = strips[s].activeID == id
        strips[s].tabs.remove(at: index)
        if wasActive { strips[s].activeID = neighbor }
        return true
    }

    public mutating func closeOthers(keeping id: TabID) {
        guard let strip = strip(holding: id) else { return }
        for tab in strip.tabs where tab.id != id { close(tab.id, into: id) }
    }

    public mutating func closeToRight(of id: TabID) {
        guard let strip = strip(holding: id), let index = strip.index(of: id) else { return }
        for tab in strip.tabs[(index + 1)...] { close(tab.id, into: id) }
    }

    @discardableResult
    public mutating func reopen() -> TabID? {
        guard !strips.isEmpty, let last = closed.popLast() else { return nil }
        let s = strips.firstIndex { $0.display == last.display }
            ?? strips.firstIndex { $0.display == focusedDisplay } ?? 0
        strips[s].tabs.insert(last.tab, at: min(last.index, strips[s].tabs.count))
        if let layout = last.layout { setLayout(layout, of: last.tab.id) }
        for window in last.windows where windows[window] != nil { windows[window] = last.tab.id }
        for bundleID in last.appRules where appRules[bundleID] == nil { appRules[bundleID] = last.tab.id }
        for rule in last.titleRules
        where !titleRules.contains(where: { $0.bundleID == rule.bundleID && $0.contains == rule.contains }) {
            titleRules.append(rule)
        }
        select(last.tab.id)
        return last.tab.id
    }

    public mutating func assign(_ window: WindowID, to tab: TabID) { windows[window] = tab }

    public mutating func moveByHand(_ window: WindowID, to tab: TabID) {
        assign(window, to: tab)
        for index in closed.indices { closed[index].windows.removeAll { $0 == window } }
    }

    public mutating func forget(_ window: WindowID) {
        windows[window] = nil
        recent.removeAll { $0 == window }
        for index in closed.indices { closed[index].windows.removeAll { $0 == window } }
    }

    public mutating func touch(_ window: WindowID) {
        recent.removeAll { $0 == window }
        recent.insert(window, at: 0)
        if let tab = windows[window], let strip = strip(holding: tab) { focusedDisplay = strip.display }
    }

    mutating func detachWindows() -> [WindowID: TabID] {
        defer { windows = [:] }
        return windows
    }

    public mutating func setAppRule(_ bundleID: String, tab: TabID?) { appRules[bundleID] = tab }

    public mutating func setStayPut(_ bundleID: String, _ value: Bool) {
        if value { stayPut.insert(bundleID) } else { stayPut.remove(bundleID) }
    }

    public mutating func addTitleRule(bundleID: String, contains text: String, tab: TabID) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        titleRules.removeAll { $0.bundleID == bundleID && $0.contains.caseInsensitiveCompare(text) == .orderedSame }
        titleRules.append(TitleRule(bundleID: bundleID, contains: text, tab: tab))
    }

    public mutating func removeTitleRule(_ rule: TitleRule) { titleRules.removeAll { $0 == rule } }

    public func titleRule(for bundleID: String, title: String?) -> TitleRule? {
        guard let title else { return nil }
        return titleRules.first { $0.bundleID == bundleID && title.range(of: $0.contains, options: .caseInsensitive) != nil }
    }

    public func home(for bundleID: String, title: String?) -> TabID? {
        titleRule(for: bundleID, title: title)?.tab ?? appRules[bundleID]
    }

    private func isUntouched(_ tab: Tab) -> Bool {
        tab.name == Tab().name && tab.color == nil && tab.icon == nil && !windows.values.contains(tab.id)
            && !appRules.values.contains(tab.id) && !titleRules.contains { $0.tab == tab.id }
    }

    public mutating func showDisplays(_ present: [DisplayID]) {
        guard let main = present.first else { return }
        let leaving = strips.filter { !present.contains($0.display) }
        var staying = strips.filter { present.contains($0.display) }

        for display in present where !staying.contains(where: { $0.display == display }) {
            var returning: [Tab] = []
            for s in staying.indices {
                returning += staying[s].tabs.filter { $0.away?.display == display }
                staying[s].tabs.removeAll { $0.away?.display == display }
            }
            var orphans: [Tab] = []
            for strip in leaving { orphans += strip.tabs.filter { $0.away?.display == display } }
            returning += orphans
            returning.sort { $0.away!.index < $1.away!.index }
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
                    tab.away = Away(display: strip.display, index: index, wasActive: strip.activeID == tab.id)
                }
                staying[host].tabs.append(tab)
            }
        }
        for s in staying.indices {
            if staying[s].tabs.isEmpty { staying[s].tabs = [freshTab()] }
            if staying[s].index(of: staying[s].activeID) == nil { staying[s].activeID = staying[s].tabs[0].id }
        }
        strips = present.compactMap { display in staying.first { $0.display == display } }
        if !present.contains(focusedDisplay) { focusedDisplay = main }
    }
}

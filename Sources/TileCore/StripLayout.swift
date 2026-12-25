// SPDX-License-Identifier: MIT

import CoreGraphics

public struct StripSection: Equatable {
    public let id: TabSection
    public let group: TabGroup?
    public let tabs: Range<Int>
    public let width: CGFloat

    static let margin: CGFloat = 10

    public init(group: TabGroup?, tabs: Range<Int>) {
        id = group.map { .group($0.id) } ?? .ungrouped
        self.group = group
        self.tabs = tabs
        width = (group?.chipWidth ?? TabGroup.width(of: TabSection.ungroupedName)) + Self.margin
    }
}

public struct StripLayout: Equatable {
    public static let groupRowHeight: CGFloat = 25
    public static let tabRowHeight: CGFloat = 26
    public static let compactHeight = groupRowHeight + tabRowHeight
    static let leading: CGFloat = 38
    static let plusSize: CGFloat = 20
    static let trailing: CGFloat = 50
    static let tabMargin: CGFloat = 8
    static let otherWidth: CGFloat = 84
    public static let otherGap: CGFloat = 12
    static let iconArea: CGFloat = 34
    static let widest: CGFloat = 220
    static let chipGap: CGFloat = 4
    static let narrowestChip: CGFloat = 32
    static let roomyTab: CGFloat = 100

    public enum Hit: Equatable { case tab(Int), close(Int), section(Int), newGroup, plus, other, desktop, settings, emptyTop, empty }

    public let width: CGFloat
    public let height = compactHeight
    public let sections: [StripSection]
    public let shown: TabSection
    public let row: [Int]
    public let tabWidth: CGFloat
    public let hasOther: Bool
    private let chips: [CGRect]

    public init(width: CGFloat, sections: [StripSection], shown: TabSection, hasOther: Bool = false, row: [Int]? = nil) {
        self.width = width
        self.sections = sections
        self.shown = shown
        self.hasOther = hasOther
        let row = row ?? sections.first { $0.id == shown }.map { Array($0.tabs) } ?? []
        self.row = row
        let room = width - Self.tabMargin * 2 - Self.plusSize - 6 - (hasOther ? Self.otherWidth + Self.otherGap : 0)
        tabWidth = max(min(Self.widest, (room / CGFloat(max(row.count, 1))).rounded(.down)), 1)

        var x = Self.leading
        chips = Self.chipWidths(wanted: sections.map(\.width), room: width - Self.leading - Self.plusSize - Self.trailing).map { width in
            defer { x += width + Self.chipGap }
            return CGRect(x: x, y: 2, width: width, height: Self.groupRowHeight - 2)
        }
    }

    private static func chipWidths(wanted: [CGFloat], room: CGFloat) -> [CGFloat] {
        var left = room - CGFloat(wanted.count) * chipGap
        let narrowest = max(min(narrowestChip, (left / CGFloat(max(wanted.count, 1))).rounded(.down)), 1)
        for (index, width) in wanted.sorted().enumerated() {
            let share = (left / CGFloat(wanted.count - index)).rounded(.down)
            if width > share { return wanted.map { max(min($0, share), narrowest) } }
            left -= width
        }
        return wanted
    }

    private func with(sections: [StripSection]? = nil, row: [Int]? = nil) -> StripLayout {
        StripLayout(width: width, sections: sections ?? self.sections, shown: shown, hasOther: hasOther, row: row ?? self.row)
    }

    private var shownTabs: Range<Int> { sections.first { $0.id == shown }?.tabs ?? 0..<0 }

    public func sectionIndex(of tab: Int) -> Int? { sections.firstIndex { $0.tabs.contains(tab) } }
    public func isShown(_ tab: Int) -> Bool { row.contains(tab) }

    public func slot(_ place: Int) -> CGRect {
        CGRect(x: Self.tabMargin + CGFloat(place) * tabWidth, y: Self.groupRowHeight + 2, width: tabWidth, height: Self.tabRowHeight - 2)
    }

    public func tab(_ index: Int) -> CGRect? { row.firstIndex(of: index).map(slot) }
    public func chip(_ index: Int) -> CGRect { chips[index] }

    public var newGroup: CGRect {
        CGRect(x: (chips.last?.maxX ?? Self.leading) + 6, y: (Self.groupRowHeight - Self.plusSize) / 2 + 1, width: Self.plusSize, height: Self.plusSize)
    }

    public var plus: CGRect {
        CGRect(x: slot(row.count).minX + 6, y: Self.groupRowHeight + (Self.tabRowHeight - Self.plusSize) / 2 + 1, width: Self.plusSize, height: Self.plusSize)
    }

    public var other: CGRect? {
        guard hasOther else { return nil }
        return CGRect(x: width - Self.tabMargin - Self.otherWidth, y: Self.groupRowHeight + 2, width: Self.otherWidth, height: Self.tabRowHeight - 2)
    }

    public var desktop: CGRect { icon(at: 7) }
    public var settings: CGRect { icon(at: width - 7 - Self.plusSize) }
    public var desktopArea: CGRect { CGRect(x: 0, y: 0, width: Self.iconArea, height: Self.groupRowHeight) }
    public var settingsArea: CGRect { CGRect(x: width - Self.iconArea, y: 0, width: Self.iconArea, height: Self.groupRowHeight) }

    private func icon(at x: CGFloat) -> CGRect {
        CGRect(x: x, y: (Self.groupRowHeight - Self.plusSize) / 2, width: Self.plusSize, height: Self.plusSize)
    }

    public func showsClose(isActive: Bool, isHovered: Bool) -> Bool {
        tabWidth >= Self.roomyTab || tabWidth >= 64 && isHovered || tabWidth >= 80 && isActive
    }

    public var showsName: Bool { tabWidth >= 64 }
    public var iconInset: CGFloat { tabWidth >= 100 ? 10 : 7 }
    public var closeInset: CGFloat { tabWidth >= 100 ? 23 : 19 }

    public func closeButton(in frame: CGRect) -> CGRect {
        CGRect(x: frame.maxX - closeInset, y: frame.midY - 8, width: 16, height: 16)
    }

    public static func isInGroupRow(_ point: CGPoint) -> Bool { point.y < groupRowHeight }

    private func covers(_ frame: CGRect, _ x: CGFloat) -> Bool { x >= frame.minX && x < frame.maxX }

    public func section(at x: CGFloat) -> Int? { chips.firstIndex { covers($0, x) } }

    public func hit(_ point: CGPoint, activeIndex: Int?) -> Hit {
        Self.isInGroupRow(point) ? hitInGroupRow(point.x) : hitInTabRow(point.x, activeIndex)
    }

    private func hitInGroupRow(_ x: CGFloat) -> Hit {
        if x < desktopArea.maxX { return .desktop }
        if x >= settingsArea.minX { return .settings }
        if let section = section(at: x) { return .section(section) }
        return covers(newGroup.insetBy(dx: -5, dy: 0), x) ? .newGroup : .emptyTop
    }

    private func hitInTabRow(_ x: CGFloat, _ activeIndex: Int?) -> Hit {
        if let other, covers(other, x) { return .other }
        if covers(plus.insetBy(dx: -5, dy: 0), x) { return .plus }
        guard let place = row.indices.first(where: { covers(slot($0), x) }) else { return .empty }
        let index = row[place]
        let isOnClose = covers(closeButton(in: slot(place)).insetBy(dx: -2, dy: 0), x)
        return isOnClose && showsClose(isActive: index == activeIndex, isHovered: true) ? .close(index) : .tab(index)
    }

    static let gapStickiness: CGFloat = 4
    public var gapReach: CGFloat { min(max(tabWidth * 0.25, 8), 24, tabWidth / 3) }

    public func gap(at x: CGFloat, keeping current: TabSpot? = nil) -> TabSpot? {
        if let current, gap(at: x, reach: gapReach + Self.gapStickiness) == current { return current }
        return gap(at: x, reach: gapReach)
    }

    private func gap(at x: CGFloat, reach: CGFloat) -> TabSpot? {
        guard let place = row.indices.first(where: { covers(slot($0), x) }) else { return nil }
        if x < slot(place).minX + reach { return spot(at: place) }
        return x >= slot(place).maxX - reach ? spot(at: place + 1) : nil
    }

    public var endOfRow: TabSpot { spot(at: shownTabs.count) }

    func spot(at place: Int, moving tab: Int? = nil) -> TabSpot {
        let shift = tab.map { $0 < shownTabs.lowerBound ? 1 : 0 } ?? 0
        return TabSpot(index: shownTabs.lowerBound - shift + place, group: shown.group)
    }

    public struct Opening: Equatable {
        public let x: CGFloat
        public let left: Int?
        public let right: Int?
        public let shrink: CGFloat
    }

    public func opening(at spot: TabSpot) -> Opening? {
        guard spot.group == shown.group else { return nil }
        let place = min(max(spot.index - shownTabs.lowerBound, 0), row.count)
        let left = place > 0 ? row[place - 1] : nil
        let right = place < row.count ? row[place] : nil
        let shift: CGFloat = left != nil && right != nil ? 0 : right != nil ? 7 : left != nil ? -7 : -2
        return Opening(x: slot(place).minX + shift, left: left, right: right, shrink: min(shift == 0 ? 9 : 16, max(tabWidth - 16, 0)))
    }

    public func moving(_ tab: Int, to place: Int) -> StripLayout {
        var row = row.filter { $0 != tab }
        row.insert(tab, at: min(max(place, 0), row.count))
        return with(row: row)
    }

    public func place(moving tab: Int, midX: CGFloat) -> Int {
        let last = row.filter { $0 != tab }.count
        let width = moving(tab, to: last).tabWidth
        return min(max(Int(((midX - Self.tabMargin) / width - 0.5).rounded()), 0), last)
    }

    public func movingSection(_ index: Int, to place: Int) -> StripLayout {
        var sections = sections
        sections.insert(sections.remove(at: index), at: place)
        return with(sections: sections)
    }

    public func place(movingSection index: Int, minX: CGFloat) -> Int {
        func distance(_ place: Int) -> CGFloat { abs(movingSection(index, to: place).chip(place).minX - minX) }
        let places = sections.indices.filter { sections[$0].group != nil }
        return places.min { distance($0) < distance($1) } ?? index
    }
}

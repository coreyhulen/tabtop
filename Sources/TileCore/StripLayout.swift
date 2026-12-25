// SPDX-License-Identifier: MIT

import CoreGraphics

public struct StripEntry: Equatable {
    public let group: TabGroup?
    public let tabs: Range<Int>

    static let margin: CGFloat = 10

    public init(group: TabGroup? = nil, tabs: Range<Int>) {
        self.group = group
        self.tabs = tabs
    }

    var chipWidth: CGFloat? { group.map { $0.chipWidth + Self.margin } }
}

public struct TabLook: Equatable {
    public let width: CGFloat

    public init(width: CGFloat) { self.width = width }

    static let roomy: CGFloat = 100

    public func showsClose(isActive: Bool, isHovered: Bool) -> Bool {
        width >= Self.roomy || width >= 64 && isHovered || width >= 80 && isActive
    }

    public var showsName: Bool { width >= 64 }
    public var iconInset: CGFloat { width >= Self.roomy ? 10 : 7 }
    public var closeInset: CGFloat { width >= Self.roomy ? 23 : 19 }

    public func closeButton(in frame: CGRect) -> CGRect {
        CGRect(x: frame.maxX - closeInset, y: frame.midY - 8, width: 16, height: 16)
    }

    public var gapReach: CGFloat { min(max(width * 0.25, 8), 24, width / 3) }
    var gapStickiness: CGFloat { min(4, max(width / 2 - gapReach - 1, 0)) }
}

public struct StripLayout: Equatable {
    public static let rowHeight: CGFloat = 23
    public static let compactHeight = rowHeight * 2
    static let leading: CGFloat = 38
    static let plusSize: CGFloat = 20
    static let trailing: CGFloat = 50
    static let tabMargin: CGFloat = 8
    static let otherWidth: CGFloat = 84
    public static let otherGap: CGFloat = 12
    static let iconArea: CGFloat = 34
    static let widest: CGFloat = 220
    public static let entryGap: CGFloat = 4
    static let narrowestChip: CGFloat = 32
    static let crowdedChip: CGFloat = 155
    static let chipShare: CGFloat = 0.4
    static let chipEdge: CGFloat = 8

    public enum Hit: Equatable { case tab(Int), close(Int), group(Int), plus, topPlus, other, desktop, settings, emptyTop, empty }

    public let width: CGFloat
    public let height = compactHeight
    public let entries: [StripEntry]
    public let shown: GroupID?
    public let row: [Int]
    public let tabWidth: CGFloat
    public let topTabWidth: CGFloat
    public let hasOther: Bool
    private let frames: [CGRect]

    public init(width: CGFloat, entries: [StripEntry], shown: GroupID?, hasOther: Bool = false, row: [Int]? = nil) {
        self.width = width
        self.entries = entries
        self.shown = shown
        self.hasOther = hasOther
        let row = row ?? entries.first { $0.group != nil && $0.group?.id == shown }.map { Array($0.tabs) } ?? []
        self.row = row
        tabWidth = Self.tabWidth(sharing: width - Self.tabMargin * 2 - Self.plusSize - 6, count: row.count)

        let room = width - Self.leading - Self.plusSize - Self.trailing - CGFloat(entries.count) * Self.entryGap
            - (hasOther ? Self.otherWidth + Self.otherGap : 0)
        let wanted = entries.compactMap(\.chipWidth)
        let loose = entries.count - wanted.count
        var chips = Self.chipWidths(wanted: wanted, room: room, loose: CGFloat(loose))[...]
        let topTabWidth = Self.tabWidth(sharing: room - chips.reduce(0, +), count: loose)
        self.topTabWidth = topTabWidth

        var x = Self.leading
        frames = entries.map { entry in
            let width = entry.group == nil ? topTabWidth : chips.removeFirst()
            defer { x += width + Self.entryGap }
            return CGRect(x: x, y: 1, width: width, height: Self.rowHeight - 1)
        }
    }

    private static func tabWidth(sharing room: CGFloat, count: Int) -> CGFloat {
        max(min(widest, (room / CGFloat(max(count, 1))).rounded(.down)), 1)
    }

    private static func chipWidths(wanted: [CGFloat], room: CGFloat, loose: CGFloat) -> [CGFloat] {
        guard !wanted.isEmpty else { return [] }
        let crowded = wanted.map { min($0, crowdedChip) }.reduce(0, +)
        let share = loose == 0 ? room : max(min(crowded, room * chipShare), room - loose * TabLook.roomy)
        let limit = widthLimit(for: wanted, sharing: share)
        let narrowest = max(min(narrowestChip, ((room - loose) / CGFloat(wanted.count)).rounded(.down)), 1)
        return wanted.map { max(min($0, limit), narrowest) }
    }

    private static func widthLimit(for wanted: [CGFloat], sharing room: CGFloat) -> CGFloat {
        var left = room
        for (index, width) in wanted.sorted().enumerated() {
            let share = (left / CGFloat(wanted.count - index)).rounded(.down)
            if width > share { return share }
            left -= width
        }
        return .infinity
    }

    private func with(entries: [StripEntry]? = nil, row: [Int]? = nil) -> StripLayout {
        StripLayout(width: width, entries: entries ?? self.entries, shown: shown, hasOther: hasOther, row: row ?? self.row)
    }

    public var shownEntry: Int? { shown.flatMap(index(of:)) }
    private var shownTabs: Range<Int> { shownEntry.map { entries[$0].tabs } ?? 0..<0 }
    private var tabCount: Int { entries.last?.tabs.upperBound ?? 0 }

    public func index(of group: GroupID) -> Int? { entries.firstIndex { $0.group?.id == group } }
    public func entryIndex(of tab: Int) -> Int? { entries.firstIndex { $0.tabs.contains(tab) } }
    public func isOnTop(_ tab: Int) -> Bool { looseEntry(of: tab) != nil }
    private func looseEntry(of tab: Int) -> Int? { entries.firstIndex { $0.group == nil && $0.tabs.contains(tab) } }

    public func slot(_ place: Int) -> CGRect {
        CGRect(x: Self.tabMargin + CGFloat(place) * tabWidth, y: Self.rowHeight + 1, width: tabWidth, height: Self.rowHeight - 1)
    }

    public func entry(_ index: Int) -> CGRect { frames[index] }
    public func tab(_ index: Int) -> CGRect? { looseEntry(of: index).map(entry) ?? row.firstIndex(of: index).map(slot) }

    public var topPlus: CGRect {
        CGRect(x: (frames.last?.maxX ?? Self.leading) + 6, y: (Self.rowHeight - Self.plusSize) / 2, width: Self.plusSize, height: Self.plusSize)
    }

    public var plus: CGRect? {
        guard shownEntry != nil else { return nil }
        return CGRect(x: slot(row.count).minX + 6, y: Self.rowHeight + (Self.rowHeight - Self.plusSize) / 2, width: Self.plusSize, height: Self.plusSize)
    }

    public var other: CGRect? {
        guard hasOther else { return nil }
        return CGRect(x: width - Self.iconArea - Self.otherWidth, y: 1, width: Self.otherWidth, height: Self.rowHeight - 1)
    }

    public var desktop: CGRect { icon(at: 7) }
    public var settings: CGRect { icon(at: width - 7 - Self.plusSize) }
    public var desktopArea: CGRect { CGRect(x: 0, y: 0, width: Self.iconArea, height: Self.rowHeight) }
    public var settingsArea: CGRect { CGRect(x: width - Self.iconArea, y: 0, width: Self.iconArea, height: Self.rowHeight) }

    private func icon(at x: CGFloat) -> CGRect {
        CGRect(x: x, y: (Self.rowHeight - Self.plusSize) / 2, width: Self.plusSize, height: Self.plusSize)
    }

    public static func isInTopRow(_ point: CGPoint) -> Bool { point.y < rowHeight }

    private func covers(_ frame: CGRect, _ x: CGFloat) -> Bool { x >= frame.minX && x < frame.maxX }

    private func entry(at x: CGFloat) -> Int? { frames.firstIndex { covers($0, x) } }

    public func hit(_ point: CGPoint, activeIndex: Int?) -> Hit {
        Self.isInTopRow(point) ? hitInTopRow(point.x, activeIndex) : hitInSecondRow(point.x, activeIndex)
    }

    private func hitInTopRow(_ x: CGFloat, _ activeIndex: Int?) -> Hit {
        if x < desktopArea.maxX { return .desktop }
        if x >= settingsArea.minX { return .settings }
        if let other, covers(other, x) { return .other }
        if let index = entry(at: x) {
            return entries[index].group == nil ? hit(entries[index].tabs.lowerBound, in: frames[index], x, activeIndex) : .group(index)
        }
        return covers(topPlus.insetBy(dx: -5, dy: 0), x) ? .topPlus : .emptyTop
    }

    private func hitInSecondRow(_ x: CGFloat, _ activeIndex: Int?) -> Hit {
        if let plus, covers(plus.insetBy(dx: -5, dy: 0), x) { return .plus }
        guard let place = row.indices.first(where: { covers(slot($0), x) }) else { return .empty }
        return hit(row[place], in: slot(place), x, activeIndex)
    }

    private func hit(_ tab: Int, in frame: CGRect, _ x: CGFloat, _ activeIndex: Int?) -> Hit {
        let look = TabLook(width: frame.width)
        let isOnClose = covers(look.closeButton(in: frame).insetBy(dx: -2, dy: 0), x)
        return isOnClose && look.showsClose(isActive: tab == activeIndex, isHovered: true) ? .close(tab) : .tab(tab)
    }

    public func gap(at point: CGPoint, keeping current: TabSpot? = nil) -> TabSpot? {
        if let current, gap(at: point, isSticky: true) == current { return current }
        return gap(at: point, isSticky: false)
    }

    private func gap(at point: CGPoint, isSticky: Bool) -> TabSpot? {
        Self.isInTopRow(point) ? gapInTopRow(at: point.x, isSticky) : gapInSecondRow(at: point.x, isSticky)
    }

    private func gapInTopRow(at x: CGFloat, _ isSticky: Bool) -> TabSpot? {
        guard let index = frames.firstIndex(where: { x >= $0.minX && x < $0.maxX + Self.entryGap }) else { return nil }
        let look = TabLook(width: frames[index].width)
        let reach = (entries[index].group == nil ? look.gapReach : chipEdge(index)) + (isSticky ? look.gapStickiness : 0)
        if x < frames[index].minX + reach { return TabSpot(index: entries[index].tabs.lowerBound) }
        return x >= frames[index].maxX - reach ? TabSpot(index: entries[index].tabs.upperBound) : nil
    }

    private func gapInSecondRow(at x: CGFloat, _ isSticky: Bool) -> TabSpot? {
        guard let place = row.indices.first(where: { covers(slot($0), x) }) else { return nil }
        let look = TabLook(width: tabWidth)
        let reach = look.gapReach + (isSticky ? look.gapStickiness : 0)
        if x < slot(place).minX + reach { return spot(at: place) }
        return x >= slot(place).maxX - reach ? spot(at: place + 1) : nil
    }

    private func chipEdge(_ index: Int) -> CGFloat { min(Self.chipEdge, frames[index].width / 4) }

    public var endOfTopRow: TabSpot { TabSpot(index: tabCount) }
    public var endOfRow: TabSpot { spot(at: shownTabs.count) }

    func spot(at place: Int, moving tab: Int? = nil) -> TabSpot {
        let shift = tab.map { $0 < shownTabs.lowerBound ? 1 : 0 } ?? 0
        return TabSpot(index: shownTabs.lowerBound - shift + place, group: shown)
    }

    func spot(onTopAt place: Int, moving tab: Int) -> TabSpot {
        TabSpot(index: others(than: tab).prefix(place).map { $0.tabs.filter { $0 != tab }.count }.reduce(0, +))
    }

    public struct Opening: Equatable {
        public let x: CGFloat
        public let left: Int?
        public let right: Int?
        public let shrink: CGFloat
    }

    public func opening(at spot: TabSpot) -> Opening? {
        guard spot.group == nil else { return spot.group == shown ? openingInSecondRow(at: spot.index) : nil }
        let place = entries.firstIndex { $0.tabs.lowerBound >= spot.index } ?? entries.count
        let left = place > 0 && entries[place - 1].group == nil ? entries[place - 1].tabs.lowerBound : nil
        let right = place < entries.count && entries[place].group == nil ? entries[place].tabs.lowerBound : nil
        let start = place < entries.count ? frames[place].minX : (frames.last?.maxX ?? Self.leading) + Self.entryGap
        let isBetweenChips = left == nil && right == nil && place > 0
        return opening(x: start - (isBetweenChips || left != nil && right != nil ? Self.entryGap / 2 : 0), left, right, topTabWidth)
    }

    private func openingInSecondRow(at index: Int) -> Opening {
        let place = min(max(index - shownTabs.lowerBound, 0), row.count)
        return opening(x: slot(place).minX, place > 0 ? row[place - 1] : nil, place < row.count ? row[place] : nil, tabWidth)
    }

    private func opening(x: CGFloat, _ left: Int?, _ right: Int?, _ width: CGFloat) -> Opening {
        let shift: CGFloat = left != nil && right != nil ? 0 : right != nil ? 7 : left != nil ? -7 : 0
        return Opening(x: x + shift, left: left, right: right, shrink: min(shift == 0 ? 9 : 16, max(width - 16, 0)))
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

    private func others(than tab: Int) -> [StripEntry] { entries.filter { $0.group != nil || !$0.tabs.contains(tab) } }

    public func moving(_ tab: Int, onTopTo place: Int) -> StripLayout {
        var entries = others(than: tab)
        entries.insert(StripEntry(tabs: tab..<(tab + 1)), at: min(max(place, 0), entries.count))
        return with(entries: entries, row: row.filter { $0 != tab })
    }

    func place(moving tab: Int, onTopFrom start: Int?, midX: CGFloat, pointer x: CGFloat) -> Int? {
        let others = others(than: tab)
        guard var place = start ?? placeToEnter(at: x, moving: tab) else { return nil }
        func passesRight() -> Bool {
            guard place < others.count, case let arranged = moving(tab, onTopTo: place) else { return false }
            let next = arranged.frames[place + 1]
            return others[place].group == nil ? midX > next.minX : x >= next.maxX - arranged.chipEdge(place + 1)
        }
        func passesLeft() -> Bool {
            guard place > 0, case let arranged = moving(tab, onTopTo: place) else { return false }
            let next = arranged.frames[place - 1]
            return others[place - 1].group == nil ? midX < next.maxX : x < next.minX + arranged.chipEdge(place - 1)
        }
        let before = place
        while passesRight() { place += 1 }
        if place == before { while passesLeft() { place -= 1 } }
        return place
    }

    private func placeToEnter(at x: CGFloat, moving tab: Int) -> Int? {
        if let own = looseEntry(of: tab) { return own }
        guard let index = entry(at: x) else { return frames.firstIndex { $0.minX > x } ?? entries.count }
        guard entries[index].group != nil else { return x < frames[index].midX ? index : index + 1 }
        if x < frames[index].minX + chipEdge(index) { return index }
        return x >= frames[index].maxX - chipEdge(index) ? index + 1 : nil
    }

    func group(under x: CGFloat) -> GroupID? {
        guard let index = entry(at: x), let group = entries[index].group else { return nil }
        let edge = chipEdge(index)
        return x >= frames[index].minX + edge && x < frames[index].maxX - edge ? group.id : nil
    }

    public func movingEntry(_ index: Int, to place: Int) -> StripLayout {
        var entries = entries
        entries.insert(entries.remove(at: index), at: place)
        return with(entries: entries)
    }

    public func place(movingEntry index: Int, minX: CGFloat) -> Int {
        func distance(_ place: Int) -> CGFloat { abs(movingEntry(index, to: place).entry(place).minX - minX) }
        return entries.indices.min { distance($0) < distance($1) } ?? index
    }
}

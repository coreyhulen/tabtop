// SPDX-License-Identifier: MIT

import CoreGraphics

public struct StripGroup: Equatable {
    public let group: TabGroup
    public internal(set) var first: Int
    public internal(set) var count: Int
    public let width: CGFloat

    public init(group: TabGroup, first: Int, count: Int) {
        self.group = group
        self.first = first
        self.count = count
        width = group.chipWidth
    }

    public var tabs: Range<Int> { first..<(first + count) }

    public var expanded: StripGroup {
        var group = group
        group.isCollapsed = false
        return StripGroup(group: group, first: first, count: count)
    }
}

public struct StripLayout: Equatable {
    public static let compactHeight: CGFloat = 26
    static let leading: CGFloat = 38
    static let plusSize: CGFloat = 20
    static let trailing: CGFloat = 50
    static let otherWidth: CGFloat = 84
    public static let otherGap: CGFloat = 12
    static let iconArea: CGFloat = 34
    static let widest: CGFloat = 220
    static let chipGap: CGFloat = 4
    static let narrowestChip: CGFloat = 22
    static let crowdedChip: CGFloat = 155
    static let chipShare: CGFloat = 0.4
    static let roomyTab: CGFloat = 100

    public enum Hit: Equatable { case tab(Int), close(Int), group(Int), plus, other, desktop, settings, empty }

    public let width: CGFloat
    public let height: CGFloat
    public let count: Int
    public let tabWidth: CGFloat
    public let hasOther: Bool
    public let groups: [StripGroup]
    private let starts: [CGFloat]
    private let chips: [CGRect]

    public init(width: CGFloat, count: Int, groups: [StripGroup] = [], hasOther: Bool = false, height: CGFloat = compactHeight) {
        self.hasOther = hasOther
        self.height = height
        self.width = width
        self.count = count
        self.groups = groups
        let room = width - Self.leading - Self.plusSize - Self.trailing
            - (hasOther ? Self.otherWidth + Self.otherGap : 0)
        let hidden = groups.filter(\.group.isCollapsed).map(\.count).reduce(0, +)
        let shown = CGFloat(max(count - hidden, 1))
        let gaps = CGFloat(groups.count) * Self.chipGap
        let chipWidths = Self.chipWidths(wanted: groups.map(\.width), room: room, spare: room - gaps - shown * Self.roomyTab)
        let left = room - chipWidths.reduce(0, +) - gaps
        let tabWidth = max(min(Self.widest, (left / shown).rounded(.down)), 1)
        self.tabWidth = tabWidth

        var starts: [CGFloat] = []
        var chips: [CGRect] = []
        var x = Self.leading
        var next = 0
        for index in 0..<count {
            if next < groups.count, groups[next].first == index {
                chips.append(CGRect(x: x, y: 2, width: chipWidths[next], height: height - 2))
                x += chipWidths[next] + Self.chipGap
                next += 1
            }
            starts.append(x)
            let isHidden = next > 0 && groups[next - 1].group.isCollapsed && groups[next - 1].tabs.contains(index)
            if !isHidden { x += tabWidth }
        }
        starts.append(x)
        self.starts = starts
        self.chips = chips
    }

    private static func chipWidths(wanted: [CGFloat], room: CGFloat, spare: CGFloat) -> [CGFloat] {
        let crowded = wanted.map { min($0, crowdedChip) }.reduce(0, +)
        let limit = widthLimit(for: wanted, sharing: max(min(crowded, room * chipShare), spare))
        return wanted.map { max(min($0, limit), narrowestChip) }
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

    public func groupIndex(of tab: Int) -> Int? { groups.firstIndex { $0.tabs.contains(tab) } }
    public func isShown(_ index: Int) -> Bool { groupIndex(of: index).map { !groups[$0].group.isCollapsed } ?? true }

    public func tab(_ index: Int) -> CGRect {
        CGRect(x: starts[index], y: 2, width: index < count && !isShown(index) ? 0 : tabWidth, height: height - 2)
    }

    public func chip(_ index: Int) -> CGRect { chips[index] }

    public func extent(ofGroup index: Int) -> CGRect {
        let last = groups[index].group.isCollapsed ? chips[index] : tab(groups[index].tabs.last!)
        return chips[index].union(last)
    }

    public var plus: CGRect {
        CGRect(x: tab(count).minX + 6, y: (height - Self.plusSize) / 2 + 1, width: Self.plusSize, height: Self.plusSize)
    }

    public var other: CGRect? {
        guard hasOther else { return nil }
        return CGRect(x: width - Self.iconArea - Self.otherWidth, y: 2, width: Self.otherWidth, height: height - 2)
    }

    public var desktop: CGRect { icon(at: 7) }
    public var settings: CGRect { icon(at: width - 7 - Self.plusSize) }
    public var desktopArea: CGRect { CGRect(x: 0, y: 0, width: Self.iconArea, height: height) }
    public var settingsArea: CGRect { CGRect(x: width - Self.iconArea, y: 0, width: Self.iconArea, height: height) }

    private func icon(at x: CGFloat) -> CGRect {
        CGRect(x: x, y: (height - Self.plusSize) / 2, width: Self.plusSize, height: Self.plusSize)
    }

    public func showsClose(isActive: Bool, isHovered: Bool) -> Bool {
        tabWidth >= Self.roomyTab || tabWidth >= 64 && isHovered || tabWidth >= 80 && isActive
    }

    public var showsName: Bool { tabWidth >= 64 }
    public var iconInset: CGFloat { tabWidth >= 100 ? 10 : 7 }
    public var closeInset: CGFloat { tabWidth >= 100 ? 23 : 19 }

    public func closeButton(_ index: Int) -> CGRect { closeButton(in: tab(index)) }

    public func closeButton(in frame: CGRect) -> CGRect {
        CGRect(x: frame.maxX - closeInset, y: frame.midY - 8, width: 16, height: 16)
    }

    private func fullHeight(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: 0, width: rect.width, height: height)
    }

    public func hit(_ point: CGPoint, activeIndex: Int?) -> Hit {
        if point.x < desktopArea.maxX { return .desktop }
        if point.x >= settingsArea.minX { return .settings }
        if let other, fullHeight(other).contains(point) { return .other }
        if fullHeight(plus.insetBy(dx: -5, dy: 0)).contains(point) { return .plus }
        func covers(_ frame: CGRect) -> Bool { point.x >= frame.minX && point.x < frame.maxX }
        if let chip = chips.firstIndex(where: covers) { return .group(chip) }
        guard let index = (0..<count).first(where: { covers(tab($0)) }) else { return .empty }
        if showsClose(isActive: index == activeIndex, isHovered: true),
           fullHeight(closeButton(index).insetBy(dx: -2, dy: 0)).contains(point) { return .close(index) }
        return .tab(index)
    }

    static let gapStickiness: CGFloat = 4
    public var gapReach: CGFloat { min(max(tabWidth * 0.25, 8), 24, tabWidth / 3) }

    public func gap(at x: CGFloat, keeping current: TabSpot? = nil) -> TabSpot? {
        if let current, gap(at: x, reach: gapReach + Self.gapStickiness) == current { return current }
        return gap(at: x, reach: gapReach)
    }

    private func gap(at x: CGFloat, reach: CGFloat) -> TabSpot? {
        for (index, group) in groups.enumerated() where x >= chips[index].minX && x < chips[index].maxX {
            if x < chips[index].minX + 6 { return TabSpot(index: group.first) }
            return group.group.isCollapsed && x >= chips[index].maxX - 6 ? TabSpot(index: group.tabs.upperBound) : nil
        }
        for index in 0..<count where isShown(index) {
            let frame = tab(index)
            guard x >= frame.minX, x < frame.maxX else { continue }
            let group = groupIndex(of: index).map { groups[$0].group.id }
            if x < frame.minX + reach { return TabSpot(index: index, group: group) }
            guard x >= frame.maxX - reach else { return nil }
            let continues = index + 1 < count && groupIndex(of: index + 1) == groupIndex(of: index)
            return TabSpot(index: index + 1, group: continues ? group : nil)
        }
        return nil
    }

    public struct Opening: Equatable {
        public let x: CGFloat
        public let left: Int?
        public let right: Int?
        public let shrink: CGFloat
    }

    public func opening(at spot: TabSpot) -> Opening {
        let index = min(max(spot.index, 0), count)
        let chip = groups.firstIndex { $0.first == index }
        let isAfterChip = chip != nil && spot.group != nil
        let left = index > 0 && !isAfterChip && isShown(index - 1) ? index - 1 : nil
        let right = index < count && (chip == nil || isAfterChip) && isShown(index) ? index : nil
        let boundary = chip != nil && !isAfterChip ? chips[chip!].minX : tab(index).minX
        let shift: CGFloat = left != nil && right != nil ? 0 : right != nil ? 7 : left != nil ? -7 : -2
        return Opening(x: boundary + shift, left: left, right: right, shrink: min(shift == 0 ? 9 : 16, max(tabWidth - 16, 0)))
    }

    public struct Arrangement: Equatable {
        public let layout: StripLayout
        public let order: [Int]
    }

    public var arrangement: Arrangement { Arrangement(layout: self, order: Array(0..<count)) }

    public func moving(_ index: Int, to spot: TabSpot) -> Arrangement {
        var order = (0..<count).filter { $0 != index }
        order.insert(index, at: spot.index)
        return arranged(order) { $0 == index ? groups.firstIndex { $0.group.id == spot.group } : groupIndex(of: $0) }
    }

    public func movingGroup(_ group: Int, to index: Int) -> Arrangement {
        let members = Array(groups[group].tabs)
        var order = (0..<count).filter { !members.contains($0) }
        order.insert(contentsOf: members, at: index)
        return arranged(order, groupIndex)
    }

    private func arranged(_ order: [Int], _ membership: (Int) -> Int?) -> Arrangement {
        var arranged: [StripGroup] = []
        for (slot, tab) in order.enumerated() {
            guard let index = membership(tab) else { continue }
            if arranged.last?.group.id == groups[index].group.id {
                arranged[arranged.count - 1].count += 1
            } else {
                var group = groups[index]
                group.first = slot
                group.count = 1
                arranged.append(group)
            }
        }
        return Arrangement(layout: StripLayout(width: width, count: count, groups: arranged, hasOther: hasOther, height: height), order: order)
    }

    public func spot(moving index: Int, midX: CGFloat, where isAllowed: (TabSpot) -> Bool = { _ in true }) -> TabSpot {
        let own = groupIndex(of: index)
        let movesItsGroup = own.map { groups[$0].count == 1 } ?? false
        let others = (0..<count).filter { $0 != index }
        var best = (spot: TabSpot(index: index, group: own.map { groups[$0].group.id }), distance: CGFloat.infinity)
        for place in 0...others.count {
            let left = place > 0 ? groupIndex(of: others[place - 1]) : nil
            let right = place < others.count ? groupIndex(of: others[place]) : nil
            let isInside = left != nil && left == right
            var choices: [Int?] = isInside ? [left] : [movesItsGroup ? own : nil] + Set([left, right].compactMap { $0 }).sorted().map { $0 }
            choices.removeAll { choice in choice.map { $0 != own && groups[$0].group.isCollapsed } ?? false }
            for choice in choices {
                let spot = TabSpot(index: place, group: choice.map { groups[$0].group.id })
                guard isAllowed(spot) else { continue }
                var x = moving(index, to: spot).layout.tab(place).midX
                if !isInside, let left, !groups[left].group.isCollapsed {
                    if choice == left && left != own { x -= tabWidth * 0.4 }
                    if choice != left && left == own { x += tabWidth * 0.4 }
                }
                if abs(x - midX) < best.distance { best = (spot, abs(x - midX)) }
            }
        }
        return best.spot
    }

    public func spot(movingGroup group: Int, minX: CGFloat) -> Int {
        let members = groups[group].tabs
        let others = (0..<count).filter { !members.contains($0) }
        let places = (0...others.count).filter { place in
            guard place > 0, place < others.count, let left = groupIndex(of: others[place - 1]) else { return true }
            return left != groupIndex(of: others[place])
        }
        func distance(_ place: Int) -> CGFloat {
            let arranged = movingGroup(group, to: place).layout
            let moved = arranged.groups.firstIndex { $0.group.id == groups[group].group.id }!
            return abs(arranged.chip(moved).minX - minX)
        }
        return places.min { distance($0) < distance($1) } ?? members.lowerBound
    }
}

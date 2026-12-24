// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public struct TabDrag {
    public private(set) var spot: TabSpot?
    public private(set) var opened: Set<GroupID> = []
    private var hold: (group: GroupID, x: CGFloat, since: TimeInterval)?

    static let steadiness: CGFloat = 8

    public init() {}

    public var nextCheck: TimeInterval? { hold.map { $0.since + WindowDrag.hoverPeriod } }

    public mutating func update(moving tab: Int, midX: CGFloat, pointer: CGFloat, in layout: StripLayout, now: TimeInterval) -> GroupID? {
        let start = spot ?? TabSpot(index: tab, group: layout.groupIndex(of: tab).map { layout.groups[$0].group.id })
        let next = layout.spot(moving: tab, midX: midX, pointer: pointer, from: start, stoppingAt: opened)
        spot = next
        guard let group = layout.foldedGroup(under: pointer, midX: midX, moving: tab, to: next) else {
            hold = nil
            return nil
        }
        if hold?.group != group || abs(hold!.x - pointer) > Self.steadiness { hold = (group, pointer, now) }
        guard now - hold!.since >= WindowDrag.hoverPeriod else { return nil }
        hold = nil
        opened.insert(group)
        spot = TabSpot(index: layout.places(of: group, without: tab).lowerBound, group: group)
        return group
    }
}

extension StripLayout {
    func places(of group: GroupID, without tab: Int) -> Range<Int> {
        let tabs = groups.first { $0.group.id == group }!.tabs
        let shift = tab < tabs.lowerBound ? 1 : 0
        return (tabs.lowerBound - shift)..<(tabs.upperBound - shift)
    }

    private func chip(of group: GroupID, moving tab: Int, to spot: TabSpot) -> CGRect {
        let layout = moving(tab, to: spot).layout
        return layout.chip(layout.groups.firstIndex { $0.group.id == group }!)
    }

    func foldedGroup(under pointer: CGFloat, midX: CGFloat, moving tab: Int, to spot: TabSpot) -> GroupID? {
        let reach = tabWidth / 2 + Self.chipGap
        return groups.first { group in
            guard group.group.isCollapsed, !group.tabs.contains(tab) else { return false }
            let places = places(of: group.group.id, without: tab)
            guard spot.index == places.lowerBound || spot.index == places.upperBound else { return false }
            let chip = chip(of: group.group.id, moving: tab, to: spot)
            return abs(chip.midX - midX) <= reach || [midX, pointer].contains { $0 >= chip.minX && $0 < chip.maxX }
        }?.group.id
    }

    func spot(moving tab: Int, midX: CGFloat, pointer: CGFloat, from start: TabSpot, stoppingAt opened: Set<GroupID>) -> TabSpot {
        let end = spot(moving: tab, midX: midX)
        let stops = groups.filter { !$0.tabs.contains(tab) && ($0.group.isCollapsed || opened.contains($0.group.id)) }

        func isPast(_ stop: StripGroup, _ spot: TabSpot) -> Bool {
            let places = places(of: stop.group.id, without: tab)
            if stop.group.isCollapsed { return spot.index >= places.upperBound }
            return spot.index > places.lowerBound || spot.index == places.lowerBound && spot.group == stop.group.id
        }
        func spotBeside(_ stop: StripGroup, past: Bool) -> TabSpot {
            let places = places(of: stop.group.id, without: tab)
            let index = past && stop.group.isCollapsed ? places.upperBound : places.lowerBound
            return spot(moving: tab, midX: midX) { $0.index == index && isPast(stop, $0) == past }
        }

        for stop in stops where !isPast(stop, start) && isPast(stop, end) {
            let near = spotBeside(stop, past: false)
            let chip = chip(of: stop.group.id, moving: tab, to: near)
            if midX <= chip.midX || pointer <= chip.maxX { return near }
        }
        for stop in stops.reversed() where isPast(stop, start) && !isPast(stop, end) {
            let near = spotBeside(stop, past: true)
            let chip = chip(of: stop.group.id, moving: tab, to: near)
            if midX >= chip.midX || pointer >= chip.minX { return near }
        }
        return end
    }
}

// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public struct TabDrag: Equatable {
    public enum Target: Equatable { case spot(TabSpot), join(GroupID) }

    private struct Hold: Equatable {
        let group: GroupID
        let since: TimeInterval
    }

    public private(set) var target: Target?
    public private(set) var topPlace: Int?
    public private(set) var peeked: GroupID?
    private var hold: Hold?

    public init() {}

    public var nextCheck: TimeInterval? { hold.map { $0.since + WindowDrag.hoverPeriod } }

    public mutating func update(moving tab: Int, midX: CGFloat, pointer: CGPoint, in layout: StripLayout, now: TimeInterval) {
        guard StripLayout.isInTopRow(pointer) else {
            hold = nil
            topPlace = nil
            target = layout.shown == nil ? nil : .spot(layout.spot(at: layout.place(moving: tab, midX: midX), moving: tab))
            return
        }
        topPlace = layout.place(moving: tab, onTopFrom: topPlace, midX: midX, pointer: pointer.x)
        let arranged = topPlace.map { layout.moving(tab, onTopTo: $0) } ?? layout
        guard let group = arranged.group(under: pointer.x) else {
            hold = nil
            target = topPlace.map { .spot(layout.spot(onTopAt: $0, moving: tab)) }
            return
        }
        let isOwn = layout.entryIndex(of: tab).flatMap { layout.entries[$0].group?.id } == group
        target = isOwn ? nil : .join(group)
        guard group != layout.shown else { return hold = nil }
        if hold?.group != group { hold = Hold(group: group, since: now) }
        guard now - hold!.since >= WindowDrag.hoverPeriod else { return }
        hold = nil
        peeked = group
    }
}

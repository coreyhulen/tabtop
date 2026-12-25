// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public struct TabDrag: Equatable {
    public enum Target: Equatable { case spot(TabSpot), join(TabSection), newGroup }

    private struct Hold: Equatable {
        let section: TabSection
        let since: TimeInterval
    }

    public private(set) var target: Target?
    public private(set) var peeked: TabSection?
    private var hold: Hold?

    public init() {}

    public var nextCheck: TimeInterval? { hold.map { $0.since + WindowDrag.hoverPeriod } }

    public mutating func update(moving tab: Int, midX: CGFloat, pointer: CGPoint, in layout: StripLayout, now: TimeInterval) {
        guard StripLayout.isInGroupRow(pointer) else {
            hold = nil
            target = .spot(layout.spot(at: layout.place(moving: tab, midX: midX), moving: tab))
            return
        }
        let own = layout.sectionIndex(of: tab).map { layout.sections[$0] }
        switch layout.hit(pointer, activeIndex: nil) {
        case .section(let index):
            let section = layout.sections[index].id
            guard section != layout.shown else {
                hold = nil
                target = section == own?.id ? nil : .spot(layout.spot(at: layout.place(moving: tab, midX: midX), moving: tab))
                return
            }
            target = section == own?.id ? nil : .join(section)
            if hold?.section != section { hold = Hold(section: section, since: now) }
            guard now - hold!.since >= WindowDrag.hoverPeriod else { return }
            hold = nil
            peeked = section
        case .newGroup:
            hold = nil
            target = own?.group != nil && own?.tabs.count == 1 ? nil : .newGroup
        default:
            hold = nil
            target = nil
        }
    }
}

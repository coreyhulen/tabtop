// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public enum DropTarget: Equatable {
    case tab(TabID)
    case newTab(DisplayID, at: TabSpot? = nil)
    case dock(TabID, slot: Int)
}

public struct WindowDrag {
    public let window: WindowID
    public private(set) var target: DropTarget?
    public private(set) var preview: CGRect?
    private var hover: (tab: TabID, since: TimeInterval)?

    public static let hoverPeriod: TimeInterval = 1.0 / 3

    public init(window: WindowID) { self.window = window }

    public var nextCheck: TimeInterval? {
        guard let hover, target == nil else { return nil }
        return hover.since + Self.hoverPeriod
    }

    public mutating func update(pointer: CGPoint, desk: Desk, now: TimeInterval) {
        var gap: TabSpot?
        if case .newTab(_, let spot) = target { gap = spot }
        target = nil
        preview = nil
        switch desk.dropZone(at: pointer, for: window, keeping: gap) {
        case .tab(let tab): target = .tab(tab)
        case .newTab(let display, let spot): target = .newTab(display, at: spot)
        case .dock(let tab):
            if hover?.tab != tab { hover = (tab, now) }
            if now - hover!.since >= Self.hoverPeriod, let choice = desk.dockingChoice(for: window, in: tab, at: pointer) {
                target = .dock(tab, slot: choice.slot)
                preview = choice.frame
            }
            return
        case nil: break
        }
        hover = nil
    }
}

extension Desk {
    enum DropZone: Equatable { case tab(TabID), newTab(DisplayID, at: TabSpot?), dock(TabID) }

    static let dockBand: CGFloat = 24

    func dropZone(at pointer: CGPoint, for window: WindowID, keeping gap: TabSpot?) -> DropZone? {
        guard records[window] != nil, let display = displays.first(where: { $0.bounds.contains(pointer) }),
              let strip = workspaces.strip(on: display.id) else { return nil }
        let height = StripLayout.compactHeight
        let top = display.usable.minY - height
        guard pointer.y >= top, pointer.y < display.usable.minY + Self.dockBand else { return nil }
        guard pointer.y < display.usable.minY else { return docking(window, on: strip) }

        let other = workspaces.showsOther(on: display.id) ? workspaces.other(on: display.id) : nil
        let layout = StripLayout(width: display.bounds.width, count: strip.tabs.count,
                                 groups: workspaces.stripGroups(on: display.id), hasOther: other != nil, height: height)
        let x = pointer.x - display.bounds.minX
        if let spot = layout.gap(at: x, keeping: gap) { return .newTab(display.id, at: spot) }
        switch layout.hit(CGPoint(x: x, y: pointer.y - top), activeIndex: strip.activeIndex) {
        case .tab(let index), .close(let index): return landing(window, on: strip.tabs[index].id, strip)
        case .group(let index):
            let group = layout.groups[index].group
            return group.isCollapsed ? workspaces.lastUsedTab(in: group.id).flatMap { landing(window, on: $0, strip) } : nil
        case .other: return other.flatMap { landing(window, on: $0.id, strip) }
        case .plus: return .newTab(display.id, at: nil)
        case .empty: return x > layout.plus.maxX ? .newTab(display.id, at: nil) : docking(window, on: strip)
        case .desktop, .settings: return nil
        }
    }

    private func landing(_ window: WindowID, on tab: TabID, _ strip: Strip) -> DropZone? {
        if workspaces.isOther(tab) && records[window]?.isFinder == true { return nil }
        return workspaces.windows[window] == tab ? (tab == strip.activeID ? docking(window, on: strip) : nil) : .tab(tab)
    }

    private func docking(_ window: WindowID, on strip: Strip) -> DropZone? {
        let tab = strip.activeID
        guard let record = records[window], record.info.isResizable, !record.isFinder, !workspaces.desktops.contains(strip.display),
              workspaces.layout(of: tab).kind != .free,
              workspaces.windows[window] != tab || record.tile == nil else { return nil }
        return .dock(tab)
    }

    func dockingChoice(for window: WindowID, in tab: TabID, at pointer: CGPoint) -> (slot: Int, frame: CGRect)? {
        let current = workspaces.layout(of: tab)
        let count = current.slots.filter { !$0.allSatisfy { $0 == window } }.count
        let choices = (0...(count < current.kind.capacity ? count : max(count - 1, 0))).compactMap { slot -> (slot: Int, frame: CGRect)? in
            var layout = current
            layout.dock(window, at: slot)
            return frames(of: layout, in: tab)[window].map { (slot, $0) }
        }
        func distance(_ frame: CGRect) -> CGFloat { max(frame.minX - pointer.x, pointer.x - frame.maxX, 0) }
        return choices.min { (distance($0.frame), $0.frame.minY, $0.slot) < (distance($1.frame), $1.frame.minY, $1.slot) }
    }

    @discardableResult
    mutating func drop(_ window: WindowID, on target: DropTarget) -> Bool {
        guard records[window] != nil, let old = workspaces.windows[window] else { return false }
        switch target {
        case .dock(let tab, let slot):
            guard workspaces.tab(tab) != nil, workspaces.layout(of: tab).kind != .free else { return false }
            dock(window, in: tab, at: slot)
        case .tab(let tab):
            guard workspaces.tab(tab) != nil, tab != old else { return false }
            move(window, from: old, to: tab)
        case .newTab(let display, let spot):
            guard let tab = workspaces.addTab(on: display, selecting: false) else { return false }
            if let spot { workspaces.place(tab, at: spot) }
            move(window, from: old, to: tab)
        }
        return true
    }

    private mutating func move(_ window: WindowID, from old: TabID, to tab: TabID) {
        let floats = workspaces.layout(of: old).floating.contains(window)
        moveByHand(window, to: tab)
        if floats { setFloating(window, true) }
        resend(window)
    }
}

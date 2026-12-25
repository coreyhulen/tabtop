// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation

public enum DropTarget: Equatable {
    case tab(TabID)
    case newTab(DisplayID, at: TabSpot? = nil)
    case dock(TabID, slot: Int)
}

public struct StripPeek: Equatable {
    public let display: DisplayID
    public let group: GroupID

    public init(display: DisplayID, group: GroupID) {
        self.display = display
        self.group = group
    }
}

public struct WindowDrag {
    public let window: WindowID
    public private(set) var target: DropTarget?
    public private(set) var preview: CGRect?
    public private(set) var peek: StripPeek?
    private var hover: (tab: TabID, since: TimeInterval)?
    private var hold: (peek: StripPeek, since: TimeInterval)?

    public static let hoverPeriod: TimeInterval = 1.0 / 3

    public init(window: WindowID) { self.window = window }

    public var nextCheck: TimeInterval? {
        let start = hold?.since ?? (target == nil ? hover?.since : nil)
        return start.map { $0 + Self.hoverPeriod }
    }

    public mutating func update(pointer: CGPoint, desk: Desk, now: TimeInterval) {
        var gap: TabSpot?
        if case .newTab(_, let spot) = target { gap = spot }
        target = nil
        preview = nil
        updatePeek(pointer, desk, now)
        switch desk.dropZone(at: pointer, for: window, keeping: gap, peeking: peek) {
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

    private mutating func updatePeek(_ pointer: CGPoint, _ desk: Desk, _ now: TimeInterval) {
        guard desk.records[window] != nil, let (display, point) = desk.pointInStrip(pointer) else {
            peek = nil
            hold = nil
            return
        }
        if peek?.display != display.id { peek = nil }
        let layout = desk.stripLayout(on: display, peeking: peek)
        guard StripLayout.isInTopRow(point), let group = layout.group(under: point.x), group != layout.shown else {
            hold = nil
            return
        }
        let wanted = StripPeek(display: display.id, group: group)
        if hold?.peek != wanted { hold = (wanted, now) }
        guard now - hold!.since >= Self.hoverPeriod else { return }
        peek = wanted
        hold = nil
    }
}

extension Desk {
    enum DropZone: Equatable { case tab(TabID), newTab(DisplayID, at: TabSpot?), dock(TabID) }

    static let dockBand: CGFloat = 24

    func pointInStrip(_ pointer: CGPoint) -> (display: DisplayArea, point: CGPoint)? {
        guard let display = displays.first(where: { $0.bounds.contains(pointer) }) else { return nil }
        let top = display.usable.minY - StripLayout.compactHeight
        guard pointer.y >= top, pointer.y < display.usable.minY else { return nil }
        return (display, CGPoint(x: pointer.x - display.bounds.minX, y: pointer.y - top))
    }

    func stripLayout(on display: DisplayArea, peeking peek: StripPeek? = nil) -> StripLayout {
        StripLayout(width: display.bounds.width, entries: workspaces.stripEntries(on: display.id),
                    shown: peek?.display == display.id ? peek!.group : workspaces.shownGroup(on: display.id),
                    hasOther: workspaces.showsOther(on: display.id))
    }

    func dropZone(at pointer: CGPoint, for window: WindowID, keeping gap: TabSpot?, peeking peek: StripPeek? = nil) -> DropZone? {
        guard records[window] != nil else { return nil }
        guard let (display, point) = pointInStrip(pointer) else {
            guard let display = displays.first(where: { $0.bounds.contains(pointer) }), let strip = workspaces.strip(on: display.id),
                  pointer.y >= display.usable.minY, pointer.y < display.usable.minY + Self.dockBand else { return nil }
            return docking(window, on: strip)
        }
        guard let strip = workspaces.strip(on: display.id) else { return nil }
        let layout = stripLayout(on: display, peeking: peek)
        if let spot = layout.gap(at: point, keeping: gap) { return .newTab(display.id, at: spot) }
        switch layout.hit(point, activeIndex: strip.activeIndex) {
        case .tab(let index), .close(let index): return landing(window, on: strip.tabs[index].id, strip)
        case .group(let index):
            guard let tab = workspaces.lastUsedTab(in: layout.entries[index].group!.id), tab != strip.activeID else { return nil }
            return landing(window, on: tab, strip)
        case .other: return workspaces.other(on: display.id).flatMap { landing(window, on: $0.id, strip) }
        case .plus: return .newTab(display.id, at: layout.endOfRow)
        case .empty: return layout.plus.map { point.x > $0.maxX } == true ? .newTab(display.id, at: layout.endOfRow) : docking(window, on: strip)
        case .topPlus: return .newTab(display.id, at: layout.endOfTopRow)
        case .emptyTop: return point.x > layout.topPlus.maxX ? .newTab(display.id, at: layout.endOfTopRow) : nil
        case .desktop, .settings: return nil
        }
    }

    private func landing(_ window: WindowID, on tab: TabID, _ strip: Strip) -> DropZone? {
        return workspaces.windows[window] == tab ? (tab == strip.activeID ? docking(window, on: strip) : nil) : .tab(tab)
    }

    private func docking(_ window: WindowID, on strip: Strip) -> DropZone? {
        let tab = strip.activeID
        guard let record = records[window], record.info.isResizable, !workspaces.desktops.contains(strip.display),
              workspaces.layout(of: tab).kind != .free,
              workspaces.windows[window] != tab || record.tile == nil else { return nil }
        return .dock(tab)
    }

    func dockingChoice(for window: WindowID, in tab: TabID, at pointer: CGPoint) -> (slot: Int, frame: CGRect)? {
        let current = workspaces.layout(of: tab)
        let count = current.slots.filter { !$0.allSatisfy { $0 == window } }.count
        let last = current.kind.keepsAreas ? current.kind.capacity - 1 : count < current.kind.capacity ? count : max(count - 1, 0)
        let choices = (0...last).compactMap { slot -> (slot: Int, frame: CGRect)? in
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

// SPDX-License-Identifier: MIT

import CoreGraphics

extension Desk {
    static let smallestPlace = CGSize(width: 100, height: 60)
    static let titleBarHeight: CGFloat = 30

    public func tabArea(of tab: TabID) -> CGRect? { area(of: tab)?.usable }

    mutating func place(_ id: WindowID, at frame: CGRect) throws {
        func need(_ condition: Bool, _ problem: String) throws { if !condition { throw ActionError.refused(problem) } }
        guard let record = records[id], let tab = workspaces.windows[id], let area = tabArea(of: tab) else { throw ActionError.refused("Tabtop does not manage that window.") }
        try need(record.canMove, "That window is minimized or in full screen, so it has no place in the tab.")
        try need(workspaces.layout(of: tab).kind == .free || isFloating(id) && !isMaximized(id), "That window is tiled, so the layout decides its place. Float it first.")
        try need(record.info.isResizable || Fit.close(frame.size, record.home.size), "That window has a fixed size. Only its position can change.")
        let size = "The tab area is \(Int(area.width)) by \(Int(area.height)) points"
        try need([frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite), "The place is not a number.")
        try need(frame.width >= Self.smallestPlace.width && frame.height >= Self.smallestPlace.height,
                 "A window is at least \(Int(Self.smallestPlace.width)) by \(Int(Self.smallestPlace.height)) points.")
        try need(frame.width <= area.width + 1 && frame.height <= area.height + 1, "That is larger than the tab. \(size).")
        let visible = min(frame.maxX, area.maxX) - max(frame.minX, area.minX)
        try need(frame.minY >= area.minY - 0.5 && frame.minY + Self.titleBarHeight <= area.maxY && visible >= min(Self.smallestPlace.width, frame.width),
                 "The title bar would be out of reach there. \(size), and 0, 0 is its top left corner.")
        records[id]!.home = frame
        records[id]!.floatFrame = frame
        records[id]!.invalidate()
    }

    mutating func order(_ places: [[WindowID]], in tab: TabID) {
        let ids = places.flatMap { $0 }
        for id in ids {
            if records[id]!.tile == nil { records[id]!.floatFrame = records[id]!.home }
            if workspaces.windows[id] != tab { moveByHand(id, to: tab) }
            records[id]!.settledTab = tab
        }
        editLayout(of: tab) { $0.order(places) }
        ids.forEach { resend($0) }
    }

    public mutating func arrange() { workspaces.allTabs.forEach { layOut($0) } }

    public func hasSameSetup(as other: Desk) -> Bool {
        func setup(_ desk: Desk) -> Config {
            var config = desk.config
            for index in (config.groups ?? []).indices { config.groups![index].collapsed = nil }
            return config
        }
        guard setup(self) == setup(other) else { return false }
        let sorted = Set((workspaces.titleRules + other.workspaces.titleRules).map(\.bundleID))
        let shared = Set(records.filter { other.records[$0.key] != nil && !sorted.contains($0.value.info.bundleID) }.keys)
        guard shared.allSatisfy({ workspaces.windows[$0] == other.workspaces.windows[$0] && isFloating($0) == other.isFloating($0) && isMaximized($0) == other.isMaximized($0)
            && isFilling($0) == other.isFilling($0) })
        else { return false }
        return workspaces.strips.flatMap(\.tabs).allSatisfy { tab in
            let (mine, theirs) = (workspaces.layout(of: tab.id).slots.flatMap { $0 }, other.workspaces.layout(of: tab.id).slots.flatMap { $0 })
            return mine.filter { shared.contains($0) && theirs.contains($0) } == theirs.filter { shared.contains($0) && mine.contains($0) }
        }
    }

    public mutating func putBack(_ before: Desk, changedTo after: Desk) {
        let height = workspaces.settings.stripHeight
        workspaces = workspaces.putBack(before.workspaces, changedTo: after.workspaces)
        for (id, record) in records {
            records[id]!.settledTab = workspaces.windows[id]
            guard let was = before.records[id], was.tile == nil else { continue }
            if record.tile != nil {
                records[id]!.floatFrame = was.home
            } else if after.records[id].map({ $0.tile != nil || Fit.close($0.home, record.home) }) ?? true, !Fit.close(was.home, record.home) {
                records[id]!.home = was.home
                records[id]!.floatFrame = was.floatFrame
                records[id]!.invalidate()
            }
        }
        let added = workspaces.settings.stripHeight - height
        if added != 0 { displaysChanged(to: displays.map { $0.reservingStrip(added) }) }
        arrange()
    }
}

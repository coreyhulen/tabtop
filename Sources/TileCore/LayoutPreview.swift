// SPDX-License-Identifier: MIT

import CoreGraphics

public struct LayoutPreview: Equatable {
    public struct Tile: Equatable, Identifiable {
        public let slot: Int
        public let column: Int
        public let row: Int
        public let frame: CGRect
        public let windows: [WindowID]
        public let front: WindowID
        public var id: Int { slot }
    }

    public struct Border: Equatable, Identifiable {
        public let column: Int
        public let row: Int?
        public let line: CGRect
        public var id: String { "\(column).\(row.map(String.init) ?? "")" }
        public var movesSideways: Bool { row == nil }
    }

    public let kind: LayoutKind
    public let area: CGRect
    public let gap: CGFloat
    public let tilesNewWindows: Bool
    public let tiles: [Tile]
    public let floating: [WindowID]
    public let away: [WindowID]
    public let maximized: WindowID?

    public var places: [[WindowID]] { tiles.map(\.windows) }
    public var isTiled: Bool { kind != .free }
    public var room: Int { max(kind.capacity - tiles.count, 0) }
    public func tile(of window: WindowID) -> Tile? { tiles.first { $0.windows.contains(window) } }

    public func neighbor(of tile: Tile, on side: Side) -> Tile? {
        let others = tiles.filter { $0 != tile }.map { ($0.front, $0.frame) }
        return TabLayout.neighbor(of: tile.frame, on: side, among: Dictionary(uniqueKeysWithValues: others)).flatMap(self.tile(of:))
    }

    var columnCount: Int { (tiles.map(\.column).max() ?? -1) + 1 }
    func rows(in column: Int) -> [Tile] { tiles.filter { $0.column == column }.sorted { $0.row < $1.row } }

    public var columns: [CGFloat] { Self.portions((0..<columnCount).map { rows(in: $0)[0].frame.width }) }
    public func heights(in column: Int) -> [CGFloat] { Self.portions(rows(in: column).map(\.frame.height)) }

    private static func portions(_ lengths: [CGFloat]) -> [CGFloat] {
        let total = lengths.reduce(0, +)
        return lengths.map { $0 / max(total, 1) }
    }

    public var borders: [Border] {
        let inner = area.insetBy(dx: gap, dy: gap)
        return (0..<columnCount).flatMap { column -> [Border] in
            let own = rows(in: column)
            let right = own[0].frame.maxX
            let sideways = column + 1 < columnCount ? [Border(column: column, row: nil, line: CGRect(x: right, y: inner.minY, width: gap, height: inner.height))] : []
            return sideways + own.dropLast().map {
                Border(column: column, row: $0.row, line: CGRect(x: $0.frame.minX, y: $0.frame.maxY, width: $0.frame.width, height: gap))
            }
        }
    }
}

extension Desk {
    public func preview(of tab: TabID) -> LayoutPreview? {
        guard workspaces.tab(tab) != nil, !workspaces.isOther(tab), let area = tabArea(of: tab) else { return nil }
        let layout = workspaces.layout(of: tab)
        let ids = workspaces.windows(in: tab).filter { records[$0] != nil }
        let frames = frames(of: layout, in: tab)
        let visible = layout.kind == .free ? [] : layout.slots.map { $0.filter { frames[$0] != nil } }.filter { !$0.isEmpty }
        let shape = layout.kind.columns(for: visible.count)
        var tiles: [LayoutPreview.Tile] = []
        for (column, slots) in shape.enumerated() {
            for (row, slot) in slots.enumerated() {
                let windows = visible[slot]
                tiles.append(.init(slot: slot, column: column, row: row, frame: frames[windows[0]]!, windows: windows,
                                   front: workspaces.recent.first(where: windows.contains) ?? windows[0]))
            }
        }
        let loose = ids.filter { frames[$0] == nil }.sorted { (workspaces.joinOrder($0), $0) < (workspaces.joinOrder($1), $1) }
        return LayoutPreview(kind: layout.kind, area: area, gap: layout.gap, tilesNewWindows: layout.tilesNewWindows,
                             tiles: tiles.sorted { $0.slot < $1.slot }, floating: loose.filter { records[$0]!.isPresent },
                             away: loose.filter { !records[$0]!.isPresent }, maximized: layout.maximized)
    }
}

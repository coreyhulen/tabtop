// SPDX-License-Identifier: MIT

import CoreGraphics

public struct LayoutPreview: Equatable {
    public struct Tile: Equatable, Identifiable {
        public let slot: Int
        public let area: Int
        public let column: Int
        public let row: Int
        public let frame: CGRect
        public let windows: [WindowID]
        public let front: WindowID
        public var id: Int { slot }
    }

    public struct EmptyArea: Equatable, Identifiable {
        public let area: Int
        public let column: Int
        public let row: Int
        public let frame: CGRect
        public let waiting: AppRule?
        public var id: Int { area }
    }

    private struct Cell {
        let column: Int
        let row: Int
        let frame: CGRect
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
    public let emptyAreas: [EmptyArea]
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

    public func emptyArea(at point: CGPoint) -> EmptyArea? {
        func distance(_ frame: CGRect) -> CGFloat {
            hypot(max(frame.minX - point.x, point.x - frame.maxX, 0), max(frame.minY - point.y, point.y - frame.maxY, 0))
        }
        guard let nearest = emptyAreas.min(by: { distance($0.frame) < distance($1.frame) }) else { return nil }
        return tiles.contains { distance($0.frame) <= distance(nearest.frame) } ? nil : nearest
    }

    public func emptyArea(from tile: Tile, on side: Side) -> EmptyArea? {
        let frames = Dictionary(uniqueKeysWithValues: emptyAreas.map { (WindowID($0.area), $0.frame) }
            + tiles.filter { $0 != tile }.map { (WindowID($0.area), $0.frame) })
        let next = TabLayout.neighbor(of: tile.frame, on: side, among: frames)
        return emptyAreas.first { WindowID($0.area) == next }
    }

    var areaCount: Int { tiles.count + emptyAreas.count }
    private var cells: [Cell] {
        tiles.map { Cell(column: $0.column, row: $0.row, frame: $0.frame) } + emptyAreas.map { Cell(column: $0.column, row: $0.row, frame: $0.frame) }
    }
    private var columnCount: Int { (cells.map(\.column).max() ?? -1) + 1 }
    private func rows(in column: Int) -> [Cell] { cells.filter { $0.column == column }.sorted { $0.row < $1.row } }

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
    public func preview(of tab: TabID, showsEmptyAreas: Bool = false) -> LayoutPreview? {
        guard workspaces.tab(tab) != nil, !workspaces.isOther(tab), let area = tabArea(of: tab) else { return nil }
        let layout = workspaces.layout(of: tab)
        let ids = workspaces.windows(in: tab).filter { records[$0] != nil }
        let frames = frames(of: layout, in: tab)
        let visible = layout.kind == .free ? [] : layout.slots.map { $0.filter { frames[$0] != nil } }.filter { !$0.isEmpty }
        let contents = showsEmptyAreas ? areaContents(of: layout, visible, in: tab) : visible.indices.map { .slot($0) }
        let areaFrames = contents.count == visible.count ? nil : layout.frames(ofAreas: contents.count, in: area, setup: setup)
        var tiles: [LayoutPreview.Tile] = []
        var emptyAreas: [LayoutPreview.EmptyArea] = []
        for (column, places) in layout.kind.columns(for: contents.count).enumerated() {
            for (row, place) in places.enumerated() {
                switch contents[place] {
                case .slot(let slot):
                    let windows = visible[slot]
                    tiles.append(.init(slot: slot, area: place + 1, column: column, row: row, frame: areaFrames?[place] ?? frames[windows[0]]!, windows: windows,
                                       front: workspaces.recent.first(where: windows.contains) ?? windows[0]))
                case .empty(let waiting):
                    emptyAreas.append(.init(area: place + 1, column: column, row: row, frame: areaFrames![place], waiting: waiting))
                }
            }
        }
        let loose = ids.filter { frames[$0] == nil }.sorted { (workspaces.joinOrder($0), $0) < (workspaces.joinOrder($1), $1) }
        return LayoutPreview(kind: layout.kind, area: area, gap: layout.gap, tilesNewWindows: layout.tilesNewWindows,
                             tiles: tiles.sorted { $0.slot < $1.slot }, emptyAreas: emptyAreas.sorted { $0.area < $1.area }, floating: loose.filter { records[$0]!.isPresent },
                             away: loose.filter { !records[$0]!.isPresent }, maximized: layout.maximized)
    }

    private enum AreaContent { case slot(Int), empty(waiting: AppRule?) }

    private func areaContents(of layout: TabLayout, _ visible: [[WindowID]], in tab: TabID) -> [AreaContent] {
        let count = layout.kind == .even ? max(visible.count, 1) : layout.kind.capacity
        guard visible.count < count else { return visible.indices.map { .slot($0) } }
        let areas = areas(in: tab)
        let taken = visible.map { slot in slot.compactMap { layout.reservedArea($0, areas) }.min() }
        var waiting: [(rule: AppRule, area: Int)] = []
        for row in rulesWaitingForAWindow(in: tab) where !row.floats && waiting.count < count - visible.count {
            guard let area = row.area.map({ min($0, count) }), !waiting.contains(where: { $0.area == area }),
                  !taken.contains(where: { $0.map { min($0, count) } == area }) else { continue }
            waiting.append((row.rule, area))
        }
        let contents = visible.indices.map { AreaContent.slot($0) } + waiting.map { .empty(waiting: $0.rule) }
        let free = Array(repeating: AreaContent.empty(waiting: nil), count: count - contents.count)
        return TabLayout.orderByArea(taken + waiting.map(\.area) + free.map { _ in nil }).map { (contents + free)[$0] }
    }

    public func rulesWaitingForAWindow(in tab: TabID) -> [RuleRow] {
        let present = Set(workspaces.windows(in: tab).compactMap(rule(of:)))
        return workspaces.rules.filter { row in
            if case .all = row.rule { return false }
            return row.tab == tab && !present.contains(row.rule)
        }
    }
}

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
    public var seating: [[WindowID]] { (0..<(kind == .even ? tiles.count : areaCount)).map { slot in tiles.first { $0.slot == slot }?.windows ?? [] } }
    public var isTiled: Bool { kind != .free }
    public var room: Int { max(kind.capacity - tiles.count, 0) }
    public func tile(of window: WindowID) -> Tile? { tiles.first { $0.windows.contains(window) } }

    public func neighbor(of tile: Tile, on side: Side) -> Tile? {
        let others = tiles.filter { $0 != tile }.map { ($0.front, $0.frame) }
        return TabLayout.neighbor(of: tile.frame, on: side, among: Dictionary(uniqueKeysWithValues: others)).flatMap(self.tile(of:))
    }

    private static func distance(_ point: CGPoint, _ frame: CGRect) -> CGFloat {
        hypot(max(frame.minX - point.x, point.x - frame.maxX, 0), max(frame.minY - point.y, point.y - frame.maxY, 0))
    }

    func nearestTile(to point: CGPoint) -> Tile? {
        tiles.min { Self.distance(point, $0.frame) < Self.distance(point, $1.frame) }
    }

    public func emptyArea(at point: CGPoint) -> EmptyArea? {
        guard let nearest = emptyAreas.min(by: { Self.distance(point, $0.frame) < Self.distance(point, $1.frame) }) else { return nil }
        return tiles.contains { Self.distance(point, $0.frame) <= Self.distance(point, nearest.frame) } ? nil : nearest
    }

    public var canAddColumn: Bool {
        let waiting = emptyAreas.filter { $0.waiting != nil }.count
        return kind == .even && tiles.count + waiting > 0 && tiles.count + waiting < kind.capacity
    }

    public func area(waitingFor rule: AppRule) -> Int? { emptyAreas.first { $0.waiting == rule }?.area }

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
        guard kind.keepsAreas || !tiles.isEmpty else { return [] }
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
        let ids = workspaces.windows(in: tab).filter { records[$0] != nil && !isDialog($0) }
        let areas = areas(of: layout, in: tab)
        let waiting = areas.contains { $0.windows.isEmpty } ? rulesWaitingForAWindow(in: tab).filter { !$0.floats && $0.area != nil } : []
        var tiles: [LayoutPreview.Tile] = []
        var emptyAreas: [LayoutPreview.EmptyArea] = []
        for (column, places) in layout.kind.columns(for: areas.count).enumerated() {
            for (row, place) in places.enumerated() {
                let (windows, frame) = areas[place]
                if windows.isEmpty {
                    emptyAreas.append(.init(area: place + 1, column: column, row: row, frame: frame,
                                            waiting: waiting.filter { min($0.area!, areas.count) == place + 1 }.min { $0.area! < $1.area! }?.rule))
                } else {
                    tiles.append(.init(slot: place, area: place + 1, column: column, row: row, frame: frame, windows: windows,
                                       front: workspaces.recent.first(where: windows.contains) ?? windows[0]))
                }
            }
        }
        if layout.kind == .even, tiles.isEmpty, waiting.count > 1 {
            let rules = waiting.enumerated().sorted { ($0.element.area!, $0.offset) < ($1.element.area!, $1.offset) }.prefix(layout.kind.capacity).map(\.element.rule)
            let inner = area.insetBy(dx: layout.gap, dy: layout.gap)
            let width = (inner.width - layout.gap * CGFloat(rules.count - 1)) / CGFloat(rules.count)
            emptyAreas = rules.enumerated().map { index, rule in
                let frame = CGRect(x: inner.minX + CGFloat(index) * (width + layout.gap), y: inner.minY, width: width, height: inner.height)
                return .init(area: index + 1, column: index, row: 0, frame: frame, waiting: rule)
            }
        }
        let tiled = Set(tiles.flatMap(\.windows))
        let loose = ids.filter { !tiled.contains($0) }.sorted { (workspaces.joinOrder($0), $0) < (workspaces.joinOrder($1), $1) }
        return LayoutPreview(kind: layout.kind, area: area, gap: layout.gap, tilesNewWindows: layout.tilesNewWindows,
                             tiles: tiles.sorted { $0.slot < $1.slot }, emptyAreas: emptyAreas.sorted { $0.area < $1.area }, floating: loose.filter { records[$0]!.isPresent },
                             away: loose.filter { !records[$0]!.isPresent }, maximized: layout.maximized)
    }

    public var rulesFromLeftToRight: [RuleRow] {
        let rows = workspaces.rules
        var places = [[CGFloat]](repeating: [], count: rows.count)
        for tab in Set(rows.compactMap(\.tab)) {
            let preview = preview(of: tab)
            let own = Dictionary(grouping: workspaces.windows(in: tab).filter { records[$0] != nil }) { rule(of: $0) }
            for (index, row) in rows.enumerated() where row.tab == tab {
                places[index] = place(of: row, windows: own[row.rule] ?? [], in: preview)
            }
        }
        return rows.indices.sorted { left, right in
            places[left] == places[right] ? left < right : places[left].lexicographicallyPrecedes(places[right])
        }.map { rows[$0] }
    }

    private func place(of row: RuleRow, windows: [WindowID], in preview: LayoutPreview?) -> [CGFloat] {
        func key(_ rank: CGFloat, _ frame: CGRect, _ area: Int) -> [CGFloat] { [rank, frame.minX, frame.minY, CGFloat(area)] }
        let tiles = windows.compactMap { preview?.tile(of: $0) }.map { key(0, $0.frame, row.area ?? $0.area) }
        if let first = tiles.min(by: { $0.lexicographicallyPrecedes($1) }) { return first }
        if let area = row.area, !row.floats, preview?.isTiled != false {
            let areas = (preview?.tiles.map { ($0.area, $0.frame) } ?? []) + (preview?.emptyAreas.map { ($0.area, $0.frame) } ?? [])
            return key(0, areas.first { $0.0 == min(area, areas.count) }?.1 ?? .zero, area)
        }
        let loose = windows.compactMap { records[$0] }.map { key(1, $0.home, 0) }
        return loose.min { $0.lexicographicallyPrecedes($1) } ?? key(2, .zero, 0)
    }

    public func rulesWaitingForAWindow(in tab: TabID) -> [RuleRow] {
        let present = Set(workspaces.windows(in: tab).compactMap(rule(of:)))
        return workspaces.rules.filter { row in
            if case .all = row.rule { return false }
            return row.tab == tab && !present.contains(row.rule)
        }
    }
}

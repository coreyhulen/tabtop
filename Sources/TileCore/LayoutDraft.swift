// SPDX-License-Identifier: MIT

import CoreGraphics

public struct LayoutDraft: Equatable {
    public enum Drop: Equatable { case swap(with: WindowID), stack(on: Int), insert(at: Int), replace(Int) }

    private struct Split: Equatable {
        var columns: [CGFloat]
        var rows: [Int: [CGFloat]] = [:]
    }

    private struct SplitKey: Hashable {
        let kind: LayoutKind
        let count: Int
    }

    public let tab: TabID
    public var name: String?
    public var color: TabColor??
    public var icon: String??
    public var gap: CGFloat?
    public var tilesNewWindows: Bool?
    public var display: DisplayID?
    public var duplicates = false
    private var fill: [WindowID: Bool] = [:]
    private var kind: LayoutKind?
    private var startsFromStandardSizes = false
    private var places: [[WindowID]]?
    private var floats: [WindowID: Bool] = [:]
    private var splits: [SplitKey: Split] = [:]
    private var rules: [Action] = []
    private var titlePins: [WindowID: AppRule] = [:]
    private var movedTo: [WindowID: Int] = [:]
    private var crowdedOut: [WindowID] = []

    public static let snaps: [CGFloat] = [0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75]
    static let snapDistance: CGFloat = 0.015

    public init(tab: TabID) { self.tab = tab }

    public mutating func choose(_ new: LayoutKind, from preview: LayoutPreview, keeping pinned: Set<WindowID> = []) {
        kind = new
        startsFromStandardSizes = true
        splits = splits.filter { $0.key.kind != new }
        guard let old = places else { return }
        let shown = Array((preview.isTiled ? preview.places : old).joined())
        let windows = shown + crowdedOut.filter { !shown.contains($0) }
        guard new != .free else { return places = windows.map { [$0] } }
        let staying = Set((windows.filter(pinned.contains) + windows.filter { !pinned.contains($0) }).prefix(new.capacity))
        crowdedOut = windows.filter { !staying.contains($0) }
        for window in windows { floats[window] = !staying.contains(window) }
        places = windows.filter(staying.contains).map { [$0] }
    }

    public mutating func reset(from preview: LayoutPreview, keeping pinned: Set<WindowID> = []) { choose(.even, from: preview, keeping: pinned) }

    public var showsAnotherView: Bool { duplicates || display != nil || !fill.isEmpty }

    public mutating func fillScreen(_ window: WindowID, _ value: Bool) { fill = [window: value] }

    public mutating func change(_ rule: Action) {
        rules.append(rule)
        if case .alwaysFloatWindow(let window, _) = rule { floats[window] = nil }
        if case .floatRule = rule { floats = [:] }
    }

    public mutating func setFloats(_ rule: AppRule, _ value: Bool, windows: [WindowID]) {
        rules.append(.floatRule(rule, value))
        for window in windows { floats[window] = nil }
    }

    public mutating func reserve(_ area: Int?, for rule: AppRule, window: WindowID?, from preview: LayoutPreview) {
        rules.append(.setRuleArea(rule, area))
        guard let area, let window else { return }
        movedTo[window] = nil
        floats[window] = nil
        guard places != nil else { return }
        var new = Self.without(window, preview.places)
        if new.count < preview.kind.capacity {
            new.insert([window], at: min(area - 1, new.count))
        } else {
            let slot = min(area, new.count) - 1
            for other in new[slot] { floats[other] = true }
            new[slot] = [window]
        }
        places = new
    }

    public mutating func pin(_ window: WindowID, _ app: String, title: String, area: Int?) {
        let rule = AppRule.title(app, contains: title.trimmingCharacters(in: .whitespacesAndNewlines))
        change(.addTitleRule(app, contains: title, to: tab))
        change(.setRuleArea(rule, area))
        titlePins[window] = rule
    }

    public func titlePin(of window: WindowID) -> AppRule? { titlePins[window] }

    private func followMoves(_ places: [[WindowID]], in desk: Desk) -> [Action] {
        let kind = desk.workspaces.layout(of: tab).kind
        let followsOrder = kind == .even || places.count == kind.capacity
        let rows = desk.workspaces.rules.filter { $0.tab == tab && $0.area != nil }
        return places.enumerated().flatMap { index, windows in
            windows.compactMap { window in
                guard places.count == kind.capacity || movedTo[window] != nil, let rule = titlePins[window] ?? desk.rule(of: window),
                      let row = rows.first(where: { $0.rule == rule }) else { return nil }
                let area = followsOrder ? index + 1 : movedTo[window]!
                return row.area == area ? nil : .setRuleArea(rule, area)
            }
        }
    }

    public mutating func float(_ window: WindowID, from preview: LayoutPreview) {
        places = Self.without(window, preview.places)
        floats[window] = true
        crowdedOut.removeAll { $0 == window }
    }

    private static func without(_ window: WindowID, _ places: [[WindowID]]) -> [[WindowID]] {
        places.map { $0.filter { $0 != window } }.filter { !$0.isEmpty }
    }

    public mutating func tile(_ window: WindowID, _ drop: Drop, from preview: LayoutPreview) {
        var new = preview.places
        let isTiled = preview.tile(of: window) != nil
        switch drop {
        case .swap(let other):
            guard other != window else { return }
            new = new.map { $0.map { $0 == other ? window : $0 == window ? other : $0 } }
            if !isTiled { floats[other] = true }
        case .stack(let slot):
            guard new.indices.contains(slot), !new[slot].contains(window) else { return }
            new[slot].append(window)
            for index in new.indices where index != slot { new[index].removeAll { $0 == window } }
            new.removeAll(where: \.isEmpty)
        case .insert(let slot):
            new = Self.without(window, new)
            if new.count < preview.kind.capacity {
                new.insert([window], at: min(max(slot, 0), new.count))
            } else {
                let last = min(max(slot, 0), new.count - 1)
                for other in new[last] { floats[other] = true }
                new[last] = [window]
            }
        case .replace(let slot):
            guard new.indices.contains(slot), !new[slot].contains(window) else { return }
            if let own = preview.tile(of: window), own.windows.count == 1 {
                new.swapAt(own.slot, slot)
            } else {
                for other in new[slot] { floats[other] = true }
                new = new.map { $0.filter { $0 != window } }
                new[slot] = [window]
            }
        }
        rememberAreas(of: window, drop, new, in: preview)
        places = new
        floats[window] = false
        crowdedOut.removeAll { $0 == window }
    }

    private mutating func rememberAreas(of window: WindowID, _ drop: Drop, _ new: [[WindowID]], in preview: LayoutPreview) {
        guard !preview.emptyAreas.isEmpty else {
            for (slot, windows) in new.enumerated() {
                for id in windows where id == window || preview.tile(of: id)?.slot != slot { movedTo[id] = slot + 1 }
            }
            return
        }
        let target: LayoutPreview.Tile?
        switch drop {
        case .swap(let other): target = preview.tile(of: other)
        case .stack(let slot), .replace(let slot): target = preview.tiles.first { $0.slot == slot }
        case .insert: target = nil
        }
        movedTo[window] = target?.area
        guard let target, let own = preview.tile(of: window), own != target else { return }
        for id in target.windows where new.contains(where: { $0.contains(id) && !$0.contains(window) }) { movedTo[id] = own.area }
    }

    public static func drop(_ window: WindowID, at point: CGPoint, in preview: LayoutPreview) -> Drop? {
        guard preview.isTiled else { return nil }
        guard !preview.tiles.isEmpty else { return .insert(at: 0) }
        func distance(_ frame: CGRect) -> CGFloat {
            hypot(max(frame.minX - point.x, point.x - frame.maxX, 0), max(frame.minY - point.y, point.y - frame.maxY, 0))
        }
        let tile = preview.tiles.min { distance($0.frame) < distance($1.frame) }!
        let inside = tile.frame.insetBy(dx: tile.frame.width * 0.2, dy: tile.frame.height * 0.2)
        let own = preview.tile(of: window)
        if own == tile, tile.windows.count == 1 { return nil }
        if own == tile {
            guard !inside.contains(point), preview.room > 0 else { return nil }
            return .insert(at: point.x < tile.frame.midX ? tile.slot : tile.slot + 1)
        }
        if own?.windows.count != 1, preview.room > 0, preview.emptyAreas.isEmpty { return .insert(at: point.x < tile.frame.midX ? tile.slot : tile.slot + 1) }
        return .replace(tile.slot)
    }

    public mutating func move(_ border: LayoutPreview.Border, to point: CGPoint, in preview: LayoutPreview) {
        let isSideways = border.movesSideways
        let inner = preview.area.insetBy(dx: preview.gap, dy: preview.gap)
        let index = border.row ?? border.column
        var sizes = isSideways ? preview.columns : preview.heights(in: border.column)
        let length = (isSideways ? inner.width : inner.height) - preview.gap * CGFloat(sizes.count - 1)
        let start = isSideways ? inner.minX : inner.minY
        guard sizes.indices.contains(index + 1), length > 0 else { return }
        let position = ((isSideways ? point.x : point.y) - start - preview.gap * (CGFloat(index) + 0.5)) / length
        let before = sizes[..<index].reduce(0, +)
        let both = sizes[index] + sizes[index + 1]
        let least = min((isSideways ? TabLayout.smallest.width : TabLayout.smallest.height) / length, both / 2)
        let snapped = Self.snaps.min { abs($0 - position) < abs($1 - position) }.flatMap { abs($0 - position) <= Self.snapDistance ? $0 : nil }
        sizes[index] = min(max((snapped ?? position) - before, least), both - least)
        sizes[index + 1] = both - sizes[index]
        let key = SplitKey(kind: preview.kind, count: preview.areaCount)
        var split = splits[key] ?? Split(columns: preview.columns)
        if isSideways { split.columns = sizes } else { split.rows[border.column] = sizes }
        splits[key] = split
    }

    public func applied(to desk: Desk) -> (desk: Desk, actions: [Action]) {
        var next = desk
        next.arrange()
        var actions: [Action] = []
        func act(_ action: Action) {
            guard (try? next.perform(action)) != nil else { return }
            next.arrange()
            actions.append(action)
        }
        guard let old = next.workspaces.tab(tab), !next.workspaces.isOther(tab) else { return (desk, []) }
        var layout: TabLayout { next.workspaces.layout(of: tab) }
        let wasMaximized = layout.maximized
        if let display, display != next.workspaces.strip(holding: tab)?.display { act(.sendTab(tab, to: display)) }

        if let name, name.trimmingCharacters(in: .whitespacesAndNewlines) != (old.hasOwnName ? old.name : "") { act(.renameTab(tab, name)) }
        if let color, color != old.color {
            act(.colorTab(tab, color))
            if let color, color.custom != nil { act(.rememberColor(color)) }
        }
        if let icon, icon != old.icon { act(.iconTab(tab, icon)) }
        if let gap, gap != layout.gap { act(.setGap(tab, gap)) }
        if let tilesNewWindows, tilesNewWindows != layout.tilesNewWindows { act(.tileNewWindows(tab, tilesNewWindows)) }
        rules.forEach { act($0) }

        let count = actions.count
        if let kind, kind != layout.kind { act(.setLayout(tab, kind)) }
        let tiledBefore = Set(next.preview(of: tab)?.places.joined() ?? [].joined())
        for (window, value) in floats.sorted(by: { ($0.value ? 0 : 1, $0.key) < ($1.value ? 0 : 1, $1.key) }) where next.workspaces.windows[window] == tab && next.canFloat(window) && next.isFloating(window) != value {
            act(.floatWindow(window, value))
        }
        if let places, let now = next.preview(of: tab), now.isTiled {
            let tiled = tiledBefore.union(now.places.joined()).union(floats.filter { !$0.value }.keys).filter {
                floats[$0] != true && next.workspaces.windows[$0] == tab && next.canFloat($0) && next.records[$0]?.isPresent == true
            }
            let wanted = places.map { $0.filter(tiled.contains) }.filter { !$0.isEmpty }
            let listed = Set(wanted.joined())
            followMoves(wanted, in: next).forEach { act($0) }
            let mine = (next.preview(of: tab) ?? now).places.map { $0.filter(listed.contains) }.filter { !$0.isEmpty }
            if !wanted.isEmpty, wanted != mine { act(.orderWindows(tab, wanted)) }
        }
        if startsFromStandardSizes, next.hasCustomSizes(tab) { act(.evenOut(tab)) }
        if let shown = next.preview(of: tab) {
            for count in Set([shown.tiles.count, shown.kind.capacity]).sorted() {
                guard let split = splits[SplitKey(kind: shown.kind, count: count)], let sizes = next.sizes(of: tab, windows: count) else { continue }
                if split.columns.count == sizes.columns.count, !Self.same(split.columns, sizes.columns) { act(.setColumns(tab, split.columns)) }
                for (column, heights) in split.rows.sorted(by: { $0.key < $1.key }) where sizes.rows.indices.contains(column) && !Self.same(heights, sizes.rows[column]) {
                    act(.setRows(tab, column: column, heights))
                }
            }
        }
        if actions.count > count, let wasMaximized, layout.maximized == wasMaximized { act(.maximizeWindow(wasMaximized, false)) }
        for (window, value) in fill where next.workspaces.windows[window] == tab && next.isFilling(window) != value { act(.fillScreen(window, value)) }
        if duplicates { act(.newTab(after: tab, copying: tab)) }
        return (next, actions)
    }

    private static func same(_ first: [CGFloat], _ second: [CGFloat]?) -> Bool {
        guard let second, first.count == second.count else { return false }
        return zip(first, second).allSatisfy { abs($0 - $1) < 0.0005 }
    }
}

extension Desk {
    func hasCustomSizes(_ tab: TabID) -> Bool {
        let kind = workspaces.layout(of: tab).kind
        guard kind != .free, let now = sizes(of: tab) else { return !workspaces.layout(of: tab).shares.isEmpty }
        return [now, sizes(of: tab, windows: kind.capacity)!].contains {
            Shares(columns: $0.columns, rows: $0.rows) != .standard(kind, $0.rows.joined().count)
        }
    }
}

// SPDX-License-Identifier: MIT

import CoreGraphics

public enum Side: String, CaseIterable { case left, right, up, down }

public enum LayoutKind: String, Codable, CaseIterable {
    case even, halves, narrowWide, wideNarrow, thirds, widePlusTwo, wideMiddle, wideRight, grid, largeLeft, largeRight, splitRight, splitLeft, rows, free

    static let cycle: [LayoutKind] = [.even, .widePlusTwo, .grid, .free]

    public var next: LayoutKind {
        guard let index = Self.cycle.firstIndex(of: self) else { return .even }
        return Self.cycle[(index + 1) % Self.cycle.count]
    }

    public var capacity: Int {
        switch self {
        case .even, .grid, .splitRight, .splitLeft: return 4
        case .thirds, .widePlusTwo, .wideMiddle, .wideRight, .largeLeft, .largeRight: return 3
        case .halves, .narrowWide, .wideNarrow, .rows: return 2
        case .free: return 0
        }
    }

    public static let mostAreas = 4

    public var areaNames: [String] {
        switch self {
        case .even: return ["left", "second", "third", "right"]
        case .halves, .narrowWide, .wideNarrow: return ["left", "right"]
        case .thirds, .widePlusTwo, .wideMiddle, .wideRight: return ["left", "middle", "right"]
        case .grid: return ["top-left", "top-right", "bottom-left", "bottom-right"]
        case .largeLeft: return ["left", "top-right", "bottom-right"]
        case .largeRight: return ["top-left", "bottom-left", "right"]
        case .splitRight: return ["left", "middle", "top-right", "bottom-right"]
        case .splitLeft: return ["top-left", "bottom-left", "middle", "right"]
        case .rows: return ["top", "bottom"]
        case .free: return []
        }
    }

    public func areaName(_ area: Int) -> String? { areaNames.isEmpty ? nil : areaNames[min(max(area, 1), areaNames.count) - 1] }

    func columns(for count: Int) -> [[Int]] {
        switch (self, count) {
        case (.grid, 3), (.largeLeft, 3): return [[0], [1, 2]]
        case (.grid, 4...): return [[0, 2], [1, 3]]
        case (.largeRight, 3): return [[0, 1], [2]]
        case (.splitRight, 4): return [[0], [1], [2, 3]]
        case (.splitLeft, 4): return [[0, 1], [2], [3]]
        case (.rows, 1...): return [Array(0..<count)]
        default: return (0..<count).map { [$0] }
        }
    }
}

public struct Shares: Codable, Equatable {
    var columns: [CGFloat]
    var rows: [[CGFloat]]

    static func standard(_ kind: LayoutKind, _ count: Int) -> Shares {
        let shape = kind.columns(for: count)
        let columns: [CGFloat]
        switch (kind, count) {
        case (.widePlusTwo, 2), (.wideNarrow, 2), (.largeLeft, 2...3): columns = [2.0 / 3, 1.0 / 3]
        case (.wideRight, 2), (.narrowWide, 2), (.largeRight, 2...3): columns = [1.0 / 3, 2.0 / 3]
        case (.widePlusTwo, 3): columns = [0.5, 0.25, 0.25]
        case (.wideMiddle, 3): columns = [0.25, 0.5, 0.25]
        case (.wideRight, 3): columns = [0.25, 0.25, 0.5]
        default: columns = shape.map { _ in 1 / CGFloat(max(shape.count, 1)) }
        }
        return Shares(columns: columns, rows: shape.map { rows in rows.map { _ in 1 / CGFloat(rows.count) } })
    }

    func fits(_ shape: [[Int]]) -> Bool { columns.count == shape.count && rows.map(\.count) == shape.map(\.count) }
}

public struct TabLayout: Codable, Equatable {
    public internal(set) var kind: LayoutKind
    public internal(set) var gap: CGFloat = 0
    public internal(set) var tilesNewWindows = true
    public internal(set) var slots: [[WindowID]] = []
    public internal(set) var floating: Set<WindowID> = []
    public internal(set) var maximized: WindowID? { didSet { if maximized != oldValue { fillsScreen = nil } } }
    var fillsScreen: Bool?
    var seats: [WindowID: Int] = [:]
    var shares: [String: Shares] = [:]
    var keepsStacks: Bool?
    var leftArea: Set<WindowID>?
    var crowdedOut: Set<WindowID>?
    var stacked: Set<WindowID>?

    public static let gaps: [CGFloat] = [0, 4, 8, 12]
    static let smallest = CGSize(width: 160, height: 100)

    public init(kind: LayoutKind) { self.kind = kind }

    public var filled: WindowID? { fillsScreen == true ? maximized : nil }

    public func slot(of id: WindowID) -> Int? { slots.firstIndex { $0.contains(id) } }

    mutating func setKind(_ new: LayoutKind, areas: [WindowID: Int] = [:]) {
        kind = new
        maximized = nil
        keepsStacks = nil
        stacked = nil
        if new == .free {
            slots = []
            seats = [:]
            letBackIn(crowdedOut ?? [])
        } else {
            slots = slots.joined().map { [$0] }
            floatWhatHasNoRoom(areas)
            let waiting = (crowdedOut ?? []).intersection(floating).sorted { (seats[$0] ?? .max, $0) < (seats[$1] ?? .max, $1) }
            letBackIn(Set(waiting.prefix(max(kind.capacity - slots.count, 0))))
            sortByArea(areas)
        }
    }

    private mutating func letBackIn(_ ids: Set<WindowID>) {
        floating.subtract(ids)
        noLongerCrowdedOut(ids)
    }

    mutating func noLongerCrowdedOut(_ ids: Set<WindowID>) {
        let left = (crowdedOut ?? []).subtracting(ids)
        crowdedOut = left.isEmpty ? nil : left
    }

    private mutating func crowdOut(_ ids: [WindowID]) {
        floating.formUnion(ids)
        crowdedOut = (crowdedOut ?? []).union(ids)
    }

    private mutating func floatWhatHasNoRoom(_ areas: [WindowID: Int]) {
        let room = max(kind.capacity, 1)
        guard slots.count > room else { return }
        let hasArea = slots.map { $0.contains { reservedArea($0, areas) != nil } }
        let staying = Set(slots.indices.sorted { (hasArea[$0] ? 0 : 1, $0) < (hasArea[$1] ? 0 : 1, $1) }.prefix(room))
        for index in slots.indices where !staying.contains(index) {
            for id in slots[index] { seats[id] = index }
            crowdOut(slots[index])
        }
        slots = slots.indices.filter(staying.contains).map { slots[$0] }
    }

    private mutating func replace(_ slot: Int, with id: WindowID) {
        crowdOut(slots[slot].filter { $0 != id })
        slots[slot] = [id]
    }

    mutating func tile(_ id: WindowID, over slot: Int?, areas: [WindowID: Int]) {
        guard kind != .free, self.slot(of: id) == nil, slots.count >= kind.capacity, reservedArea(id, areas) == nil else { return }
        seats[id] = nil
        replace(slot ?? slots.count - 1, with: id)
    }

    mutating func sync(present: [WindowID], pending: Set<WindowID>, belongs: (WindowID) -> Bool, areas: [WindowID: Int] = [:]) {
        guard kind != .free else {
            slots = []
            seats = [:]
            return
        }
        let members = Set(present).union(pending.filter { slot(of: $0) != nil })
        for (index, slot) in slots.enumerated() {
            for id in slot where !members.contains(id) && belongs(id) {
                seats[id] = index
                if slot.count > 1 { stacked = (stacked ?? []).union([id]) }
            }
        }
        slots = slots.map { $0.filter(members.contains) }.filter { !$0.isEmpty }
        for id in seats.keys where !belongs(id) { seats[id] = nil }
        leftArea = leftArea?.filter(belongs)
        noLongerCrowdedOut((crowdedOut ?? []).filter { !belongs($0) || !floating.contains($0) })
        normalize(areas)

        let new = present.filter { slot(of: $0) == nil }
        for id in new {
            guard let area = reservedArea(id, areas) else { continue }
            seats[id] = nil
            seat(id, in: area, areas: areas)
        }
        for id in new where slot(of: id) == nil {
            let seat = seats.removeValue(forKey: id)
            if slots.count < kind.capacity {
                slots.insert([id], at: min(seat ?? slots.count, slots.count))
            } else if let seat, stacked?.contains(id) == true {
                slots[min(seat, slots.count - 1)].append(id)
            } else {
                crowdOut([id])
            }
            sortByArea(areas)
        }
        stacked = stacked?.filter { belongs($0) && seats[$0] != nil }
        if stacked?.isEmpty == true { stacked = nil }
    }

    func reservedArea(_ id: WindowID, _ areas: [WindowID: Int]) -> Int? { leftArea?.contains(id) == true ? nil : areas[id] }

    private mutating func seat(_ id: WindowID, in area: Int, areas: [WindowID: Int]) {
        let earlier = slots.joined().filter { reservedArea($0, areas) == area }
        if !earlier.isEmpty { leftArea = (leftArea ?? []).union(earlier) }
        if slots.count < kind.capacity {
            slots.append([id])
            sortByArea(areas)
        } else {
            replace(min(area, slots.count) - 1, with: id)
        }
    }

    mutating func reseat(_ id: WindowID, isPresent: Bool, areas: [WindowID: Int]) {
        slots = slots.map { $0.filter { $0 != id } }.filter { !$0.isEmpty }
        floating.remove(id)
        maximized = nil
        seats[id] = nil
        leftArea?.remove(id)
        if isPresent, let area = areas[id] { seat(id, in: area, areas: areas) }
    }

    static func orderByArea(_ areas: [Int?]) -> [Int] {
        let reserved = areas.indices.filter { areas[$0] != nil }.sorted { (areas[$0]!, $0) < (areas[$1]!, $1) }
        var others = areas.indices.filter { areas[$0] == nil }[...]
        var order = [Int?](repeating: nil, count: areas.count)
        var next = 0
        for (index, slot) in reserved.enumerated() {
            let place = min(max(areas[slot]! - 1, next), areas.count - (reserved.count - index))
            order[place] = slot
            next = place + 1
        }
        return order.map { $0 ?? others.removeFirst() }
    }

    private mutating func sortByArea(_ areas: [WindowID: Int]) {
        guard !areas.isEmpty else { return }
        let reserved = slots.map { $0.compactMap { reservedArea($0, areas) }.min() }
        slots = Self.orderByArea(reserved).map { slots[$0] }
    }

    mutating func rememberMovesByHand(_ areas: [WindowID: Int]) {
        guard !areas.isEmpty else { return }
        let reserved = slots.map { $0.compactMap { areas[$0] }.min() }
        var moved = (leftArea ?? []).filter { slot(of: $0) == nil }
        for (index, wanted) in Self.orderByArea(reserved).enumerated() {
            moved.formUnion(slots[index].filter { areas[$0] != nil && (wanted != index || areas[$0] != reserved[index]) })
        }
        leftArea = moved
    }

    mutating func dock(_ id: WindowID, at slot: Int) {
        slots = slots.map { $0.filter { $0 != id } }.filter { !$0.isEmpty }
        floating.remove(id)
        maximized = nil
        seats[id] = nil
        if slots.count < kind.capacity {
            slots.insert([id], at: min(max(slot, 0), slots.count))
        } else {
            replace(min(max(slot, 0), slots.count - 1), with: id)
        }
    }

    mutating func order(_ places: [[WindowID]]) {
        let ids = places.flatMap { $0 }
        slots = places + slots.map { $0.filter { !ids.contains($0) } }.filter { !$0.isEmpty }
        keepsStacks = places.contains { $0.count > 1 } && slots.count < kind.capacity ? true : nil
        floating.subtract(ids)
        maximized = nil
        for id in ids { seats[id] = nil }
        floatWhatHasNoRoom([:])
    }

    private mutating func normalize(_ areas: [WindowID: Int]) {
        floatWhatHasNoRoom(areas)
        if !slots.contains(where: { $0.count > 1 }) { keepsStacks = nil }
        while keepsStacks != true, slots.count < kind.capacity, let deepest = slots.map(\.count).max(), deepest > 1 {
            let index = slots.lastIndex { $0.count == deepest }!
            slots.insert([slots[index].removeLast()], at: index + 1)
            sortByArea(areas)
        }
    }

    private func key(_ setup: String, _ count: Int) -> String { "\(setup)/\(kind.rawValue)/\(count)" }

    mutating func setShares(_ new: Shares, _ setup: String, _ count: Int) { shares[key(setup, count)] = new }

    func currentShares(_ setup: String, _ count: Int) -> Shares {
        if let saved = shares[key(setup, count)], saved.fits(kind.columns(for: count)) { return saved }
        return .standard(kind, count)
    }

    func frames(in area: CGRect, setup: String, present: (WindowID) -> Bool, minimum: (WindowID) -> CGSize) -> [WindowID: CGRect] {
        let visible = slots.map { $0.filter(present) }.filter { !$0.isEmpty }
        guard !visible.isEmpty, kind != .free else { return [:] }
        let area = area.insetBy(dx: gap, dy: gap)
        let shape = kind.columns(for: visible.count)
        let shares = currentShares(setup, visible.count)
        func need(_ slot: Int, _ length: (CGSize) -> CGFloat) -> CGFloat { visible[slot].map { length(minimum($0)) }.max() ?? 0 }

        let widths = Self.divide(area.width, shares.columns, needs: shape.map { $0.map { need($0, \.width) }.max() ?? 0 }, gap: gap)
        var frames: [WindowID: CGRect] = [:]
        var x = area.minX
        for (column, rows) in shape.enumerated() {
            let heights = Self.divide(area.height, shares.rows[column], needs: rows.map { need($0, \.height) }, gap: gap)
            var y = area.minY
            for (row, slot) in rows.enumerated() {
                for id in visible[slot] { frames[id] = CGRect(x: x, y: y, width: widths[column], height: heights[row]) }
                y += heights[row] + gap
            }
            x += widths[column] + gap
        }
        return frames
    }

    func frames(ofAreas count: Int, in area: CGRect, setup: String) -> [CGRect] {
        var full = self
        full.slots = (0..<count).map { [WindowID($0)] }
        let frames = full.frames(in: area, setup: setup, present: { _ in true }, minimum: { _ in .zero })
        return (0..<count).map { frames[WindowID($0)]! }
    }

    static func divide(_ length: CGFloat, _ shares: [CGFloat], needs: [CGFloat], gap: CGFloat) -> [CGFloat] {
        let room = max(length - gap * CGFloat(shares.count - 1), 1)
        var sizes = shares.map { $0 / shares.reduce(0, +) * room }
        if needs.reduce(0, +) >= room {
            sizes = needs.map { $0 / needs.reduce(0, +) * room }
        } else {
            var fixed: Set<Int> = []
            while let short = sizes.indices.first(where: { !fixed.contains($0) && sizes[$0] < needs[$0] }) {
                fixed.insert(short)
                sizes[short] = needs[short]
                let free = sizes.indices.filter { !fixed.contains($0) }
                let left = room - fixed.reduce(0) { $0 + sizes[$1] }
                let total = free.reduce(0) { $0 + shares[$1] }
                for index in free { sizes[index] = shares[index] / total * left }
            }
        }
        var end: CGFloat = 0
        var placed: CGFloat = 0
        return sizes.map { size in
            end += size
            let rounded = end.rounded() - placed
            placed += rounded
            return rounded
        }
    }

    mutating func resize(_ id: WindowID, from tile: CGRect, edges: [Side: CGFloat], in area: CGRect, setup: String,
                         present: (WindowID) -> Bool, minimum: (WindowID) -> CGSize) {
        let visible = slots.map { $0.filter(present) }.filter { !$0.isEmpty }
        guard let slot = visible.firstIndex(where: { $0.contains(id) }) else { return }
        let shape = kind.columns(for: visible.count)
        guard let column = shape.firstIndex(where: { $0.contains(slot) }), let row = shape[column].firstIndex(of: slot) else { return }
        let frames = frames(in: area, setup: setup, present: present, minimum: minimum)
        var widths = shape.map { frames[visible[$0[0]][0]]!.width }
        var heights = shape[column].map { frames[visible[$0][0]]!.height }

        func shift(_ sizes: inout [CGFloat], _ index: Int, _ after: Bool, _ distance: CGFloat, _ smallest: CGFloat) {
            let (first, second) = after ? (index, index + 1) : (index - 1, index)
            guard first >= 0, second < sizes.count, sizes[first] + sizes[second] > smallest * 2 else { return }
            let total = sizes[first] + sizes[second]
            sizes[first] = min(max(sizes[first] + distance, smallest), total - smallest)
            sizes[second] = total - sizes[first]
        }
        if let distance = edges[.right] { shift(&widths, column, true, distance, Self.smallest.width) }
        if let distance = edges[.left] { shift(&widths, column, false, distance, Self.smallest.width) }
        if let distance = edges[.down] { shift(&heights, row, true, distance, Self.smallest.height) }
        if let distance = edges[.up] { shift(&heights, row, false, distance, Self.smallest.height) }

        var changed = currentShares(setup, visible.count)
        changed.columns = widths.map { $0 / widths.reduce(0, +) }
        changed.rows[column] = heights.map { $0 / heights.reduce(0, +) }
        shares[key(setup, visible.count)] = changed
    }

    mutating func evenOut(setup: String) {
        shares = shares.filter { !$0.key.hasPrefix("\(setup)/\(kind.rawValue)/") }
    }

    mutating func swap(_ a: WindowID, _ b: WindowID) {
        slots = slots.map { $0.map { $0 == a ? b : $0 == b ? a : $0 } }
    }

    static func neighbor(of frame: CGRect, on side: Side, among frames: [WindowID: CGRect]) -> WindowID? {
        func distance(_ other: CGRect) -> (CGFloat, CGFloat)? {
            let ahead: CGFloat
            switch side {
            case .left: ahead = frame.midX - other.midX
            case .right: ahead = other.midX - frame.midX
            case .up: ahead = frame.midY - other.midY
            case .down: ahead = other.midY - frame.midY
            }
            let isAcross = side == .left || side == .right
            let overlap = isAcross ? min(frame.maxY, other.maxY) - max(frame.minY, other.minY)
                : min(frame.maxX, other.maxX) - max(frame.minX, other.minX)
            guard ahead > 1, overlap > 0 else { return nil }
            return (ahead, -overlap)
        }
        var best: (id: WindowID, rank: (CGFloat, CGFloat))?
        for id in frames.keys.sorted() {
            guard let rank = distance(frames[id]!) else { continue }
            if best == nil || rank < best!.rank { best = (id, rank) }
        }
        return best?.id
    }
}

extension Shares {
    var isUsable: Bool { !columns.isEmpty && columns.count == rows.count && (columns + rows.joined()).allSatisfy { $0.isFinite && $0 > 0 } && rows.allSatisfy { !$0.isEmpty } }
}

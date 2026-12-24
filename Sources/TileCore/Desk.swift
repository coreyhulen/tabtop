import CoreGraphics
import Foundation

public struct WindowInfo: Equatable {
    public let id: WindowID
    public let pid: Int32
    public let bundleID: String
    public var frame: CGRect
    public var isMinimized: Bool
    public var isFullScreen: Bool
    public var isResizable: Bool
    public var title: String?

    public init(id: WindowID, pid: Int32, bundleID: String, frame: CGRect,
                isMinimized: Bool = false, isFullScreen: Bool = false, isResizable: Bool = true,
                title: String? = nil) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.frame = frame
        self.isMinimized = isMinimized
        self.isFullScreen = isFullScreen
        self.isResizable = isResizable
        self.title = title
    }
}

public enum Placement: Equatable { case unknown, shown, parked }

public struct WindowRecord: Equatable {
    public internal(set) var info: WindowInfo
    public internal(set) var original: CGRect
    public internal(set) var home: CGRect
    public internal(set) var placement = Placement.unknown
    public internal(set) var version = 0
    public internal(set) var tile: CGRect?
    var homesBySetup: [String: CGRect]
    var floatFrame: CGRect?
    var hasLivedFree = false
    var minimum = CGSize.zero
    var isHidden = false
    var placedByHand = false
    var adoptedAt: TimeInterval

    var canMove: Bool { !info.isMinimized && !info.isFullScreen }
    var canFocus: Bool { !info.isMinimized && !isHidden }
    var isPresent: Bool { canMove && !isHidden }
    var needsSize: Bool {
        abs(home.width - info.frame.width) > 2 || abs(home.height - info.frame.height) > 2
    }

    mutating func invalidate() {
        guard placement != .parked else { return }
        placement = .unknown
        version += 1
    }
}

public struct MoveOrder: Equatable {
    public let window: WindowID
    public let version: Int
    public let origin: CGPoint
    public let size: CGSize?
}

public struct Plan: Equatable {
    public var shows: [MoveOrder] = []
    public var parks: [MoveOrder] = []
    public var focus: WindowID?
    public var raises: [WindowID] = []
    public var isEmpty: Bool { shows.isEmpty && parks.isEmpty && focus == nil }
}

public struct SavedDesk: Codable, Equatable {
    struct Window: Codable, Equatable {
        let id: WindowID
        let pid: Int32
        let homes: [String: CGRect]
        let placedByHand: Bool
    }
    var workspaces: Workspaces
    var windows: [Window]

    public func keeping(windowsOwnedBy owners: [WindowID: Int32]) -> SavedDesk {
        SavedDesk(workspaces: workspaces, windows: windows.filter { owners[$0.id] == $0.pid })
    }
}

public struct Outcome: Equatable {
    public var needsPlan = false
    public var refocus = false
    public init(needsPlan: Bool = false, refocus: Bool = false) {
        self.needsPlan = needsPlan
        self.refocus = refocus
    }

    mutating func merge(_ other: Outcome) {
        needsPlan = needsPlan || other.needsPlan
        refocus = refocus || other.refocus
    }
}

public struct Desk {
    public enum Arrival { case existing, opened }

    public var workspaces: Workspaces
    public private(set) var displays: [DisplayArea]
    public private(set) var records: [WindowID: WindowRecord] = [:]
    public private(set) var focused: WindowID?
    public private(set) var journalChanged = false

    private var remembered: [WindowID: (saved: SavedDesk.Window, tab: TabID)] = [:]
    private var recovered: [WindowID: Journal.Entry] = [:]
    private var issuedFocus: [WindowID: TimeInterval] = [:]
    private var focusLostAt: TimeInterval?
    private var expected: [String: (tab: TabID, until: TimeInterval)] = [:]
    private var corrections = Limiter<WindowID>(limit: 3, period: 10)
    private var dragged: (id: WindowID, start: CGRect)?
    private var refocuses = Limiter<Int>(limit: 4, period: 5)

    static let echoPeriod: TimeInterval = 0.5
    static let titleGracePeriod: TimeInterval = 5

    public init(displays: [DisplayArea], saved: SavedDesk? = nil, journal: Journal? = nil) {
        self.displays = displays
        workspaces = saved?.workspaces ?? Workspaces(displays: displays.map(\.id))
        workspaces.showDisplays(displays.map(\.id))
        let tabs = workspaces.detachWindows()
        for window in saved?.windows ?? [] {
            if let tab = tabs[window.id] { remembered[window.id] = (window, tab) }
        }
        for entry in journal?.entries ?? [] { recovered[entry.windowID] = entry }
    }

    public var saved: SavedDesk {
        var copy = workspaces
        var windows = records.values.map {
            SavedDesk.Window(id: $0.info.id, pid: $0.info.pid, homes: $0.homesBySetup.merging([setup: $0.floatFrame ?? $0.home]) { $1 },
                             placedByHand: $0.placedByHand)
        }
        for (id, value) in remembered where records[id] == nil {
            copy.assign(id, to: value.tab)
            windows.append(value.saved)
        }
        return SavedDesk(workspaces: copy, windows: windows.sorted { $0.id < $1.id })
    }

    public var draggedWindow: WindowID? { dragged?.id }

    private var bounds: [CGRect] { displays.map(\.bounds) }

    private var setup: String { Self.setupKey(displays) }

    static func setupKey(_ displays: [DisplayArea]) -> String {
        displays.map {
            "\($0.id)@\(Int($0.bounds.minX)),\(Int($0.bounds.minY)),\(Int($0.bounds.width))x\(Int($0.bounds.height))"
        }.sorted().joined(separator: "|")
    }

    private func area(of tab: TabID) -> DisplayArea? {
        guard let id = workspaces.strip(holding: tab)?.display else { return nil }
        return displays.first { $0.id == id }
    }

    private func displayID(of frame: CGRect) -> DisplayID? { Fit.display(for: frame, displays)?.id }

    public func windowCount(in tab: TabID) -> Int {
        workspaces.windows(in: tab).filter { records[$0]?.info.isMinimized == false }.count
    }

    public var emptyFocusedTab: TabID? {
        guard let tab = workspaces.focusedStrip?.activeID, windowCount(in: tab) == 0 else { return nil }
        return tab
    }

    public func confirmedVersions(pid: Int32) -> [WindowID: Int] {
        records.filter { $0.value.info.pid == pid && $0.value.placement != .unknown }.mapValues(\.version)
    }

    public mutating func observe(_ windows: [WindowInfo], arrival: Arrival, versions: [WindowID: Int],
                                 byUser: Bool = false, sortsTitles: Bool = false, now: TimeInterval) -> Outcome {
        guard !displays.isEmpty else { return Outcome() }
        var outcome = Outcome()
        for info in windows {
            if records[info.id] == nil {
                outcome.merge(adopt(info, arrival: arrival, now: now))
            } else {
                outcome.merge(update(info, frameIsCurrent: versions[info.id] == records[info.id]?.version,
                                     byUser: byUser, now: now))
                if sortsTitles { outcome.merge(sortByTitle(info)) }
            }
        }
        return outcome
    }

    private mutating func adopt(_ info: WindowInfo, arrival: Arrival, now: TimeInterval) -> Outcome {
        let memory = remembered.removeValue(forKey: info.id).flatMap { $0.saved.pid == info.pid ? $0 : nil }
        let entry = recovered.removeValue(forKey: info.id).flatMap { $0.pid == info.pid ? $0 : nil }
        let wasParked = Parking.isParked(info.frame, displays: bounds)
        var original = info.frame
        if let entry {
            let saved = Fit.recovered(entry.frame(currentSize: info.frame.size), displays)
            if wasParked || !Fit.isReachable(info.frame, displays) || Fit.close(Fit.belowStrip(saved, displays), info.frame) {
                original = saved
            }
        } else if wasParked {
            original = Fit.recovered(CGRect(origin: CGPoint(x: 1e6, y: 1e6), size: info.frame.size), displays)
        }

        var home = Fit.belowStrip(original, displays)
        var record = WindowRecord(info: info, original: original, home: home,
                                  homesBySetup: memory?.saved.homes ?? [:], adoptedAt: now)
        record.placedByHand = memory?.saved.placedByHand ?? false

        let here = displayID(of: home).flatMap { workspaces.strip(on: $0)?.activeID }
            ?? workspaces.focusedStrip!.activeID
        var tab = here
        var switches = false
        let picked = expected.removeValue(forKey: info.bundleID).flatMap { $0.until > now ? $0.tab : nil }
        let rule = workspaces.home(for: info.bundleID, title: info.title)
        if let known = memory?.tab, workspaces.tab(known) != nil, record.placedByHand || rule == nil {
            tab = known
        } else if arrival == .opened, let picked, workspaces.tab(picked) != nil {
            tab = picked
            switches = true
            record.placedByHand = true
        } else if let rule {
            tab = rule
            switches = arrival == .opened && !workspaces.stayPut.contains(info.bundleID)
        }

        if let kept = memory?.saved.homes[setup], displayID(of: kept) == workspaces.strip(holding: tab)?.display {
            home = kept
        }
        record.home = home
        workspaces.assign(info.id, to: tab)
        records[info.id] = record
        journalChanged = true
        fitToTab(info.id)

        if arrival == .opened && !workspaces.layout(of: tab).tilesNewWindows {
            editLayout(of: tab) { $0.floating.insert(info.id) }
        }
        if !wasParked && Fit.close(records[info.id]!.home, info.frame) { records[info.id]!.placement = .shown }

        guard arrival == .opened, !workspaces.isVisible(info.id) else { return Outcome(needsPlan: true) }
        if switches {
            workspaces.select(tab)
            workspaces.touch(info.id)
        } else {
            issuedFocus[info.id] = now + 1
        }
        return Outcome(needsPlan: true, refocus: true)
    }

    private mutating func update(_ info: WindowInfo, frameIsCurrent: Bool, byUser: Bool, now: TimeInterval) -> Outcome {
        var record = records[info.id]!
        var outcome = Outcome()
        let couldMove = record.canMove
        record.info.isMinimized = info.isMinimized
        record.info.isFullScreen = info.isFullScreen
        record.info.title = info.title
        if frameIsCurrent { record.info.frame = info.frame }
        if couldMove != record.canMove {
            record.placement = .unknown
            record.version += 1
            outcome.needsPlan = true
            if info.isMinimized && focused == info.id {
                focused = nil
                focusLostAt = now
                outcome.refocus = true
            }
        }
        records[info.id] = record

        if dragged?.id == info.id && byUser {
            outcome.merge(finishDrag(info))
        } else if frameIsCurrent && couldMove && record.canMove && isOutOfPlace(record, at: info.frame) {
            outcome.merge(reactToMovedWindow(info, byUser: byUser, now: now))
        }
        outcome.merge(applyLateTitle(info, now: now))
        return outcome
    }

    private func isOutOfPlace(_ record: WindowRecord, at frame: CGRect) -> Bool {
        switch record.placement {
        case .shown: return !Fit.close(record.home, frame)
        case .parked: return !Parking.isParked(frame, displays: bounds)
        case .unknown: return false
        }
    }

    private mutating func reactToMovedWindow(_ info: WindowInfo, byUser: Bool, now: TimeInterval) -> Outcome {
        var record = records[info.id]!
        let isParked = Parking.isParked(info.frame, displays: bounds)
        if record.placement == .parked || isParked {
            guard corrections.allow(info.id, now: now) else { return Outcome() }
            record.placement = .unknown
            record.version += 1
            records[info.id] = record
            return Outcome(needsPlan: true)
        }

        let tab = workspaces.windows[info.id]!
        let display = displayID(of: info.frame)
        let changesDisplay = display != workspaces.strip(holding: tab)?.display
        if (record.tile != nil || changesDisplay) && !byUser {
            if corrections.allow(info.id, now: now) {
                record.home = record.tile ?? record.home
                record.placement = .unknown
                record.version += 1
                records[info.id] = record
                return Outcome(needsPlan: true)
            }
            if record.tile != nil {
                records[info.id]!.home = info.frame
                return Outcome()
            }
        }
        if changesDisplay, let display, let target = workspaces.strip(on: display)?.activeID {
            workspaces.moveByHand(info.id, to: target)
            workspaces.touch(info.id)
            record.placedByHand = true
            record.home = info.frame
            record.floatFrame = info.frame
            record.original = info.frame
            if record.tile != nil { record.tile = .zero }
            journalChanged = true
            records[info.id] = record
            return Outcome(needsPlan: true)
        }
        if record.tile != nil {
            return dropTile(info)
        }

        let allowed = Fit.belowStrip(info.frame, displays)
        record.original = info.frame
        record.home = allowed
        if record.floatFrame != nil || workspaces.layout(of: tab).floating.contains(info.id) { record.floatFrame = allowed }
        journalChanged = true
        var outcome = Outcome()
        if !Fit.close(allowed, info.frame) {
            if corrections.allow(info.id, now: now) {
                record.placement = .unknown
                record.version += 1
                outcome.needsPlan = true
            } else {
                record.home = info.frame
            }
        }
        records[info.id] = record
        return outcome
    }

    private mutating func dropTile(_ info: WindowInfo) -> Outcome {
        let record = records[info.id]!
        let isResized = abs(info.frame.width - record.home.width) > 2 || abs(info.frame.height - record.home.height) > 2
        if isResized {
            resizeTile(info.id, to: info.frame, from: record.home)
        } else {
            let center = CGPoint(x: info.frame.midX, y: info.frame.midY)
            let tab = workspaces.windows[info.id]!
            let layout = workspaces.layout(of: tab)
            let own = layout.slot(of: info.id)
            let under = layout.slots.enumerated().first { index, slot in
                index != own && slot.contains { records[$0]?.isPresent == true && records[$0]?.tile?.contains(center) == true }
            }?.element
            if let under, let front = workspaces.recent.first(where: under.contains) ?? under.last, layout.maximized == nil {
                editLayout(of: tab) { $0.swap(info.id, front) }
            }
        }
        snapBack(info.id, from: info.frame)
        return Outcome(needsPlan: true)
    }

    private mutating func snapBack(_ id: WindowID, from frame: CGRect) {
        records[id]!.tile = .zero
        records[id]!.home = frame
        records[id]!.info.frame = frame
    }

    private mutating func finishDrag(_ info: WindowInfo) -> Outcome {
        dragged = nil
        snapBack(info.id, from: info.frame)
        return Outcome(needsPlan: true)
    }

    public mutating func dragging(_ id: WindowID, at frame: CGRect, version: Int) -> Bool {
        guard let record = records[id], record.version == version, record.placement == .shown,
              let tile = record.tile, let tab = workspaces.windows[id], workspaces.layout(of: tab).maximized != id,
              dragged == nil || dragged!.id == id else { return false }
        let start = dragged?.start ?? record.home
        guard abs(frame.width - start.width) > 2 || abs(frame.height - start.height) > 2 || dragged != nil,
              displayID(of: frame) == displayID(of: tile) else { return false }
        dragged = (id, start)
        resizeTile(id, to: frame, from: start)
        records[id]!.home = frame
        records[id]!.info.frame = frame
        return true
    }

    private mutating func resizeTile(_ id: WindowID, to frame: CGRect, from start: CGRect) {
        guard let tile = records[id]?.tile, let tab = workspaces.windows[id], let area = area(of: tab)?.usable,
              workspaces.layout(of: tab).maximized != id else { return }
        var edges: [Side: CGFloat] = [:]
        if abs(frame.minX - start.minX) > 2 { edges[.left] = frame.minX - tile.minX }
        if abs(frame.maxX - start.maxX) > 2 { edges[.right] = frame.maxX - tile.maxX }
        if abs(frame.minY - start.minY) > 2 { edges[.up] = frame.minY - tile.minY }
        if abs(frame.maxY - start.maxY) > 2 { edges[.down] = frame.maxY - tile.maxY }
        let records = records
        let setup = setup
        editLayout(of: tab) {
            $0.resize(id, from: tile, edges: edges, in: area, setup: setup,
                      present: { records[$0]?.isPresent == true }, minimum: { records[$0]?.minimum ?? .zero })
        }
    }

    private mutating func editLayout(of tab: TabID, _ change: (inout TabLayout) -> Void) {
        var layout = workspaces.layout(of: tab)
        change(&layout)
        workspaces.setLayout(layout, of: tab)
    }

    private mutating func sortByTitle(_ info: WindowInfo) -> Outcome {
        guard let tab = workspaces.titleRule(for: info.bundleID, title: info.title)?.tab,
              workspaces.windows[info.id] != tab else { return Outcome() }
        let wasFocused = focused == info.id
        assignNow(info.id, to: tab)
        return Outcome(needsPlan: true, refocus: wasFocused && !workspaces.isVisible(info.id))
    }

    private mutating func assignNow(_ id: WindowID, to tab: TabID) {
        workspaces.moveByHand(id, to: tab)
        records[id]!.placedByHand = false
    }

    public mutating func assignApp(_ bundleID: String, to tab: TabID?) {
        workspaces.setAppRule(bundleID, tab: tab)
        guard let tab else { return }
        for record in records.values where record.info.bundleID == bundleID {
            if let other = workspaces.titleRule(for: bundleID, title: record.info.title)?.tab, other != tab { continue }
            assignNow(record.info.id, to: tab)
        }
    }

    public mutating func setLayout(_ kind: LayoutKind, of tab: TabID) {
        if kind == .free {
            for id in workspaces.windows(in: tab) {
                records[id]?.tile = nil
                records[id]?.floatFrame = nil
            }
        }
        let front = workspaces.mostRecent(in: tab)
        editLayout(of: tab) { $0.setKind(kind, focused: front) }
    }

    public mutating func setGap(_ gap: CGFloat, of tab: TabID) { editLayout(of: tab) { $0.gap = max(gap, 0) } }

    public mutating func setTilesNewWindows(_ value: Bool, of tab: TabID) { editLayout(of: tab) { $0.tilesNewWindows = value } }

    public mutating func evenOut(_ tab: TabID) {
        for id in workspaces.windows(in: tab) { records[id]?.minimum = .zero }
        let setup = setup
        editLayout(of: tab) { $0.evenOut(setup: setup) }
    }

    private var focusedInView: (id: WindowID, tab: TabID)? {
        guard let id = focused, let tab = workspaces.windows[id], workspaces.isActive(tab) else { return nil }
        return (id, tab)
    }

    public mutating func toggleMaximized() {
        guard let (id, tab) = focusedInView, records[id]?.info.isResizable == true else { return }
        editLayout(of: tab) { $0.maximized = $0.maximized == id ? nil : id }
    }

    public mutating func toggleFloating() {
        guard let (id, tab) = focusedInView, records[id]?.info.isResizable == true, workspaces.layout(of: tab).kind != .free else { return }
        editLayout(of: tab) {
            $0.maximized = nil
            if $0.floating.remove(id) == nil { $0.floating.insert(id) }
        }
    }

    private func front(of slot: [WindowID]) -> WindowID? {
        workspaces.recent.first { slot.contains($0) && records[$0]?.isPresent == true } ?? slot.first { records[$0]?.isPresent == true }
    }

    private func frontFrames(in tab: TabID, except id: WindowID) -> [WindowID: CGRect] {
        let layout = workspaces.layout(of: tab)
        let loose = workspaces.windows(in: tab).filter { layout.slot(of: $0) == nil && records[$0]?.isPresent == true }
        let fronts = layout.slots.filter { !$0.contains(id) }.compactMap(front) + loose
        return Dictionary(uniqueKeysWithValues: fronts.filter { $0 != id }.map { ($0, records[$0]!.tile ?? records[$0]!.home) })
    }

    public func neighbor(on side: Side) -> WindowID? {
        guard let (id, tab) = focusedInView, let record = records[id] else { return nil }
        let layout = workspaces.layout(of: tab)
        if side == .up || side == .down, let slot = layout.slot(of: id) {
            let stack = layout.slots[slot].filter { records[$0]?.isPresent == true }
            if stack.count > 1, let index = stack.firstIndex(of: id) {
                return stack[(index + (side == .down ? 1 : stack.count - 1)) % stack.count]
            }
        }
        let frame = layout.maximized == id ? layoutFrames(of: tab)[id] ?? record.home : record.tile ?? record.home
        if let near = TabLayout.neighbor(of: frame, on: side, among: frontFrames(in: tab, except: id)) { return near }
        var elsewhere: [WindowID: CGRect] = [:]
        for strip in workspaces.strips where strip.activeID != tab {
            elsewhere.merge(frontFrames(in: strip.activeID, except: id)) { first, _ in first }
        }
        return TabLayout.neighbor(of: frame, on: side, among: elsewhere)
    }

    public mutating func focusNeighbor(on side: Side) {
        guard let target = neighbor(on: side), let tab = workspaces.windows[target] else { return }
        if workspaces.layout(of: tab).maximized != nil { editLayout(of: tab) { $0.maximized = nil } }
        workspaces.touch(target)
    }

    public mutating func swapNeighbor(on side: Side) {
        guard let (id, tab) = focusedInView, let tile = records[id]?.tile else { return }
        let layout = workspaces.layout(of: tab)
        guard layout.maximized == nil, layout.slot(of: id) != nil else { return }
        let tiles = frontFrames(in: tab, except: id).filter { layout.slot(of: $0.key) != nil }
        if let other = TabLayout.neighbor(of: tile, on: side, among: tiles) { editLayout(of: tab) { $0.swap(id, other) } }
    }

    private func layoutFrames(of tab: TabID) -> [WindowID: CGRect] {
        guard let area = area(of: tab)?.usable else { return [:] }
        return workspaces.layout(of: tab).frames(in: area, setup: setup, present: { records[$0]?.isPresent == true },
                                                 minimum: { records[$0]?.minimum ?? .zero })
    }

    private mutating func layOut(_ tab: TabID) {
        guard let area = area(of: tab)?.usable else { return }
        let ids = workspaces.windows(in: tab)
        var layout = workspaces.layout(of: tab)
        let belonging = Set(ids).union(remembered.filter { $0.value.tab == tab }.keys)
        let known = layout.slots.joined()
        let tiled = ids.filter { records[$0]?.isPresent == true && records[$0]?.info.isResizable == true && !layout.floating.contains($0) }
            .sorted { (records[$0]!.home.minX, $0) < (records[$1]!.home.minX, $1) }
        if layout.kind != .free && tiled.contains(where: { !known.contains($0) && layout.seats[$0] == nil }) { layout.maximized = nil }
        layout.sync(present: tiled, pending: Set(remembered.keys), belongs: belonging.contains,
                    focused: workspaces.recent.first { tiled.contains($0) && known.contains($0) })
        layout.floating.formIntersection(belonging)
        if let id = layout.maximized, !belonging.contains(id) || records[id]?.isPresent == false { layout.maximized = nil }
        if layout != workspaces.layout(of: tab) { workspaces.setLayout(layout, of: tab) }

        var frames = layoutFrames(of: tab)
        if let id = layout.maximized { frames[id] = area }
        for id in ids {
            guard var record = records[id], record.isPresent else { continue }
            if let frame = frames[id] {
                if record.tile == nil && record.hasLivedFree { record.floatFrame = record.home }
                if record.tile != frame {
                    record.tile = frame
                    if dragged?.id != id && !Fit.close(record.home, frame) {
                        record.home = frame
                        record.invalidate()
                    }
                }
            } else if record.tile != nil {
                record.tile = nil
                let size = CGSize(width: (area.width * 0.6).rounded(), height: (area.height * 0.7).rounded())
                let centered = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
                record.home = Fit.belowStrip(settled(record.floatFrame ?? centered, in: tab), displays)
                record.floatFrame = record.home
                record.invalidate()
            } else {
                record.hasLivedFree = true
            }
            records[id] = record
        }
    }

    private func settled(_ frame: CGRect, in tab: TabID) -> CGRect {
        guard let area = area(of: tab), displayID(of: frame) != area.id || !Fit.isReachable(frame, displays) else { return frame }
        let old = Fit.display(for: frame, displays)
        return Fit.into(frame, from: old == area ? nil : old?.usable, to: area.usable)
    }

    private mutating func applyLateTitle(_ info: WindowInfo, now: TimeInterval) -> Outcome {
        guard let record = records[info.id], !record.placedByHand, let title = info.title,
              now - record.adoptedAt < Self.titleGracePeriod,
              let rule = workspaces.titleRule(for: info.bundleID, title: title), workspaces.windows[info.id] != rule.tab else { return Outcome() }
        workspaces.assign(info.id, to: rule.tab)
        if workspaces.stayPut.contains(info.bundleID) {
            issuedFocus[info.id] = now + 1
        } else {
            workspaces.select(rule.tab)
            workspaces.touch(info.id)
        }
        return Outcome(needsPlan: true, refocus: true)
    }

    public mutating func remove(_ ids: [WindowID], now: TimeInterval) -> Outcome {
        var outcome = Outcome()
        for id in ids where records[id] != nil {
            records[id] = nil
            if dragged?.id == id { dragged = nil }
            issuedFocus[id] = nil
            workspaces.forget(id)
            journalChanged = true
            outcome.needsPlan = true
            if focused == id {
                focused = nil
                focusLostAt = now
                outcome.refocus = true
            }
        }
        return outcome
    }

    public func ids(pid: Int32) -> [WindowID] { records.values.filter { $0.info.pid == pid }.map(\.info.id).sorted() }

    public mutating func setHidden(pid: Int32, _ hidden: Bool, now: TimeInterval) -> Outcome {
        let changed = ids(pid: pid).filter { records[$0]!.isHidden != hidden }
        for id in changed { records[id]!.isHidden = hidden }
        guard hidden, let id = focused, records[id]?.info.pid == pid else { return Outcome(needsPlan: !changed.isEmpty) }
        focused = nil
        focusLostAt = now
        return Outcome(needsPlan: !changed.isEmpty, refocus: true)
    }

    public mutating func focusChanged(to id: WindowID, previousIsGone: Bool, now: TimeInterval) -> Outcome {
        guard let record = records[id], let tab = workspaces.windows[id] else { return Outcome() }
        if workspaces.isActive(tab) {
            focused = id
            focusLostAt = nil
            workspaces.touch(id)
            return Outcome()
        }
        let isEcho = issuedFocus[id].map { now - $0 < Self.echoPeriod } ?? false
        let isFallback = previousIsGone || focusLostAt.map { now - $0 < Self.echoPeriod } ?? false
        if isEcho || isFallback || record.info.isMinimized {
            return Outcome(refocus: refocuses.allow(0, now: now))
        }
        focused = id
        workspaces.select(tab)
        workspaces.touch(id)
        return Outcome(needsPlan: true, refocus: true)
    }

    public mutating func expect(_ bundleID: String, in tab: TabID, now: TimeInterval) {
        expected[bundleID] = (tab, now + 15)
    }

    public mutating func userActed() {
        corrections.reset()
        refocuses.reset()
        focusLostAt = nil
    }

    public mutating func moveByHand(_ id: WindowID, to tab: TabID) {
        guard records[id] != nil, workspaces.tab(tab) != nil else { return }
        workspaces.moveByHand(id, to: tab)
        records[id]!.placedByHand = true
    }

    private mutating func fitToTab(_ id: WindowID) {
        guard let record = records[id], record.tile == nil, let tab = workspaces.windows[id] else { return }
        let frame = settled(record.home, in: tab)
        guard frame != record.home else { return }
        records[id]!.home = frame
        records[id]!.invalidate()
    }

    public mutating func displaysChanged(to new: [DisplayArea]) {
        guard !new.isEmpty else { return }
        let old = displays
        let oldSetup = setup
        displays = new
        workspaces.showDisplays(new.map(\.id))
        for id in Array(records.keys) {
            var record = records[id]!
            if new != old {
                if record.tile == nil { record.homesBySetup[oldSetup] = record.home }
                record.minimum = .zero
                let target = workspaces.windows[id].flatMap(area) ?? new[0]
                if let kept = record.homesBySetup[setup], displayID(of: kept) == target.id {
                    record.home = Fit.belowStrip(kept, new)
                } else {
                    let from = Fit.display(for: record.home, old)
                    if from != target { record.home = Fit.into(record.home, from: from?.usable, to: target.usable) }
                }
                record.floatFrame = record.floatFrame.map { frame in
                    Fit.display(for: frame, old) == target ? frame
                        : Fit.into(frame, from: Fit.display(for: frame, old)?.usable, to: target.usable)
                }
                record.info.frame.size = .zero
            }
            record.placement = .unknown
            record.version += 1
            records[id] = record
        }
        userActed()
    }

    public mutating func plan(focusing: Bool, now: TimeInterval) -> Plan {
        for strip in workspaces.strips { strip.tabs.forEach { layOut($0.id) } }
        for (id, record) in records where record.tile == nil {
            if let tab = workspaces.windows[id], displayID(of: record.home) != area(of: tab)?.id { fitToTab(id) }
        }
        var plan = Plan()
        for id in records.keys.sorted() {
            var record = records[id]!
            let wanted: Placement = workspaces.isVisible(id) ? .shown : .parked
            guard record.canMove, record.placement != wanted else { continue }
            record.version += 1
            record.placement = .unknown
            records[id] = record
            if wanted == .shown {
                plan.shows.append(MoveOrder(window: id, version: record.version, origin: record.home.origin,
                                            size: record.needsSize ? record.home.size : nil))
            } else {
                plan.parks.append(MoveOrder(window: id, version: record.version,
                                            origin: Parking.origin(for: record.home, displays: bounds), size: nil))
            }
        }
        if focusing, let tab = workspaces.focusedStrip?.activeID,
           let target = workspaces.mostRecent(in: tab, where: { records[$0]?.canFocus == true }) {
            plan.focus = target
            focused = target
            issuedFocus[target] = now
            plan.raises = floatersAbove(target)
        } else if focusing {
            focused = nil
        }
        return plan
    }

    public func floatersAbove(_ id: WindowID) -> [WindowID] {
        guard let tab = workspaces.windows[id], let record = records[id], record.tile != nil else { return [] }
        let layout = workspaces.layout(of: tab)
        guard layout.kind != .free, layout.maximized == nil else { return [] }
        return workspaces.recent.reversed().filter {
            workspaces.windows[$0] == tab && records[$0]?.isPresent == true && records[$0]?.tile == nil
                && records[$0]?.info.pid != record.info.pid
        }
    }

    @discardableResult
    public mutating func confirm(_ order: MoveOrder, landed: CGRect?, asShown: Bool) -> Bool {
        guard var record = records[order.window], record.version == order.version else { return false }
        record.placement = asShown ? .shown : .parked
        var learned = false
        if asShown, let asked = order.size {
            record.info.frame = landed ?? CGRect(origin: order.origin, size: asked)
            if let landed, !Parking.isParked(landed, displays: bounds) {
                record.home = landed
                if record.tile != nil {
                    if landed.width > max(asked.width, record.minimum.width) + 24 {
                        record.minimum.width = landed.width
                        learned = true
                    }
                    if landed.height > max(asked.height, record.minimum.height) + 24 {
                        record.minimum.height = landed.height
                        learned = true
                    }
                }
            }
        }
        records[order.window] = record
        return learned
    }

    public var hasUnfinishedMoves: Bool { records.values.contains { $0.canMove && $0.placement == .unknown } }

    public mutating func journal() -> Journal {
        journalChanged = false
        let current = records.values.map {
            Journal.Entry(pid: $0.info.pid, windowID: $0.info.id, origin: $0.original.origin, size: $0.original.size)
        }
        return Journal(entries: (current + recovered.values).sorted { $0.windowID < $1.windowID })
    }

    public mutating func journalFailed() { journalChanged = true }

    public func restoreOrders() -> [MoveOrder] {
        records.values.filter { !$0.info.isFullScreen }.sorted { $0.info.id < $1.info.id }.map {
            let frame = Fit.recovered($0.original, displays)
            return MoveOrder(window: $0.info.id, version: $0.version, origin: frame.origin, size: frame.size)
        }
    }

    public func journal(ofUnrestored ids: Set<WindowID>) -> Journal {
        let failed = records.values.filter { ids.contains($0.info.id) }.map {
            Journal.Entry(pid: $0.info.pid, windowID: $0.info.id, origin: $0.original.origin, size: $0.original.size)
        }
        return Journal(entries: (failed + recovered.values).sorted { $0.windowID < $1.windowID })
    }
}

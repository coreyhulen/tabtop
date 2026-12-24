import CoreGraphics
import Foundation

public struct WindowInfo: Equatable {
    public let id: WindowID
    public let pid: Int32
    public let bundleID: String
    public var frame: CGRect
    public var isMinimized: Bool
    public var isFullScreen: Bool
    public var title: String?

    public init(id: WindowID, pid: Int32, bundleID: String, frame: CGRect,
                isMinimized: Bool = false, isFullScreen: Bool = false, title: String? = nil) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.frame = frame
        self.isMinimized = isMinimized
        self.isFullScreen = isFullScreen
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
    var homesBySetup: [String: CGRect]
    var needsSize: Bool
    var isHidden = false
    var placedByHand = false
    var adoptedAt: TimeInterval

    var canMove: Bool { !info.isMinimized && !info.isFullScreen }
    var canFocus: Bool { !info.isMinimized && !isHidden }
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
            SavedDesk.Window(id: $0.info.id, pid: $0.info.pid, homes: $0.homesBySetup.merging([setup: $0.home]) { $1 },
                             placedByHand: $0.placedByHand)
        }
        for (id, value) in remembered where records[id] == nil {
            copy.assign(id, to: value.tab)
            windows.append(value.saved)
        }
        return SavedDesk(workspaces: copy, windows: windows.sorted { $0.id < $1.id })
    }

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
                                 now: TimeInterval) -> Outcome {
        guard !displays.isEmpty else { return Outcome() }
        var outcome = Outcome()
        for info in windows {
            if records[info.id] == nil {
                outcome.merge(adopt(info, arrival: arrival, now: now))
            } else {
                outcome.merge(update(info, frameIsCurrent: versions[info.id] == records[info.id]?.version, now: now))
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
                                  homesBySetup: memory?.saved.homes ?? [:], needsSize: false, adoptedAt: now)
        record.info.title = nil
        record.placedByHand = memory?.saved.placedByHand ?? false

        let here = displayID(of: home).flatMap { workspaces.strip(on: $0)?.activeID }
            ?? workspaces.focusedStrip!.activeID
        var tab = here
        var switches = false
        let picked = expected.removeValue(forKey: info.bundleID).flatMap { $0.until > now ? $0.tab : nil }
        if let known = memory?.tab, workspaces.tab(known) != nil {
            tab = known
        } else if arrival == .opened, let picked, workspaces.tab(picked) != nil {
            tab = picked
            switches = true
            record.placedByHand = true
        } else if let rule = workspaces.home(for: info.bundleID, title: info.title) {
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

        let settled = records[info.id]!
        records[info.id]!.needsSize = !Fit.close(CGRect(origin: settled.home.origin, size: info.frame.size), settled.home)
        if !wasParked && Fit.close(settled.home, info.frame) { records[info.id]!.placement = .shown }

        guard arrival == .opened, !workspaces.isVisible(info.id) else { return Outcome(needsPlan: true) }
        if switches {
            workspaces.select(tab)
            workspaces.touch(info.id)
        } else {
            issuedFocus[info.id] = now + 1
        }
        return Outcome(needsPlan: true, refocus: true)
    }

    private mutating func update(_ info: WindowInfo, frameIsCurrent: Bool, now: TimeInterval) -> Outcome {
        var record = records[info.id]!
        var outcome = Outcome()
        let couldMove = record.canMove
        record.info.isMinimized = info.isMinimized
        record.info.isFullScreen = info.isFullScreen
        if !couldMove && record.canMove {
            record.placement = .unknown
            record.version += 1
            outcome.needsPlan = true
        }
        if couldMove && !record.canMove && info.isMinimized && focused == info.id {
            focused = nil
            focusLostAt = now
            outcome.refocus = true
        }
        records[info.id] = record

        if frameIsCurrent && couldMove && record.canMove && isOutOfPlace(record, at: info.frame) {
            outcome.merge(reactToMovedWindow(info, now: now))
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

    private mutating func reactToMovedWindow(_ info: WindowInfo, now: TimeInterval) -> Outcome {
        var record = records[info.id]!
        let isParked = Parking.isParked(info.frame, displays: bounds)
        if record.placement == .parked || isParked {
            guard corrections.allow(info.id, now: now) else { return Outcome() }
            record.placement = .unknown
            record.version += 1
            records[info.id] = record
            return Outcome(needsPlan: true)
        }

        let allowed = Fit.belowStrip(info.frame, displays)
        record.original = info.frame
        record.home = allowed
        record.info.frame = info.frame
        journalChanged = true
        var outcome = Outcome()
        if !Fit.close(allowed, info.frame) {
            if corrections.allow(info.id, now: now) {
                record.placement = .unknown
                record.version += 1
                record.needsSize = true
                outcome.needsPlan = true
            } else {
                record.home = info.frame
            }
        }
        records[info.id] = record
        if let display = displayID(of: info.frame), let tab = workspaces.windows[info.id],
           display != workspaces.strip(holding: tab)?.display, let target = workspaces.strip(on: display)?.activeID {
            workspaces.moveByHand(info.id, to: target)
            records[info.id]!.placedByHand = true
            workspaces.touch(info.id)
        }
        return outcome
    }

    private mutating func applyLateTitle(_ info: WindowInfo, now: TimeInterval) -> Outcome {
        guard let record = records[info.id], !record.placedByHand, let title = info.title,
              now - record.adoptedAt < Self.titleGracePeriod,
              let rule = workspaces.titleRules.first(where: {
                  $0.bundleID == info.bundleID && title.range(of: $0.contains, options: .caseInsensitive) != nil
              }), workspaces.windows[info.id] != rule.tab else { return Outcome() }
        workspaces.assign(info.id, to: rule.tab)
        fitToTab(info.id)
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
        for id in ids(pid: pid) { records[id]!.isHidden = hidden }
        guard hidden, let id = focused, records[id]?.info.pid == pid else { return Outcome() }
        focused = nil
        focusLostAt = now
        return Outcome(refocus: true)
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
        fitToTab(id)
    }

    public mutating func fitWindowsToTabs() {
        for id in records.keys { fitToTab(id) }
    }

    private mutating func fitToTab(_ id: WindowID) {
        guard var record = records[id], let tab = workspaces.windows[id], let area = area(of: tab),
              displayID(of: record.home) != area.id || !Fit.isReachable(record.home, displays) else { return }
        let old = Fit.display(for: record.home, displays)
        record.home = Fit.into(record.home, from: old == area ? nil : old?.usable, to: area.usable)
        record.needsSize = true
        record.placement = .unknown
        record.version += 1
        records[id] = record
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
                record.homesBySetup[oldSetup] = record.home
                let target = workspaces.windows[id].flatMap(area) ?? new[0]
                if let kept = record.homesBySetup[setup], displayID(of: kept) == target.id {
                    record.home = Fit.belowStrip(kept, new)
                } else {
                    let from = Fit.display(for: record.home, old)
                    if from != target { record.home = Fit.into(record.home, from: from?.usable, to: target.usable) }
                }
                record.needsSize = true
            }
            record.placement = .unknown
            record.version += 1
            records[id] = record
        }
        userActed()
    }

    public mutating func plan(focusing: Bool, now: TimeInterval) -> Plan {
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
        } else if focusing {
            focused = nil
        }
        return plan
    }

    public mutating func confirm(_ order: MoveOrder, landed: CGRect?, asShown: Bool) {
        guard var record = records[order.window], record.version == order.version else { return }
        record.placement = asShown ? .shown : .parked
        if let landed, asShown, order.size != nil {
            record.needsSize = false
            if !Parking.isParked(landed, displays: bounds) { record.home = landed }
        }
        records[order.window] = record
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

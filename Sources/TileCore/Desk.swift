// SPDX-License-Identifier: MIT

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
    public let isUnread: Bool
    public let isDialog: Bool

    public init(id: WindowID, pid: Int32, bundleID: String, frame: CGRect,
                isMinimized: Bool = false, isFullScreen: Bool = false, isResizable: Bool = true,
                title: String? = nil, isUnread: Bool = false, isDialog: Bool = false) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.frame = frame
        self.isMinimized = isMinimized
        self.isFullScreen = isFullScreen
        self.isResizable = isResizable && !isDialog
        self.title = title
        self.isUnread = isUnread
        self.isDialog = isDialog
    }
}

public enum Placement: Equatable { case unknown, shown, parked }

public struct WindowRecord: Equatable {
    public internal(set) var info: WindowInfo
    public internal(set) var original: CGRect
    public internal(set) var home: CGRect {
        didSet { if info.isDialog { home.size = info.frame.size } }
    }
    public internal(set) var placement = Placement.unknown
    public internal(set) var version = 0
    public internal(set) var tile: CGRect?
    var homesBySetup: [String: CGRect]
    var floatFrame: CGRect?
    var hasLivedFree = false
    var settledTab: TabID?
    var minimum = CGSize.zero
    var insistedSize: CGSize?
    var isHidden = false
    var placedByHand = false
    var areaTitle: String?
    var owner: WindowID?
    var adoptedAt: TimeInterval

    var isFinder: Bool { info.bundleID == Workspaces.finder }
    var canMove: Bool { !info.isMinimized && !info.isFullScreen }
    var canFocus: Bool { !info.isMinimized && !isHidden }
    var isPresent: Bool { canMove && !isHidden }
    var isSizeUnsure = false
    var needsSize: Bool {
        !info.isDialog && (isSizeUnsure || abs(home.width - info.frame.width) > 0.5 || abs(home.height - info.frame.height) > 0.5)
    }

    func parkingOrigin(_ displays: [CGRect]) -> CGPoint {
        Parking.origin(for: CGRect(origin: home.origin, size: info.frame.size), displays: displays)
    }

    mutating func learnMinimum(from size: CGSize, asked: CGSize) -> Bool {
        var learned = false
        if size.width > max(asked.width, minimum.width) + 24 {
            minimum.width = size.width
            learned = true
        }
        if size.height > max(asked.height, minimum.height) + 24 {
            minimum.height = size.height
            learned = true
        }
        return learned
    }

    mutating func keepTopInPlace(at size: CGSize) {
        guard let tile else { return }
        home = CGRect(origin: tile.origin, size: size)
        isSizeUnsure = false
        placement = .unknown
        version += 1
    }

    func startsOffItsTile(_ frame: CGRect) -> Bool { tile.map { abs(frame.minX - $0.minX) > 2 || abs(frame.minY - $0.minY) > 2 } ?? false }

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
    public var focusesDesktop = false
    public var isEmpty: Bool { shows.isEmpty && parks.isEmpty && focus == nil && raises.isEmpty && !focusesDesktop }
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

    public var settings: Preferences { workspaces.settings }

    public func keeping(windowsOwnedBy owners: [WindowID: Int32]) -> SavedDesk {
        SavedDesk(workspaces: workspaces, windows: windows.filter { owners[$0.id] == $0.pid })
    }
}

public struct Outcome: Equatable {
    public var needsPlan = false
    public var refocus = false
    public var isWaiting = false
    public init(needsPlan: Bool = false, refocus: Bool = false, isWaiting: Bool = false) {
        self.needsPlan = needsPlan
        self.refocus = refocus
        self.isWaiting = isWaiting
    }

    mutating func merge(_ other: Outcome) {
        needsPlan = needsPlan || other.needsPlan
        refocus = refocus || other.refocus
        isWaiting = isWaiting || other.isWaiting
    }
}

public struct Desk {
    public enum Arrival { case existing, opened }

    public internal(set) var workspaces: Workspaces
    public private(set) var displays: [DisplayArea]
    public internal(set) var records: [WindowID: WindowRecord] = [:]
    public private(set) var focused: WindowID?
    public private(set) var journalChanged = false

    private var remembered: [WindowID: (saved: SavedDesk.Window, tab: TabID)] = [:]
    private var recovered: [WindowID: Journal.Entry] = [:]
    private var issuedFocus: [WindowID: TimeInterval] = [:]
    private var focusLostAt: TimeInterval?
    private var expected: [String: (tab: TabID, until: TimeInterval)] = [:]
    private var corrections = Limiter<WindowID>(limit: 3, period: 10)
    private var settling: [Int32: Settling] = [:]
    private var quietApps: Set<String> = []
    private var quietLaunches: [Int32: TimeInterval] = [:]
    private var isStarting = true
    private var tiledInOther: Set<WindowID> = []
    private var shownTabs: Set<TabID> = []
    private var justFloated: Set<WindowID> = []

    private struct Settling {
        let launched: TimeInterval
        var seen: Set<WindowID> = []
        var firstSeen: TimeInterval = 0
        var lastSeen: TimeInterval = 0
    }

    private var dragged: (id: WindowID, start: CGRect, sides: Set<Side>)?
    private var refocuses = Limiter<Int>(limit: 4, period: 5)

    static let echoPeriod: TimeInterval = 0.5
    static let titleGracePeriod: TimeInterval = 5
    static let quietPeriod: TimeInterval = 1
    static let longestSettling: TimeInterval = 6
    static let launchPeriod: TimeInterval = 30
    static let quietLaunchPeriod: TimeInterval = 60

    public init(displays: [DisplayArea], saved: SavedDesk? = nil, journal: Journal? = nil) {
        self.displays = displays
        workspaces = saved?.workspaces ?? Workspaces(displays: displays.map(\.id))
        workspaces.switchToEvenDefaultOnce()
        tiledInOther = workspaces.removeLayoutsOfOthers()
        workspaces.showDisplays(displays.map(\.id))
        let tabs = workspaces.detachWindows()
        for window in saved?.windows ?? [] {
            if let tab = tabs[window.id] { remembered[window.id] = (window, tab) }
        }
        workspaces.forgetWindows(except: Set(remembered.keys))
        for entry in journal?.entries ?? [] { recovered[entry.windowID] = entry }
    }

    public init(saved: SavedDesk?) {
        let known = saved?.workspaces.strips.map(\.display) ?? []
        let areas = (known.isEmpty ? ["display"] : known).map { DisplayArea(id: $0, bounds: .zero, usable: .zero) }
        self.init(displays: areas, saved: saved)
    }

    public var saved: SavedDesk {
        var copy = workspaces
        for record in records.values { copy.remember(fingerprint(of: record), for: record.info.id) }
        for id in records.keys.filter({ !copy.recent.contains($0) }).sorted() + copy.recent.reversed() { rememberFloatPlace(of: id, in: &copy) }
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

    var setup: String { Self.setupKey(displays) }

    static func setupKey(_ displays: [DisplayArea]) -> String {
        displays.map {
            "\($0.id)@\(Int($0.bounds.minX)),\(Int($0.bounds.minY)),\(Int($0.bounds.width))x\(Int($0.bounds.height))"
        }.sorted().joined(separator: "|")
    }

    func area(of tab: TabID) -> DisplayArea? {
        guard let id = workspaces.strip(holding: tab)?.display else { return nil }
        return displays.first { $0.id == id }
    }

    private func displayID(of frame: CGRect) -> DisplayID? { Fit.display(for: frame, displays)?.id }

    public func windowCount(in tab: TabID) -> Int {
        workspaces.windows(in: tab).filter { records[$0]?.info.isMinimized == false }.count
    }

    public var emptyFocusedTab: TabID? {
        guard let strip = workspaces.focusedStrip, !workspaces.desktops.contains(strip.display),
              case let tab = strip.activeID, !workspaces.isOther(tab), windowCount(in: tab) == 0 else { return nil }
        return tab
    }

    public func confirmedVersions(pid: Int32) -> [WindowID: Int] {
        records.filter { $0.value.info.pid == pid && $0.value.placement != .unknown }.mapValues(\.version)
    }

    public func unseenWindows(pid: Int32) -> Set<WindowID> {
        Set(remembered.filter { $0.value.saved.pid == pid && records[$0.key] == nil }.keys)
    }

    public func isInView(pid: Int32) -> Bool {
        records.values.contains { $0.info.pid == pid && $0.canFocus && workspaces.isVisible($0.info.id) }
    }

    public mutating func observe(_ windows: [WindowInfo], arrival: Arrival, versions: [WindowID: Int],
                                 byUser: Bool = false, sortsTitles: Bool = false, now: TimeInterval) -> Outcome {
        guard !displays.isEmpty else { return Outcome() }
        var outcome = Outcome()
        for info in windows where !info.isDialog && isDialog(info.id) { forgetDialog(info.id) }
        let (fresh, isWaiting, hasSettled) = settled(windows.filter { !$0.isDialog }, now: now)
        outcome.isWaiting = isWaiting
        let picked = arrival == .opened ? fresh.first.flatMap { pickedTab(for: $0.bundleID, now: now) } : nil
        fillSlots(with: picked == nil ? fresh : Array(fresh.dropFirst()), byEvidence: arrival == .existing || hasSettled)
        for info in windows {
            if records[info.id] == nil {
                guard fresh.contains(where: { $0.id == info.id }) else { continue }
                let isLeading = info.id == fresh[0].id
                outcome.merge(adopt(info, arrival: arrival, isLeading: isLeading, picked: isLeading ? picked : nil, now: now))
            } else {
                outcome.merge(update(info, frameIsCurrent: versions[info.id] == records[info.id]?.version,
                                     byUser: byUser, now: now))
            }
        }
        for info in windows where info.isDialog && records[info.id] == nil {
            guard let owner = ownerWindow(of: info) else { continue }
            outcome.merge(adopt(info, arrival: arrival, isLeading: true, picked: nil, owner: owner, now: now))
        }
        if sortsTitles { for info in windows where records[info.id] != nil && !fresh.contains(info) { outcome.merge(sortByTitle(info)) } }
        return outcome
    }

    mutating func openQuietly(_ apps: [String]) {
        let open = Set(records.values.map(\.info.bundleID))
        quietApps = Set(apps).subtracting(open)
    }

    private func isOpeningQuietly(_ pid: Int32, now: TimeInterval) -> Bool { quietLaunches[pid].map { now < $0 } ?? false }

    public func missingWindows(pid: Int32, now: TimeInterval) -> Int {
        guard isOpeningQuietly(pid, now: now), settling[pid] == nil,
              let window = records.values.first(where: { $0.info.pid == pid && !$0.info.isDialog }) else { return 0 }
        return workspaces.slots(for: window.info.bundleID).filter { $0.window == nil }.count
    }

    public mutating func appLaunched(pid: Int32, bundleID: String, now: TimeInterval) {
        if quietApps.remove(bundleID) != nil { quietLaunches[pid] = now + Self.quietLaunchPeriod }
        guard !workspaces.slots(for: bundleID).isEmpty, ids(pid: pid).isEmpty else { return }
        settling[pid] = Settling(launched: now)
    }

    private mutating func settled(_ windows: [WindowInfo], now: TimeInterval) -> (fresh: [WindowInfo], isWaiting: Bool, hasSettled: Bool) {
        let new = windows.filter { records[$0.id] == nil }
        guard let pid = windows.first?.pid, var state = settling[pid] else { return (new, false, false) }
        if state.seen.isEmpty && now - state.launched >= Self.launchPeriod {
            settling[pid] = nil
            return (new, false, false)
        }
        if new.contains(where: { !state.seen.contains($0.id) }) {
            if state.seen.isEmpty { state.firstSeen = now }
            state.seen.formUnion(new.map(\.id))
            state.lastSeen = now
        }
        let isDone = !state.seen.isEmpty
            && (now - state.lastSeen >= Self.quietPeriod || now - state.firstSeen >= Self.longestSettling)
        settling[pid] = isDone ? nil : state
        return isDone ? (new, false, true) : ([], !new.isEmpty, false)
    }

    private mutating func fillSlots(with fresh: [WindowInfo], byEvidence: Bool) {
        for (bundleID, infos) in Dictionary(grouping: fresh, by: \.bundleID) {
            let slots = workspaces.slots(for: bundleID)
            guard !slots.isEmpty else { continue }
            let waiting = infos.filter { info in
                let isRemembered = remembered[info.id]?.saved.pid == info.pid
                if !isRemembered { workspaces.freeSlot(of: info.id) }
                return !isRemembered && workspaces.titleRule(for: bundleID, title: info.title) == nil
            }
            workspaces.fillSlots(of: bundleID, WindowSlot.match(workspaces.slots(for: bundleID), to: waiting.map {
                ($0.id, workspaces.titleHash($0.title), $0.frame)
            }, byEvidence: byEvidence))
        }
    }

    private func fingerprint(of record: WindowRecord) -> Fingerprint {
        var frames: [CGRect] = []
        let parked = CGRect(origin: record.parkingOrigin(bounds), size: record.info.frame.size)
        for frame in [record.home, record.original, parked] where !frames.contains(where: { Fit.close($0, frame) }) { frames.append(frame) }
        return Fingerprint(titleHash: workspaces.titleHash(record.info.title), frames: frames)
    }

    private mutating func pickedTab(for bundleID: String, now: TimeInterval) -> TabID? {
        expected.removeValue(forKey: bundleID).flatMap { $0.until > now && workspaces.tab($0.tab) != nil ? $0.tab : nil }
    }

    public func isDialog(_ id: WindowID) -> Bool { records[id]?.info.isDialog == true }

    private func ownerWindow(of dialog: WindowInfo) -> WindowID? {
        let known = remembered[dialog.id].flatMap { $0.saved.pid == dialog.pid ? $0.tab : nil }
        let windows = records.values.filter { $0.info.pid == dialog.pid && !$0.info.isDialog && !$0.info.isMinimized }.map(\.info.id).sorted()
        let latest = workspaces.recent.filter(windows.contains) + windows
        return latest.first { known != nil && workspaces.windows[$0] == known } ?? latest.first
    }

    private mutating func forgetDialog(_ id: WindowID) {
        guard let record = records.removeValue(forKey: id) else { return }
        recovered[id] = Journal.Entry(pid: record.info.pid, windowID: id, origin: record.original.origin, size: record.original.size)
        workspaces.forget(id)
    }

    private mutating func keepDialogsWithTheirWindows() {
        for (id, record) in records where !record.placedByHand {
            guard let tab = record.owner.flatMap({ workspaces.windows[$0] }), workspaces.windows[id] != tab else { continue }
            workspaces.assign(id, to: tab)
        }
    }

    private enum Home { case tab(TabID), current, other }

    private func home(for info: WindowInfo) -> Home {
        if let rule = workspaces.titleRule(for: info.bundleID, title: info.title) { return .tab(rule.tab) }
        if let slot = workspaces.slot(of: info.id)?.slot { return .tab(slot.tab) }
        if let rule = workspaces.appRules[info.bundleID] { return .tab(rule) }
        return workspaces.slots(for: info.bundleID).isEmpty ? .other : .current
    }

    private func isClaimed(_ tab: TabID) -> Bool {
        workspaces.isClaimed(tab) || remembered.values.contains { $0.tab == tab }
            || !workspaces.windows(in: tab).isEmpty
    }

    private mutating func adopt(_ info: WindowInfo, arrival: Arrival, isLeading: Bool, picked: TabID?, owner: WindowID? = nil, now: TimeInterval) -> Outcome {
        let memory = remembered.removeValue(forKey: info.id).flatMap { $0.saved.pid == info.pid ? $0 : nil }
        let entry = recovered.removeValue(forKey: info.id).flatMap { $0.pid == info.pid ? $0 : nil }
        let wasParked = Parking.isParked(info.frame, displays: bounds)
        var original = info.frame
        var start = info.frame
        if let entry {
            let saved = Fit.recovered(entry.frame(currentSize: info.frame.size), displays)
            if wasParked || !Fit.isReachable(info.frame, displays) || Fit.close(Fit.belowStrip(saved, displays), info.frame) {
                start = saved
            }
            original = saved
        } else if wasParked {
            original = Fit.recovered(CGRect(origin: CGPoint(x: 1e6, y: 1e6), size: info.frame.size), displays)
            start = original
        }

        var home = Fit.belowStrip(start, displays)
        var record = WindowRecord(info: info, original: original, home: home,
                                  homesBySetup: memory?.saved.homes ?? [:], adoptedAt: now)
        record.placedByHand = memory?.saved.placedByHand ?? false
        record.owner = owner

        let display = displayID(of: home).flatMap { workspaces.strip(on: $0)?.display } ?? workspaces.focusedStrip!.display
        let known = memory.flatMap { workspaces.tab($0.tab) == nil ? nil : $0.tab }
        let current = workspaces.currentTab(on: display)!
        var tab: TabID
        var switches = arrival == .opened && isLeading
        if let picked {
            tab = picked
            switches = true
            record.placedByHand = workspaces.appRules[info.bundleID] != picked
        } else if let known, record.placedByHand || info.isUnread {
            tab = known
        } else if let owner, let own = workspaces.windows[owner] {
            tab = own
        } else {
            switch self.home(for: info) {
            case .tab(let rule): tab = rule
            case .current: tab = known.flatMap { workspaces.isOther($0) ? nil : $0 } ?? current
            case .other: tab = workspaces.other(on: display)!.id
            }
        }

        switches = switches && (picked != nil || !workspaces.staysPut(info.bundleID, in: tab) && !isOpeningQuietly(info.pid, now: now))
        let wasTiledInOther = tiledInOther.remove(info.id) != nil && workspaces.isOther(tab)
        if workspaces.isOther(tab) || info.isDialog { home = Fit.clearOfStrip(wasTiledInOther ? original : start, displays) }
        if !wasTiledInOther, let kept = memory?.saved.homes[setup], displayID(of: kept) == workspaces.strip(holding: tab)?.display {
            home = Fit.clearOfStrip(kept, displays)
        }
        if known == tab { record.settledTab = tab }
        if !info.isDialog, let rule = workspaces.titleRule(for: info.bundleID, title: info.title), rule.tab == tab { record.areaTitle = rule.contains }
        record.home = home
        workspaces.assign(info.id, to: tab)
        records[info.id] = record
        journalChanged = true
        fitToTab(info.id)

        if arrival == .opened && !info.isDialog && !workspaces.layout(of: tab).tilesNewWindows && areas(in: tab)[info.id] == nil {
            editLayout(of: tab) { $0.floating.insert(info.id) }
        }
        if !wasParked && Fit.close(records[info.id]!.home, info.frame) { records[info.id]!.placement = .shown }

        if arrival == .opened { isStarting = false }
        if isStarting && !workspaces.isActive(tab) && workspaces.isOther(tab), let strip = workspaces.strip(holding: tab),
           !isClaimed(strip.activeID) {
            workspaces.show(tab)
        }
        guard arrival == .opened, !workspaces.isVisible(info.id) else {
            if picked != nil { workspaces.touch(info.id) }
            return Outcome(needsPlan: true, refocus: picked != nil)
        }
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
                if let tile = record.tile, record.startsOffItsTile(info.frame), !Fit.close(info.frame.size, tile.size),
                   let insisted = record.insistedSize, Fit.close(insisted, info.frame.size) {
                    _ = record.learnMinimum(from: info.frame.size, asked: tile.size)
                    record.keepTopInPlace(at: info.frame.size)
                } else {
                    record.insistedSize = info.frame.size
                    record.home = record.tile ?? record.home
                    record.placement = .unknown
                    record.version += 1
                }
                records[info.id] = record
                return Outcome(needsPlan: true)
            }
            if record.tile != nil {
                records[info.id]!.home = info.frame
                return Outcome()
            }
        }
        if changesDisplay, let display, let active = workspaces.strip(on: display)?.activeID {
            workspaces.moveByHand(info.id, to: active)
            workspaces.showOverCurrent(info.id)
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

        let allowed = Fit.clearOfStrip(info.frame, displays)
        record.original = info.frame
        record.home = allowed
        if record.floatFrame != nil || workspaces.layout(of: tab).floating.contains(info.id) { record.floatFrame = allowed }
        journalChanged = true
        var outcome = Outcome()
        if !Fit.close(record.home, info.frame) {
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
            resizeTile(info.id, to: info.frame, moving: Self.movedSides(info.frame, from: record.home))
        } else {
            let center = CGPoint(x: info.frame.midX, y: info.frame.midY)
            let tab = workspaces.windows[info.id]!
            let layout = workspaces.layout(of: tab)
            let own = layout.slot(of: info.id)
            let under = layout.slots.enumerated().first { index, slot in
                index != own && slot.contains { records[$0]?.isPresent == true && records[$0]?.tile?.contains(center) == true }
            }?.element
            if let under, let front = workspaces.recent.first(where: under.contains) ?? under.last, layout.maximized == nil {
                editByHand(tab) { $0.swap(info.id, front) }
            } else if layout.maximized == nil, layout.kind.keepsAreas,
                      let empty = areas(of: layout, in: tab).firstIndex(where: { $0.windows.isEmpty && $0.frame.contains(center) }) {
                editByHand(tab) { $0.move(info.id, toEmpty: empty) }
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

    public func isBeingMoved(_ id: WindowID, at frame: CGRect, version: Int) -> Bool {
        guard let record = records[id], record.version == version, record.placement == .shown, dragged == nil else { return false }
        return abs(frame.width - record.home.width) <= 2 && abs(frame.height - record.home.height) <= 2
            && hypot(frame.minX - record.home.minX, frame.minY - record.home.minY) > 3
    }

    public mutating func dragging(_ id: WindowID, at frame: CGRect, version: Int) -> Bool {
        guard let record = records[id], record.version == version, record.placement == .shown,
              let tile = record.tile, let tab = workspaces.windows[id], workspaces.layout(of: tab).maximized != id,
              dragged == nil || dragged!.id == id else { return false }
        let start = dragged?.start ?? record.home
        guard abs(frame.width - start.width) > 2 || abs(frame.height - start.height) > 2 || dragged != nil,
              displayID(of: frame) == displayID(of: tile) else { return false }
        let sides = (dragged?.sides ?? []).union(Self.movedSides(frame, from: start))
        dragged = (id, start, sides)
        resizeTile(id, to: frame, moving: sides)
        records[id]!.home = frame
        records[id]!.info.frame = frame
        return true
    }

    private static func movedSides(_ frame: CGRect, from start: CGRect) -> Set<Side> {
        var sides: Set<Side> = []
        if abs(frame.minX - start.minX) > 2 { sides.insert(.left) }
        if abs(frame.maxX - start.maxX) > 2 { sides.insert(.right) }
        if abs(frame.minY - start.minY) > 2 { sides.insert(.up) }
        if abs(frame.maxY - start.maxY) > 2 { sides.insert(.down) }
        return sides
    }

    private mutating func resizeTile(_ id: WindowID, to frame: CGRect, moving sides: Set<Side>) {
        guard let tile = records[id]?.tile, let tab = workspaces.windows[id], let area = area(of: tab)?.usable,
              workspaces.layout(of: tab).maximized != id else { return }
        var edges: [Side: CGFloat] = [:]
        if sides.contains(.left) { edges[.left] = frame.minX - tile.minX }
        if sides.contains(.right) { edges[.right] = frame.maxX - tile.maxX }
        if sides.contains(.up) { edges[.up] = frame.minY - tile.minY }
        if sides.contains(.down) { edges[.down] = frame.maxY - tile.maxY }
        let records = records
        let setup = setup
        editLayout(of: tab) {
            $0.resize(id, from: tile, edges: edges, in: area, setup: setup,
                      present: { records[$0]?.isPresent == true }, minimum: { records[$0]?.minimum ?? .zero })
        }
    }

    mutating func editLayout(of tab: TabID, _ change: (inout TabLayout) -> Void) {
        var layout = workspaces.layout(of: tab)
        let floating = layout.floating
        change(&layout)
        justFloated.formUnion(layout.floating.subtracting(floating))
        workspaces.setLayout(layout, of: tab)
    }

    mutating func editByHand(_ tab: TabID, _ change: (inout TabLayout) -> Void) {
        let areas = areas(in: tab)
        editLayout(of: tab) {
            change(&$0)
            $0.rememberMovesByHand(areas)
        }
    }

    private mutating func sortByTitle(_ info: WindowInfo) -> Outcome {
        guard !isDialog(info.id), let rule = workspaces.titleRule(for: info.bundleID, title: info.title) else { return Outcome() }
        guard workspaces.windows[info.id] != rule.tab else { return Outcome(needsPlan: claimArea(of: rule, for: info.id)) }
        let wasFocused = focused == info.id
        workspaces.freeSlot(of: info.id)
        assignNow(info.id, to: rule.tab)
        _ = claimArea(of: rule, for: info.id)
        return Outcome(needsPlan: true, refocus: wasFocused && !workspaces.isVisible(info.id))
    }

    func areas(in tab: TabID) -> [WindowID: Int] {
        var areas = workspaces.areas(in: tab)
        for rule in workspaces.titleRules where rule.tab == tab && rule.area != nil {
            for (id, record) in records where record.areaTitle == rule.contains && record.info.bundleID == rule.bundleID && workspaces.windows[id] == tab {
                areas[id] = rule.area
            }
        }
        return areas
    }

    private func sits(_ id: WindowID, in area: Int, of tab: TabID) -> Bool {
        let layout = workspaces.layout(of: tab)
        return layout.slot(of: id).map { $0 + 1 == min(area, layout.slots.count) } ?? false
    }

    private mutating func claimArea(of rule: TitleRule, for id: WindowID) -> Bool {
        guard let area = rule.area, records[id]!.areaTitle != rule.contains else { return false }
        let others = records.values.filter { $0.info.id != id && $0.info.bundleID == rule.bundleID && workspaces.windows[$0.info.id] == rule.tab }
        let isThere = sits(id, in: area, of: rule.tab)
        let isTaken = others.contains { other in
            other.areaTitle == rule.contains
                || !isThere && workspaces.titleRule(for: rule.bundleID, title: other.info.title) == rule && sits(other.info.id, in: area, of: rule.tab)
        }
        guard !isTaken else { return false }
        workspaces.freeSlot(of: id)
        records[id]!.areaTitle = rule.contains
        if !isThere { takeArea(id, in: rule.tab) }
        return !isThere
    }

    private mutating func takeArea(_ id: WindowID, in tab: TabID) {
        guard let record = records[id], record.info.isResizable, workspaces.windows[id] == tab, !alwaysFloats(id),
              workspaces.layout(of: tab).kind != .free else { return }
        let areas = areas(in: tab)
        editLayout(of: tab) { $0.reseat(id, isPresent: record.isPresent, areas: areas) }
    }

    private mutating func assignNow(_ id: WindowID, to tab: TabID) {
        workspaces.moveByHand(id, to: tab)
        records[id]!.placedByHand = false
    }

    public func alwaysFloats(_ id: WindowID) -> Bool {
        guard let info = records[id]?.info, !info.isDialog else { return false }
        return workspaces.floats(workspaces.rule(for: info.bundleID, title: info.title, window: id))
    }

    private mutating func changingRules(of bundleID: String, _ change: (inout Desk) -> Void) {
        let ids = records.values.filter { $0.info.bundleID == bundleID }.map(\.info.id)
        let floated = Set(ids.filter(alwaysFloats))
        change(&self)
        for id in ids where alwaysFloats(id) != floated.contains(id) { setFloating(id, alwaysFloats(id)) }
    }

    mutating func setFloats(_ rule: AppRule, _ value: Bool) {
        changingRules(of: rule.bundleID) { $0.workspaces.setFloats(rule, value) }
    }

    mutating func alwaysFloat(_ id: WindowID, _ value: Bool) {
        guard let info = records[id]?.info, let tab = workspaces.windows[id] else { return }
        if case .all = workspaces.rule(for: info.bundleID, title: info.title, window: id) { assignWindow(id, to: tab) }
        let rule = workspaces.rule(for: info.bundleID, title: info.title, window: id)
        if case .all = rule { return }
        setFloats(rule, value)
        setFloating(id, value)
    }

    public func rule(of id: WindowID) -> AppRule? {
        isDialog(id) ? nil : records[id].map { workspaces.rule(for: $0.info.bundleID, title: $0.info.title, window: id) }
    }

    mutating func setTab(_ tab: TabID?, for rule: AppRule) {
        switch rule {
        case .all(let bundleID): assignApp(bundleID, to: tab)
        case .window(let bundleID, let number):
            guard let tab, workspaces.tab(tab) != nil, !workspaces.isOther(tab) else { return }
            if let window = workspaces.slots(for: bundleID).first(where: { $0.number == number })?.window, records[window] != nil {
                assignWindow(window, to: tab)
            } else {
                workspaces.moveSlot(number, of: bundleID, to: tab)
            }
        case .title(let bundleID, let text):
            if let tab { workspaces.moveTitleRule(bundleID, contains: text, to: tab) }
        }
    }

    mutating func setArea(_ area: Int?, ofWindow number: Int, of bundleID: String) {
        workspaces.setArea(area, ofSlot: number, of: bundleID)
        guard area != nil, let slot = workspaces.slots(for: bundleID).first(where: { $0.number == number }), let window = slot.window else { return }
        takeArea(window, in: slot.tab)
    }

    mutating func setArea(_ area: Int?, ofTitleRule text: String, for bundleID: String) {
        workspaces.setArea(area, ofTitleRule: text, for: bundleID)
        guard area != nil, let tab = workspaces.titleRules.first(where: { $0.bundleID == bundleID && $0.contains == text })?.tab,
              let window = records.values.filter({ $0.areaTitle == text && $0.info.bundleID == bundleID && workspaces.windows[$0.info.id] == tab }).map(\.info.id).max()
        else { return }
        takeArea(window, in: tab)
    }

    mutating func addWindowRule(_ bundleID: String, to tab: TabID, number: Int) {
        guard let new = workspaces.addSlot(of: bundleID, to: tab, number: number) else { return }
        let free = records.values.filter { $0.info.bundleID == bundleID && rule(of: $0.info.id) == .all(bundleID) }.map(\.info.id)
        guard let window = free.min() else { return }
        workspaces.fillSlots(of: bundleID, [new: window])
        assignWindow(window, to: tab)
    }

    mutating func addWindowRule(_ bundleID: String, to tab: TabID) {
        let free = records.values.filter { record in
            record.info.bundleID == bundleID && rule(of: record.info.id) == .all(bundleID)
        }.map(\.info.id)
        if let window = workspaces.recent.first(where: free.contains) ?? free.min() {
            assignWindow(window, to: tab)
        } else {
            _ = workspaces.addSlot(of: bundleID, to: tab)
        }
    }

    mutating func removeRule(_ rule: AppRule) {
        changingRules(of: rule.bundleID) {
            switch rule {
            case .all(let bundleID):
                $0.workspaces.setAppRule(bundleID, tab: nil)
                $0.workspaces.setFloats(rule, false)
            case .window(let bundleID, let number): $0.workspaces.removeSlot(number, of: bundleID)
            case .title(let bundleID, let text):
                if let old = $0.workspaces.titleRules.first(where: { $0.bundleID == bundleID && $0.contains == text }) {
                    $0.workspaces.removeTitleRule(old)
                }
            }
            $0.workspaces.forgetFloatPlaces(of: rule)
        }
    }

    public func isFloating(_ id: WindowID) -> Bool {
        guard let record = records[id], let tab = workspaces.windows[id], workspaces.layout(of: tab).kind != .free else { return false }
        return !record.info.isResizable || workspaces.layout(of: tab).floating.contains(id)
    }

    public func canFloat(_ id: WindowID) -> Bool {
        guard let record = records[id], let tab = workspaces.windows[id] else { return false }
        return record.info.isResizable && workspaces.layout(of: tab).kind != .free
    }

    mutating func setFloating(_ id: WindowID, _ value: Bool, replacing: Bool = false) {
        guard let tab = workspaces.windows[id], records[id] != nil, !workspaces.isOther(tab) else { return }
        if value, let place = rememberedFloatPlace(of: id) { records[id]!.floatFrame = place }
        let areas = areas(in: tab)
        let isPresent = records[id]?.isPresent == true
        let current = workspaces.layout(of: tab)
        let recentSlot = workspaces.recent.lazy.compactMap { current.slot(of: $0) }.first
        editLayout(of: tab) { layout in
            if layout.maximized == id { layout.maximized = nil }
            layout.noLongerCrowdedOut([id])
            if value { layout.floating.insert(id) } else { layout.floating.remove(id) }
            if !value, replacing, isPresent { layout.tile(id, over: recentSlot, areas: areas) }
        }
        if value { justFloated.insert(id) } else { justFloated.remove(id) }
    }

    private func rememberedFloatPlace(of id: WindowID) -> CGRect? {
        guard let tab = workspaces.windows[id], alwaysFloats(id), let rule = rule(of: id),
              var place = workspaces.floatPlace(rule, in: tab, setup: setup).map({ Fit.clearOfStrip($0, displays) }) else { return nil }
        let others = workspaces.windows(in: tab).filter { $0 != id && records[$0]?.tile == nil }.compactMap { records[$0]?.home }
        for _ in 0..<10 where others.contains(where: { Fit.close($0, place) }) { place = place.offsetBy(dx: 24, dy: 24) }
        return place
    }

    private func rememberFloatPlace(of id: WindowID, in workspaces: inout Workspaces) {
        guard let record = records[id], record.tile == nil, let tab = workspaces.windows[id], !workspaces.isOther(tab),
              workspaces.layout(of: tab).kind != .free, alwaysFloats(id), let rule = rule(of: id) else { return }
        workspaces.rememberFloatPlace(record.home, rule, in: tab, setup: setup)
    }

    private mutating func settle(_ id: WindowID, in tab: TabID) {
        guard records[id]!.settledTab != tab else { return }
        records[id]!.settledTab = tab
        guard alwaysFloats(id), !workspaces.isOther(tab) else { return }
        setFloating(id, true)
        guard workspaces.layout(of: tab).kind != .free, records[id]!.tile == nil, let place = records[id]!.floatFrame,
              records[id]!.home != place else { return }
        records[id]!.home = place
        records[id]!.invalidate()
    }

    mutating func changeSettings(_ change: (inout Preferences) -> Void) {
        change(&workspaces.settings)
    }

    mutating func applyDefaultsToEveryTab() {
        for tab in workspaces.allTabs where !workspaces.isOther(tab) {
            if workspaces.layout(of: tab).kind != workspaces.settings.defaultLayout { setLayout(workspaces.settings.defaultLayout, of: tab) }
            setGap(workspaces.settings.defaultGap, of: tab)
        }
    }

    mutating func assignApp(_ bundleID: String, to tab: TabID?) {
        workspaces.setAppRule(bundleID, tab: tab)
        guard let tab, workspaces.appRules[bundleID] == tab else { return }
        for record in records.values.sorted(by: { $0.info.id < $1.info.id }) where record.info.bundleID == bundleID {
            let own = workspaces.titleRule(for: bundleID, title: record.info.title)?.tab ?? workspaces.slot(of: record.info.id)?.slot.tab
            if let own, own != tab { continue }
            assignNow(record.info.id, to: tab)
        }
    }

    mutating func assignWindow(_ id: WindowID, to tab: TabID, number: Int? = nil) {
        guard let record = records[id], workspaces.tab(tab) != nil, !workspaces.isOther(tab) else { return }
        changingRules(of: record.info.bundleID) {
            if let number {
                $0.workspaces.giveSlot(number, of: record.info.bundleID, to: id, in: tab)
            } else {
                $0.workspaces.setSlot(id, of: record.info.bundleID, to: tab)
            }
        }
        assignNow(id, to: tab)
    }

    public enum Pick: Equatable { case moved, launch, openWindow }

    public mutating func pick(_ bundleID: String, now: TimeInterval) -> Pick {
        guard let display = workspaces.focusedStrip?.display, let tab = workspaces.currentTab(on: display) else { return .launch }
        if !workspaces.isAssigned(bundleID) {
            let last = lastUsed(bundleID)
            assignApp(bundleID, to: tab)
            if let last {
                workspaces.touch(last)
                return .moved
            }
        } else if lastUsed(bundleID) != nil {
            expected[bundleID] = (tab, now + 15)
            return .openWindow
        }
        expected[bundleID] = (tab, now + 15)
        return .launch
    }

    public mutating func bringLastUsed(_ bundleID: String) -> Bool {
        expected[bundleID] = nil
        guard let id = lastUsed(bundleID), let display = workspaces.focusedStrip?.display,
              let tab = workspaces.currentTab(on: display) else { return false }
        moveByHand(id, to: tab)
        workspaces.touch(id)
        return true
    }

    public func isExpecting(_ bundleID: String) -> Bool { expected[bundleID] != nil }

    public func lastUsed(_ bundleID: String, in tab: TabID? = nil) -> WindowID? {
        let candidates = records.values.filter {
            $0.info.bundleID == bundleID && !$0.info.isDialog && !$0.info.isMinimized && (tab == nil || workspaces.windows[$0.info.id] == tab)
        }.map(\.info.id)
        return workspaces.recent.first(where: candidates.contains) ?? candidates.min()
    }

    public mutating func leaveEmptyOthers() -> Bool {
        var left = false
        for strip in workspaces.strips where workspaces.isOther(strip.activeID) && workspaces.windows(in: strip.activeID).isEmpty
            && !remembered.values.contains(where: { $0.tab == strip.activeID }) {
            workspaces.leaveOther(on: strip.display)
            left = true
        }
        return left
    }

    public func apps(in tab: TabID) -> [String] {
        let layout = workspaces.layout(of: tab)
        let columns = layout.kind.columns(for: layout.slots.count)
        let placed = layout.kind == .free ? [] : columns.joined().flatMap { layout.slots[$0] }.filter { workspaces.windows[$0] == tab }
        let loose = workspaces.windows(in: tab).filter { !placed.contains($0) }
            .sorted { (workspaces.joinOrder($0), $0) < (workspaces.joinOrder($1), $1) }
        var apps: [String] = []
        for id in placed + loose {
            if let app = records[id]?.info.bundleID, !apps.contains(app) { apps.append(app) }
        }
        return apps
    }

    mutating func setLayout(_ kind: LayoutKind, of tab: TabID) {
        guard !workspaces.isOther(tab) else { return }
        if kind == .free {
            for id in workspaces.windows(in: tab) {
                records[id]?.tile = nil
                records[id]?.floatFrame = nil
            }
        }
        let areas = areas(in: tab)
        editLayout(of: tab) { $0.setKind(kind, areas: areas) }
    }

    mutating func setGap(_ gap: CGFloat, of tab: TabID) { editLayout(of: tab) { $0.gap = max(gap, 0) } }

    mutating func setTilesNewWindows(_ value: Bool, of tab: TabID) { editLayout(of: tab) { $0.tilesNewWindows = value } }

    mutating func evenOut(_ tab: TabID) {
        for id in workspaces.windows(in: tab) { records[id]?.minimum = .zero }
        let setup = setup
        editLayout(of: tab) { $0.evenOut(setup: setup) }
    }

    private var focusedInView: (id: WindowID, tab: TabID)? {
        guard let id = focused, let tab = workspaces.windows[id], workspaces.isVisible(id), !workspaces.isOther(tab) else { return nil }
        return (id, tab)
    }

    public var focusedWindow: WindowID? { focusedInView?.id }

    public func isMaximized(_ id: WindowID) -> Bool { workspaces.windows[id].map { workspaces.layout(of: $0).maximized == id } ?? false }

    mutating func setMaximized(_ id: WindowID, _ value: Bool) -> Bool {
        guard let tab = workspaces.windows[id], !workspaces.isOther(tab), records[id]?.info.isResizable == true else { return false }
        if value || isMaximized(id) {
            editLayout(of: tab) {
                $0.maximized = value ? id : nil
                $0.fillsScreen = nil
            }
        }
        return true
    }

    public func isFilling(_ id: WindowID) -> Bool { workspaces.windows[id].map { workspaces.layout(of: $0).filled == id } ?? false }

    public func canFill(_ id: WindowID) -> Bool {
        guard let record = records[id], let tab = workspaces.windows[id] else { return false }
        return record.isPresent && record.info.isResizable && !workspaces.isOther(tab)
    }

    mutating func setFilling(_ id: WindowID, _ value: Bool) -> Bool {
        guard value || isFilling(id) else { return records[id] != nil }
        guard setMaximized(id, value), let tab = workspaces.windows[id] else { return false }
        if value { editLayout(of: tab) { $0.fillsScreen = true } }
        return true
    }

    public var filledDisplays: Set<DisplayID> {
        Set(workspaces.strips.filter { strip in
            guard !workspaces.desktops.contains(strip.display), let id = workspaces.layout(of: strip.activeID).filled else { return false }
            return records[id]?.isPresent == true
        }.map(\.display))
    }

    public var fullScreenWindows: Set<WindowID> { Set(records.values.filter(\.info.isFullScreen).map(\.info.id)) }

    public func displays(showing frames: [WindowID: CGRect]) -> Set<DisplayID> {
        Set(frames.values.compactMap { Fit.display(for: $0, displays)?.id })
    }

    public func sizes(of tab: TabID) -> (columns: [CGFloat], rows: [[CGFloat]])? { sizes(of: tab, windows: areaCount(in: tab)) }

    func sizes(of tab: TabID, windows count: Int) -> (columns: [CGFloat], rows: [[CGFloat]])? {
        guard count > 0 else { return nil }
        let shares = workspaces.layout(of: tab).currentShares(setup, count)
        return (shares.columns, shares.rows)
    }

    private func areaCount(in tab: TabID) -> Int {
        let kind = workspaces.layout(of: tab).kind
        return kind != .even ? kind.capacity : workspaces.layout(of: tab).slots.filter { $0.contains { records[$0]?.isPresent == true } }.count
    }

    mutating func setShares(_ sizes: [CGFloat], column: Int?, of tab: TabID) throws {
        let count = areaCount(in: tab)
        let layout = workspaces.layout(of: tab)
        guard layout.kind != .free else { throw ActionError.refused("That tab has no tiled windows.") }
        guard sizes.allSatisfy({ $0.isFinite && $0 > 0 }) else { throw ActionError.refused("Every size must be more than 0.") }
        let setup = setup
        let total = sizes.reduce(0, +)
        let portions = sizes.map { $0 / total }
        var shares = layout.currentShares(setup, count)
        let expected = column.map { shares.rows.indices.contains($0) ? shares.rows[$0].count : 0 } ?? shares.columns.count
        guard count > 0, sizes.count == expected else { throw Self.wrongShares(shares, count, column) }
        if let column { shares.rows[column] = portions } else { shares.columns = portions }
        editLayout(of: tab) { $0.setShares(shares, setup, count) }
    }

    private static func wrongShares(_ now: Shares, _ count: Int, _ column: Int?) -> ActionError {
        guard count > 0 else { return .refused("That tab has no tiled windows.") }
        guard let column else { return .refused("Give one width for each column. That tab has \(now.columns.count).") }
        guard now.rows.indices.contains(column) else { return .refused("That tab has \(now.columns.count) columns.") }
        return .refused("That column has \(now.rows[column].count) rows, so give that many heights.")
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

    mutating func focusNeighbor(on side: Side) {
        guard let target = neighbor(on: side), let tab = workspaces.windows[target] else { return }
        if workspaces.layout(of: tab).maximized != nil { editLayout(of: tab) { $0.maximized = nil } }
        workspaces.touch(target)
    }

    mutating func swapNeighbor(on side: Side) {
        guard let (id, tab) = focusedInView, let tile = records[id]?.tile else { return }
        let layout = workspaces.layout(of: tab)
        guard layout.maximized == nil, layout.slot(of: id) != nil else { return }
        if layout.kind.keepsAreas, let preview = preview(of: tab), let own = preview.tile(of: id), let empty = preview.emptyArea(from: own, on: side) {
            return editByHand(tab) { $0.move(id, toEmpty: empty.area - 1) }
        }
        let tiles = frontFrames(in: tab, except: id).filter { layout.slot(of: $0.key) != nil }
        if let other = TabLayout.neighbor(of: tile, on: side, among: tiles) { editByHand(tab) { $0.swap(id, other) } }
    }

    mutating func resend(_ id: WindowID) {
        records[id]!.placement = .unknown
        records[id]!.version += 1
        records[id]!.isSizeUnsure = true
    }

    mutating func dock(_ id: WindowID, in tab: TabID, at slot: Int) {
        if records[id]!.tile == nil { records[id]!.floatFrame = records[id]!.home }
        if workspaces.windows[id] != tab { moveByHand(id, to: tab) }
        records[id]!.settledTab = tab
        editByHand(tab) { $0.dock(id, at: slot) }
        resend(id)
    }

    private func layoutFrames(of tab: TabID) -> [WindowID: CGRect] { frames(of: workspaces.layout(of: tab), in: tab) }

    func frames(of layout: TabLayout, in tab: TabID) -> [WindowID: CGRect] {
        guard let area = area(of: tab)?.usable else { return [:] }
        return layout.frames(in: area, setup: setup, present: { records[$0]?.isPresent == true },
                                                 minimum: { records[$0]?.minimum ?? .zero })
    }

    func areas(of layout: TabLayout, in tab: TabID) -> [(windows: [WindowID], frame: CGRect)] {
        guard let area = area(of: tab)?.usable else { return [] }
        return layout.areas(in: area, setup: setup, present: { records[$0]?.isPresent == true }, minimum: { records[$0]?.minimum ?? .zero })
    }

    mutating func layOut(_ tab: TabID) {
        guard let area = area(of: tab)?.usable else { return }
        let ids = workspaces.windows(in: tab)
        let isOther = workspaces.isOther(tab)
        for id in ids where records[id] != nil { settle(id, in: tab) }
        var layout = workspaces.layout(of: tab)
        let belonging = Set(ids).union(remembered.filter { $0.value.tab == tab }.keys)
        let known = layout.slots.joined()
        let tiled = ids.filter { records[$0]?.isPresent == true && records[$0]?.info.isResizable == true
            && !layout.floating.contains($0) }
            .sorted { (records[$0]!.home.minX, $0) < (records[$1]!.home.minX, $1) }
        if layout.kind != .free && tiled.contains(where: { !known.contains($0) && layout.seats[$0] == nil }) { layout.maximized = nil }
        let capacity = layout.kind.capacity
        layout.sync(present: tiled, pending: Set(remembered.keys), belongs: belonging.contains, areas: areas(in: tab),
                    awaited: { Set(rulesWaitingForAWindow(in: tab).compactMap { $0.floats ? nil : $0.area }.map { min($0, capacity) }) })
        layout.floating.formIntersection(belonging)
        justFloated.formUnion(layout.floating.subtracting(workspaces.layout(of: tab).floating))
        if let id = layout.maximized, !belonging.contains(id) || records[id]?.isPresent == false { layout.maximized = nil }
        if layout != workspaces.layout(of: tab) { workspaces.setLayout(layout, of: tab) }

        var frames = layoutFrames(of: tab)
        if let id = layout.maximized { frames[id] = area }
        if let id = layout.filled, let display = self.area(of: tab) { frames[id] = display.usableWithoutStrip(StripLayout.compactHeight) }
        for id in ids {
            guard var record = records[id], record.isPresent else { continue }
            if let frame = frames[id] {
                if record.tile == nil && record.hasLivedFree { record.floatFrame = record.home }
                if record.tile != frame {
                    record.tile = frame
                    record.insistedSize = nil
                    if dragged?.id != id && record.home != frame {
                        record.home = frame
                        record.invalidate()
                    }
                }
            } else if record.tile != nil {
                record.tile = nil
                let size = CGSize(width: (area.width * 0.6).rounded(), height: (area.height * 0.7).rounded())
                let centered = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
                record.home = Fit.clearOfStrip(settled(record.floatFrame ?? (isOther ? record.original : centered), in: tab), displays)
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
        guard let record = records[info.id], !record.info.isDialog, !record.placedByHand, let title = info.title,
              now - record.adoptedAt < Self.titleGracePeriod,
              let rule = workspaces.titleRule(for: info.bundleID, title: title), record.areaTitle != rule.contains || workspaces.windows[info.id] != rule.tab
        else { return Outcome() }
        records[info.id]!.areaTitle = rule.contains
        guard workspaces.windows[info.id] != rule.tab else {
            guard rule.area != nil else { return Outcome() }
            workspaces.freeSlot(of: info.id)
            takeArea(info.id, in: rule.tab)
            return Outcome(needsPlan: true)
        }
        workspaces.freeSlot(of: info.id)
        workspaces.assign(info.id, to: rule.tab)
        if workspaces.staysPut(info.bundleID, in: rule.tab) || isOpeningQuietly(info.pid, now: now) {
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
            workspaces.remember(fingerprint(of: records[id]!), for: id)
            rememberFloatPlace(of: id, in: &workspaces)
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
        if leaveEmptyOthers() { outcome = Outcome(needsPlan: true, refocus: true) }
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

    public mutating func focusChanged(to id: WindowID, previousIsGone: Bool, byDesktopClick: Bool = false, now: TimeInterval) -> Outcome {
        guard let record = records[id], let tab = workspaces.windows[id], !byDesktopClick else { return Outcome() }
        if workspaces.isVisible(id) {
            focused = id
            focusLostAt = nil
            workspaces.touch(id)
            return Outcome()
        }
        let isEcho = issuedFocus[id].map { now - $0 < Self.echoPeriod } ?? false
        if record.isFinder && isEcho && !workspaces.desktops.isEmpty { return Outcome() }
        let isFallback = previousIsGone || focusLostAt.map { now - $0 < Self.echoPeriod } ?? false
        if isEcho || isFallback || record.info.isMinimized {
            return Outcome(refocus: refocuses.allow(0, now: now))
        }
        focused = id
        workspaces.select(tab)
        workspaces.touch(id)
        return Outcome(needsPlan: true, refocus: true)
    }

    public mutating func userActed() {
        isStarting = false
        corrections.reset()
        refocuses.reset()
        focusLostAt = nil
    }

    mutating func moveByHand(_ id: WindowID, to tab: TabID) {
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
                record.isSizeUnsure = true
            }
            record.placement = .unknown
            record.version += 1
            records[id] = record
        }
        userActed()
    }

    public mutating func plan(focusing: Bool, now: TimeInterval) -> Plan {
        workspaces.dropVisitors()
        keepDialogsWithTheirWindows()
        let focusing = leaveEmptyOthers() || focusing
        workspaces.allTabs.forEach { layOut($0) }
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
                                            origin: record.parkingOrigin(bounds), size: nil))
            }
        }
        let display = workspaces.focusedStrip?.display
        let reachable = records.keys.filter {
            records[$0]!.canFocus && workspaces.isVisible($0) && workspaces.display(of: $0) == display
        }
        if focusing, let target = focusTarget(among: Set(reachable)) {
            plan.focus = target
            focused = target
            issuedFocus[target] = now
        } else if focusing {
            focused = nil
            if let display, workspaces.desktops.contains(display) {
                plan.focusesDesktop = true
                for record in records.values where record.isFinder { issuedFocus[record.info.id] = now }
            }
        }
        plan.raises = floatersToRaise(focusing: plan.focus)
        if let target = plan.focus, records[target]?.info.isFullScreen == true { plan.raises = [] }
        return plan
    }

    private func focusTarget(among reachable: Set<WindowID>) -> WindowID? {
        guard let latest = workspaces.recent.first(where: reachable.contains) ?? reachable.min() else { return nil }
        let wasChosen = workspaces.recent.first == latest
        guard !wasChosen, isFloating(latest), let tab = workspaces.windows[latest], !shownTabs.contains(tab) else { return latest }
        let fullScreen = reachable.filter { workspaces.windows[$0] == tab && records[$0]?.info.isFullScreen == true }
        return workspaces.recent.first(where: fullScreen.contains) ?? fullScreen.min() ?? latest
    }

    private mutating func floatersToRaise(focusing target: WindowID?) -> [WindowID] {
        let visible = Set(workspaces.strips.filter { !workspaces.desktops.contains($0.display) }.map(\.activeID))
        let entered = visible.subtracting(shownTabs)
        let floated = justFloated
        shownTabs = visible
        justFloated = []
        let targetApp = target.flatMap { records[$0]?.info.pid }
        let neverUsed = records.keys.filter { !workspaces.recent.contains($0) }.sorted()
        return (neverUsed + workspaces.recent.reversed()).filter { id in
            guard let record = records[id], record.isPresent, record.tile == nil, id != target, workspaces.isVisible(id),
                  let tab = visible.first(where: { workspaces.windows[id] == $0 }), !workspaces.isOther(tab) else { return false }
            if floated.contains(id) { return true }
            let layout = workspaces.layout(of: tab)
            return entered.contains(tab) && record.info.pid != targetApp
                && layout.kind != .free && layout.maximized == nil
        }
    }

    mutating func bringToFront(_ id: WindowID) {
        guard records[id] != nil, let tab = workspaces.windows[id] else { return }
        workspaces.select(tab)
        workspaces.touch(id)
    }

    @discardableResult
    public mutating func confirm(_ order: MoveOrder, landed: CGRect?, asShown: Bool) -> Bool {
        guard var record = records[order.window], record.version == order.version else { return false }
        record.placement = asShown ? .shown : .parked
        var learned = false
        if asShown, let asked = order.size {
            record.isSizeUnsure = false
            record.info.frame = landed ?? CGRect(origin: order.origin, size: asked)
            if let landed, !Parking.isParked(landed, displays: bounds) {
                record.home = landed
                if record.tile != nil { learned = record.learnMinimum(from: landed.size, asked: asked) }
                if record.startsOffItsTile(landed), dragged?.id != order.window {
                    record.keepTopInPlace(at: landed.size)
                    learned = true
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
            return MoveOrder(window: $0.info.id, version: $0.version, origin: frame.origin, size: $0.info.isDialog ? nil : frame.size)
        }
    }

    public func journal(ofUnrestored ids: Set<WindowID>) -> Journal {
        let failed = records.values.filter { ids.contains($0.info.id) }.map {
            Journal.Entry(pid: $0.info.pid, windowID: $0.info.id, origin: $0.original.origin, size: $0.original.size)
        }
        return Journal(entries: (failed + recovered.values).sorted { $0.windowID < $1.windowID })
    }
}

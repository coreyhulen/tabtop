// SPDX-License-Identifier: MIT

import AppKit
import TileCore

extension NSImage {
    var averageColor: NSColor? {
        var pixel = [UInt8](repeating: 0, count: 4)
        let isDrawn = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let image = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard isDrawn, pixel[3] > 0 else { return nil }
        let alpha = CGFloat(pixel[3])
        return NSColor(srgbRed: CGFloat(pixel[0]) / alpha, green: CGFloat(pixel[1]) / alpha, blue: CGFloat(pixel[2]) / alpha, alpha: 1)
    }
}

final class LayoutEditorModel: ObservableObject {
    enum Item: Equatable { case window(WindowID), rule(AppRule) }

    struct Drag: Equatable {
        let item: Item
        var point: CGPoint
        var target: Target?
        var window: WindowID? { if case .window(let window) = item { return window } else { return nil } }
        var rule: AppRule? { if case .rule(let rule) = item { return rule } else { return nil } }
    }

    enum Target: Equatable { case place(LayoutDraft.Drop), shelf }
    enum Spot: Equatable { case area(Int), column, floating }

    struct Rule: Identifiable {
        let rule: AppRule
        let app: String
        let kind: String
        let label: String
        let switches: Bool
        let opensAfterRestart: Bool
        let floats: Bool
        let area: Int?
        var id: AppRule { rule }
        var takesArea: Bool { if case .all = rule { return false } else { return true } }
    }

    @Published private(set) var draft: LayoutDraft
    @Published private(set) var preview: LayoutPreview
    @Published private(set) var titles: [WindowID: String] = [:]
    @Published private(set) var selected: WindowID?
    @Published private(set) var drag: Drag?
    @Published private(set) var status = ""
    @Published var pinning: WindowID?
    @Published private(set) var movingBorder: LayoutPreview.Border.ID?
    @Published private(set) var canUndo = false
    @Published private(set) var typedName: String?
    @Published var apps: [MenuApp] = []
    @Published var installed: [MenuApp] = []

    static let largest = CGSize(width: 470, height: 270)
    static let shelfGap: CGFloat = 12

    let tab: TabID
    private(set) var desk: Desk
    private var base: Desk
    private var tabName: (Desk) -> String
    var look: (String) -> (name: String, icon: NSImage?)
    var displayName: (DisplayID) -> String = { _ in "Display" }
    var tabTitle: (Tab) -> String = { $0.name }
    var readTitles: ([WindowID]) -> Void = { _ in }
    var pickIcon: (String?, @escaping (String) -> Void) -> Void = { _, _ in }
    var announce: (String) -> Void = { _ in }
    var onSave: (LayoutDraft) -> Void = { _ in }
    var onUndo: () -> Void = {}
    var onLeave: () -> Void = {}
    private var history = LayoutHistory()
    private var openSteps = 0
    private var ignoresDrag = false
    private var tints: [String: NSColor] = [:]
    private var askedFor: Set<WindowID> = []
    private var exactTitles: [WindowID: String] = [:]

    init?(tab: TabID, desk: Desk, look: @escaping (String) -> (name: String, icon: NSImage?), tabName: @escaping (Desk) -> String = { _ in "" }) {
        let draft = LayoutDraft(tab: tab)
        let next = draft.applied(to: desk).desk
        guard let preview = next.preview(of: tab) else { return nil }
        self.tab = tab
        self.draft = draft
        self.preview = preview
        self.look = look
        self.tabName = tabName
        base = desk
        self.desk = next
        selected = preview.tiles.first?.front
    }

    var tabNow: Tab { desk.workspaces.tab(tab)! }
    var windows: [WindowID] { desk.workspaces.windows(in: tab).filter { desk.records[$0] != nil && !desk.isDialog($0) } }

    @discardableResult
    func update(to new: Desk) -> Bool {
        guard new.preview(of: tab) != nil else { return false }
        base = new
        refreshUndo()
        refresh()
        return true
    }

    func record(from before: Desk) {
        history.record(from: before, to: base)
        refreshUndo()
    }

    func undone(on desk: Desk) throws -> Desk { try history.undo(on: desk) }

    private func refreshUndo() {
        let new = history.canUndo(on: base)
        if canUndo != new { canUndo = new }
    }

    func undo() {
        if typedName != nil { return typedName = nil }
        guard canUndo else { return }
        onUndo()
        say("Undone. \(summary)")
    }

    private func refresh() {
        let next = draft.applied(to: base).desk
        guard let shown = next.preview(of: tab) else { return }
        desk = next
        if shown != preview { preview = shown }
        if selected.map({ !choices.contains($0) }) ?? true { selected = choices.first }
        if let window = drag?.window, !choices.contains(window) { drag = nil }
        if let dragged = drag?.rule, rule(dragged).map(canMove) != true { drag = nil }
        if let pinning, !windows.contains(pinning) { self.pinning = nil }
        askForTitles()
    }

    func askForTitles() {
        let new = windows.filter { !askedFor.contains($0) }
        guard !new.isEmpty else { return }
        askedFor.formUnion(new)
        readTitles(new)
    }

    func setTitle(_ title: String?, of window: WindowID) {
        exactTitles[window] = title
        if let title, !title.isEmpty, title != appName(window) { titles[window] = title }
    }

    private func preview(_ edit: (inout LayoutDraft) -> Void) {
        edit(&draft)
        refresh()
    }

    private func change(_ edit: (inout LayoutDraft) -> Void) {
        asOneStep { preview(edit) }
    }

    private func asOneStep(_ edits: () -> Void) {
        openSteps += 1
        edits()
        openSteps -= 1
        if openSteps == 0 { save() }
    }

    private func save() {
        let finished = draft
        draft = finished.next
        if !finished.applied(to: base).actions.isEmpty { onSave(finished) }
        refresh()
    }

    private func say(_ text: String) {
        status = text
        announce(text)
    }

    var name: String {
        get { tabNow.hasOwnName ? tabNow.name : "" }
        set { change { $0.name = newValue } }
    }

    func typeName(_ text: String) { if text != typedName ?? name { typedName = text } }

    func saveName() {
        guard let typed = typedName else { return }
        typedName = nil
        name = typed
    }

    var automaticName: String { tabName(desk) }
    func setIcon(_ icon: String?) { change { $0.icon = .some(icon) } }
    func chooseIcon() { pickIcon(tabNow.icon) { [weak self] in self?.setIcon($0) } }
    var gap: CGFloat {
        get { preview.gap }
        set { change { $0.gap = newValue } }
    }

    var gapChoices: [CGFloat] { TabLayout.gaps.contains(preview.gap) ? TabLayout.gaps : (TabLayout.gaps + [preview.gap]).sorted() }

    var tilesNewWindows: Bool {
        get { preview.tilesNewWindows }
        set { change { $0.tilesNewWindows = newValue } }
    }

    private var pinned: Set<WindowID> {
        let withArea = Set(rules.filter { $0.area != nil }.map(\.rule))
        return Set(windows.filter { pin(of: $0).map(withArea.contains) ?? false })
    }

    func choose(_ kind: LayoutKind) {
        let shown = preview
        change { $0.choose(kind, from: shown, keeping: pinned) }
        say("\(kind.title). \(summary)")
    }

    func step(_ side: Side) {
        let all = LayoutKind.allCases
        let index = all.firstIndex(of: preview.kind)! + [.left: -1, .right: 1, .up: -LayoutChoices.perRow, .down: LayoutChoices.perRow][side]!
        if all.indices.contains(index) { choose(all[index]) }
    }

    var displays: [DisplayID] { desk.displays.map(\.id) }
    var display: DisplayID {
        get { desk.workspaces.strip(holding: tab)?.display ?? "" }
        set { change { $0.display = newValue } }
    }

    func cancel() {
        guard drag != nil || movingBorder != nil else { return onLeave() }
        if movingBorder != nil { draft = draft.next }
        drag = nil
        movingBorder = nil
        ignoresDrag = true
        refresh()
    }

    var summary: String {
        if !preview.isTiled { return "Windows stay where you put them." }
        if let window = desk.workspaces.layout(of: tab).filled { return "\(label(window)) fills the screen." }
        if let window = preview.maximized, desk.workspaces.windows[window] == tab { return "\(label(window)) is maximized. Changing the layout puts it back." }
        let percents = preview.columns.map { "\(Int(($0 * 100).rounded()))%" }.joined(separator: " / ")
        switch preview.tiles.count {
        case 0 where preview.kind == .even: return "No windows are tiled here."
        case 1 where preview.kind == .even: return "One window fills the tab."
        default: return preview.kind == .rows ? preview.heights(in: 0).map { "\(Int(($0 * 100).rounded()))%" }.joined(separator: " / ") : percents
        }
    }

    func appName(_ window: WindowID) -> String { desk.records[window].map { look($0.info.bundleID).name } ?? "Window" }
    func icon(_ window: WindowID) -> NSImage? { desk.records[window].flatMap { look($0.info.bundleID).icon } }

    func tint(_ window: WindowID) -> NSColor {
        guard let app = desk.records[window]?.info.bundleID, let icon = icon(window) else { return .gray }
        if let known = tints[app] { return known }
        let tint = icon.averageColor ?? .gray
        tints[app] = tint
        return tint
    }

    func title(_ window: WindowID) -> String { titles[window] ?? appName(window) }
    func label(_ window: WindowID) -> String { titles[window].map { "\(appName(window)), \($0)" } ?? appName(window) }

    var scale: CGFloat { min(Self.largest.width / preview.area.width, Self.largest.height / preview.area.height) }
    var canvas: CGSize { CGSize(width: (preview.area.width * scale).rounded(), height: (preview.area.height * scale).rounded()) }

    func onCanvas(_ frame: CGRect) -> CGRect {
        CGRect(x: (frame.minX - preview.area.minX) * scale, y: (frame.minY - preview.area.minY) * scale, width: frame.width * scale, height: frame.height * scale)
    }

    func onScreen(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x / scale + preview.area.minX, y: point.y / scale + preview.area.minY) }

    var looseFrames: [(window: WindowID, frame: CGRect)] {
        preview.isTiled ? [] : backToFront(preview.floating).compactMap { id in desk.records[id].map { (id, onCanvas($0.home)) } }
    }

    private func backToFront(_ windows: [WindowID]) -> [WindowID] {
        let recent = desk.workspaces.recent.filter(windows.contains)
        return windows.filter { !recent.contains($0) } + recent.reversed()
    }

    func backToFront(_ tile: LayoutPreview.Tile) -> [WindowID] { tile.windows.filter { $0 != tile.front } + [tile.front] }

    var choices: [WindowID] { preview.isTiled ? preview.places.flatMap { $0 } + preview.floating : preview.floating }
    func canMove(_ window: WindowID) -> Bool { desk.canFloat(window) && !preview.away.contains(window) }
    func isFloating(_ window: WindowID) -> Bool { preview.isTiled && preview.floating.contains(window) }
    func select(_ window: WindowID) { if choices.contains(window) { selected = window } }

    func canMove(_ rule: Rule) -> Bool { preview.isTiled && rule.takesArea && !windows.contains { pin(of: $0) == rule.rule } }

    private func target(at point: CGPoint, canFloat: Bool, drop: (CGPoint) -> LayoutDraft.Drop?) -> Target? {
        let isOnShelf = point.x > canvas.width + Self.shelfGap / 2
        if isOnShelf { return canFloat ? .shelf : nil }
        guard CGRect(origin: .zero, size: canvas).insetBy(dx: -20, dy: -20).contains(point) else { return nil }
        return drop(onScreen(point)).map(Target.place)
    }

    func drag(_ window: WindowID, to point: CGPoint) {
        guard canMove(window), !ignoresDrag else { return }
        if selected != window { selected = window }
        let target = target(at: point, canFloat: !isFloating(window)) { LayoutDraft.drop(window, at: $0, in: preview) }
        let new = Drag(item: .window(window), point: point, target: target)
        if drag != new { drag = new }
    }

    func drag(_ rule: Rule, to point: CGPoint) {
        guard canMove(rule), !ignoresDrag else { return }
        let target = target(at: point, canFloat: preview.area(waitingFor: rule.rule) != nil) { LayoutDraft.drop(rule.rule, at: $0, in: preview) }
        let new = Drag(item: .rule(rule.rule), point: point, target: target)
        if drag != new { drag = new }
    }

    func endDrag(at point: CGPoint) {
        ignoresDrag = false
        guard let item = drag?.item else { return }
        switch item {
        case .window(let window):
            drag(window, to: point)
            let target = drag?.target
            drag = nil
            if let target { put(window, target) }
        case .rule(let dragged):
            guard let rule = self.rule(dragged) else { return drag = nil }
            drag(rule, to: point)
            let target = drag?.target
            drag = nil
            if let target { put(rule, target) }
        }
    }

    func put(_ rule: Rule, _ target: Target) {
        guard canMove(rule) else { return }
        switch target {
        case .shelf:
            setFloats(rule.rule, true)
            say("\(rule.app) floats when it opens.")
        case .place(.replace(let slot)), .place(.insert(let slot)): reserve(slot + 1, for: rule)
        case .place: return
        }
    }

    private func reserve(_ area: Int, for rule: Rule) {
        let shown = preview
        guard shown.kind.keepsAreas || !shown.tiles.isEmpty else { return reserveColumn(area, for: rule) }
        let old = shown.area(waitingFor: rule.rule)
        let isTaken = shown.kind.keepsAreas && shown.tiles.contains { $0.area == area }
        let other = shown.emptyAreas.first { $0.area == area }?.waiting.flatMap { $0 == rule.rule ? nil : self.rule($0) }
        guard rule.floats || rule.area != area || isTaken || other != nil else { return }
        asOneStep {
            if rule.floats { setFloats(rule.rule, false) }
            if isTaken { change { $0.makeRoom(in: area - 1, movingTo: old.map { $0 - 1 }, from: shown) } }
            if let other { setArea(old, for: other.rule) }
            setArea(area, for: rule.rule)
        }
    }

    private func reserveColumn(_ column: Int, for rule: Rule) {
        var columns = preview.emptyAreas.compactMap(\.waiting)
        var replaced: AppRule?
        var area = column
        if let old = columns.firstIndex(of: rule.rule) {
            let place = min(column, columns.count) - 1
            if old != place { area = place + 1 }
            columns.swapAt(old, place)
        } else if columns.count < preview.kind.capacity {
            area = min(column, columns.count + 1)
            columns.insert(rule.rule, at: area - 1)
        } else {
            replaced = columns[column - 1]
            columns[column - 1] = rule.rule
        }
        asOneStep {
            if rule.floats { setFloats(rule.rule, false) }
            if let replaced { setArea(nil, for: replaced) }
            for (index, other) in columns.enumerated() where other != rule.rule && self.rule(other)?.area != index + 1 { setArea(index + 1, for: other) }
            setArea(area, for: rule.rule)
        }
    }

    private func addColumn(for rule: AppRule) {
        guard preview.kind == .even, preview.canAddColumn, preview.tiles.isEmpty, let added = self.rule(rule) else { return setArea(preview.kind.capacity, for: rule) }
        guard preview.area(waitingFor: rule) == nil else { return }
        reserveColumn(preview.emptyAreas.count + 1, for: added)
    }

    func chooseArea(_ area: Int?, for rule: Rule) {
        guard let area, canMove(rule), preview.area(waitingFor: rule.rule) != nil else { return setArea(area, for: rule.rule) }
        reserve(area, for: rule)
    }

    func put(_ window: WindowID, _ target: Target) {
        guard canMove(window) else { return }
        let shown = preview
        switch target {
        case .shelf: change { $0.float(window, from: shown) }
        case .place(let drop):
            asOneStep {
                if case .replace(let slot) = drop, let waiting = shown.emptyAreas.first(where: { $0.area == slot + 1 })?.waiting { setArea(area(of: window), for: waiting) }
                change { $0.tile(window, drop, from: shown) }
            }
        }
        selected = window
        say(place(of: window))
    }

    private func nextInsertion(of window: WindowID) -> LayoutDraft.Drop {
        guard preview.kind.keepsAreas else { return .insert(at: preview.tiles.count) }
        let free = preview.emptyAreas.first { $0.waiting == nil } ?? preview.emptyAreas.first
        return .replace((free?.area ?? preview.kind.capacity) - 1)
    }

    func place(of window: WindowID) -> String {
        guard let tile = preview.tile(of: window) else { return preview.away.contains(window) ? "\(appName(window)) is not on the screen." : "\(appName(window)) floats." }
        let stack = tile.windows.count > 1 ? ", in a stack of \(tile.windows.count)" : ""
        return "\(appName(window)) is in area \(tile.area) of \(preview.tiles.count + preview.emptyAreas.count)\(stack)."
    }

    private func tile(_ slot: Int) -> LayoutPreview.Tile { preview.tiles.first { $0.slot == slot }! }

    private func highlight(for rule: AppRule, _ drop: LayoutDraft.Drop) -> (frame: CGRect, word: String)? {
        let isInAnArea = preview.area(waitingFor: rule) != nil
        switch drop {
        case .insert(let slot):
            let width = canvas.width / CGFloat(preview.tiles.count + 1)
            return (CGRect(x: width * CGFloat(slot), y: 0, width: width, height: canvas.height), "Opens here")
        case .replace(let slot):
            if let empty = preview.emptyAreas.first(where: { $0.area == slot + 1 }) {
                let makesRoom = preview.canAddColumn && !isInAnArea
                if makesRoom { return (onCanvas(empty.frame), "Opens here") }
                return (onCanvas(empty.frame), empty.waiting != nil ? isInAnArea ? "Swap" : "Replace" : isInAnArea ? "Move" : "Opens here")
            }
            return (onCanvas(tile(slot).frame), !preview.kind.keepsAreas ? "Opens here" : isInAnArea ? "Swap" : "Replace")
        case .swap, .stack: return nil
        }
    }

    var highlight: (frame: CGRect, word: String)? {
        if let rule = drag?.rule, case .place(let drop)? = drag?.target { return highlight(for: rule, drop) }
        guard let window = drag?.window else { return nil }
        guard case .place(let drop)? = drag?.target else { return nil }
        switch drop {
        case .swap(let other):
            return preview.tile(of: other).map { (onCanvas($0.frame), preview.tile(of: window) == nil ? "Replace" : "Swap") }
        case .replace(let slot) where !preview.tiles.contains { $0.slot == slot }:
            return preview.emptyAreas.first { $0.area == slot + 1 }.map { (onCanvas($0.frame), preview.tile(of: window) == nil ? "Tile" : "Move") }
        case .replace(let slot): return (onCanvas(tile(slot).frame), preview.tile(of: window)?.windows.count == 1 ? "Swap" : "Replace")
        case .stack(let slot): return (onCanvas(tile(slot).frame), "Stack")
        case .insert(let slot):
            guard !preview.tiles.isEmpty else { return (CGRect(origin: .zero, size: canvas), "Tile") }
            var next = LayoutDraft(tab: tab)
            next = draft
            next.tile(window, .insert(at: slot), from: preview)
            guard let result = next.applied(to: base).desk.preview(of: tab), let tile = result.tile(of: window) else { return nil }
            return (onCanvas(tile.frame), "Tile")
        }
    }

    func pick(_ side: Side) {
        guard let selected else { return self.selected = choices.first }
        if let tile = preview.tile(of: selected) {
            let stack = backToFront(tile)
            if side == .up || side == .down, let index = stack.firstIndex(of: selected), stack.indices.contains(index + (side == .up ? -1 : 1)) {
                self.selected = stack[index + (side == .up ? -1 : 1)]
            } else if let next = preview.neighbor(of: tile, on: side) {
                self.selected = side == .down ? backToFront(next).first : next.front
            } else if side == .right, let first = preview.floating.first {
                self.selected = first
            }
        } else if let index = preview.floating.firstIndex(of: selected) {
            let step = side == .up || side == .left && !preview.isTiled ? -1 : side == .down || side == .right ? 1 : 0
            if step != 0, preview.floating.indices.contains(index + step) { self.selected = preview.floating[index + step] }
            if side == .left, preview.isTiled { self.selected = preview.tiles.max { ($0.column, -$0.row) < ($1.column, -$1.row) }?.windows.first ?? selected }
        }
        if let now = self.selected, now != selected { announce("\(label(now)). \(place(of: now))") }
    }

    func move(_ side: Side, stacks: Bool = false) {
        guard let selected, canMove(selected) else { return }
        guard let tile = preview.tile(of: selected) else {
            if side == .left { put(selected, .place(nextInsertion(of: selected))) }
            return
        }
        if !stacks, preview.kind != .even, let empty = preview.emptyArea(from: tile, on: side) {
            put(selected, .place(.replace(empty.area - 1)))
        } else if let next = preview.neighbor(of: tile, on: side) {
            put(selected, .place(stacks ? .stack(on: next.slot) : .swap(with: next.front)))
        } else if side == .right, !stacks {
            put(selected, .shelf)
        }
    }

    func toggleFloating(_ window: WindowID) { put(window, isFloating(window) ? .place(nextInsertion(of: window)) : .shelf) }

    func moveBorder(_ border: LayoutPreview.Border, to point: CGPoint) {
        guard !ignoresDrag else { return }
        let shown = preview
        let place = onScreen(point)
        movingBorder = border.id
        preview { $0.move(border, to: place, in: shown) }
        if status != summary { status = summary }
    }

    func endBorder() {
        ignoresDrag = false
        guard movingBorder != nil else { return }
        movingBorder = nil
        save()
    }

    func nudge(_ border: LayoutPreview.Border, by amount: CGFloat) {
        let line = border.line
        let shift = amount * (border.movesSideways ? preview.area.width : preview.area.height)
        let shown = preview
        change { $0.move(border, to: CGPoint(x: line.midX + (border.movesSideways ? shift : 0), y: line.midY + (border.movesSideways ? 0 : shift)), in: shown) }
        say(share(before: border))
    }

    func share(before border: LayoutPreview.Border) -> String {
        let sizes = border.row == nil ? preview.columns : preview.heights(in: border.column)
        return "\(Int((sizes[border.row ?? border.column] * 100).rounded()))%"
    }

    var rules: [Rule] {
        desk.workspaces.rules.filter { $0.tab == tab }.map { row in
            let app = apps.first { $0.bundleID == row.rule.bundleID }?.name ?? look(row.rule.bundleID).name
            let place = row.area.map { " · \(preview.kind.areaTitle($0))" } ?? ""
            let kind = Self.kind(of: row.rule)
            return Rule(rule: row.rule, app: app, kind: kind + place, label: "\(app), \(kind)\(place)", switches: row.switches,
                        opensAfterRestart: row.opensAfterRestart, floats: row.floats, area: row.area)
        }
    }

    private static func kind(of rule: AppRule) -> String {
        switch rule {
        case .all: return "All windows"
        case .window(_, let number): return "\(ordinal(number)) window"
        case .title(_, let text): return "Title: “\(text)”"
        }
    }

    private var rulesNotInTheLayout: [Rule] {
        let shown = Set(windows.compactMap(pin(of:)) + preview.emptyAreas.compactMap(\.waiting))
        return rules.filter { !shown.contains($0.rule) }
    }
    var floatingRules: [Rule] { preview.isTiled ? rulesNotInTheLayout.filter(\.floats) : [] }
    var otherRules: [Rule] { rulesNotInTheLayout.filter { !preview.isTiled || !$0.floats } }

    func rule(_ rule: AppRule) -> Rule? { rules.first { $0.rule == rule } }
    func rule(for window: WindowID) -> Rule? {
        guard let app = desk.records[window]?.info.bundleID else { return nil }
        return pin(of: window).flatMap(rule) ?? rule(.all(app))
    }

    var switchesToOpenedApps: Bool { desk.workspaces.settings.switchesToOpenedApps }

    var otherApps: [MenuApp] {
        let listed = Set(apps.map(\.bundleID))
        return installed.filter { !listed.contains($0.bundleID) }
    }

    var otherTabs: [(id: TabID, name: String)] {
        let several = displays.count > 1
        return desk.workspaces.strips.flatMap { strip in
            strip.tabs.enumerated().filter { $1.id != tab }.map { index, other in
                (other.id, "\(index + 1). \(tabTitle(other).shortened(to: 40))" + (several ? " (\(displayName(strip.display)))" : ""))
            }
        }
    }

    func move(_ rule: AppRule, to other: TabID) {
        act(.moveRule(rule, to: other))
        say("\(look(rule.bundleID).name), \(Self.kind(of: rule).shortened(to: 40)), opens in another tab now.")
    }

    func act(_ action: Action) { change { $0.change(action) } }
    private func setFloats(_ rule: AppRule, _ value: Bool) {
        let governed = windows.filter { desk.rule(of: $0) == rule }
        change { $0.setFloats(rule, value, windows: governed) }
    }

    func toggleFloats(_ rule: Rule) { setFloats(rule.rule, !rule.floats) }

    private func settle(_ rule: AppRule, in spot: Spot) {
        switch spot {
        case .area(let area): setArea(area, for: rule)
        case .column: addColumn(for: rule)
        case .floating: if preview.isTiled { setFloats(rule, true) }
        }
        if let window = windows.first(where: { desk.rule(of: $0) == rule }), choices.contains(window) { selected = window }
    }

    func add(_ app: String, to spot: Spot) {
        asOneStep { reserve(spot, for: app) }
        say("\(look(app).name) opens here.")
    }

    private func reserve(_ spot: Spot, for app: String) {
        let free = desk.records.values.filter { $0.info.bundleID == app && desk.rule(of: $0.info.id) == .all(app) }.map(\.info.id).sorted()
        let elsewhere = free.filter { desk.workspaces.windows[$0] != tab }
        if let window = desk.workspaces.recent.first(where: elsewhere.contains) ?? elsewhere.first {
            act(.assignWindow(window, to: tab))
            if let rule = desk.rule(of: window) { settle(rule, in: spot) }
        } else {
            free.forEach { act(.assignWindow($0, to: tab)) }
            let before = Set(desk.workspaces.slots(for: app).map(\.number))
            act(.addWindowRule(app, to: tab))
            guard let number = desk.workspaces.slots(for: app).map(\.number).first(where: { !before.contains($0) }) else { return }
            settle(.window(app, number: number), in: spot)
        }
    }

    func addAllWindows(of app: String) {
        asOneStep {
            act(.assignApp(app, to: tab))
            settle(.all(app), in: .floating)
        }
        say("Every \(look(app).name) window opens here.")
    }

    func add(_ app: String, title: String, to spot: Spot) {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        asOneStep {
            act(.addTitleRule(app, contains: text, to: tab))
            settle(.title(app, contains: text), in: spot)
        }
        say("\(look(app).name) windows with this title open here.")
    }

    func opensAllHere(_ window: WindowID) -> Bool { desk.records[window].map { rule(.all($0.info.bundleID)) != nil } ?? false }
    func pinKind(_ rule: AppRule) -> String { Self.kind(of: rule) }

    func toggleAppOpensHere(_ window: WindowID) {
        guard let app = desk.records[window]?.info.bundleID else { return }
        act(rule(.all(app)) == nil ? .assignApp(app, to: tab) : .removeRule(.all(app)))
    }

    func setArea(_ area: Int?, for rule: AppRule) {
        let shown = preview
        let window = windows.first { canMove($0) && (pin(of: $0) == rule || desk.rule(of: $0) == rule) }
        change { $0.reserve(area, for: rule, window: window, from: shown) }
        let subject = "\(look(rule.bundleID).name), \(Self.kind(of: rule).shortened(to: 40)),"
        say(area.map { "\(subject) opens in area \($0)." } ?? "\(subject) opens wherever there is room.")
    }

    func area(of window: WindowID) -> Int? { preview.tile(of: window)?.area }
    func alwaysOpensInThisArea(_ window: WindowID) -> Bool {
        guard alwaysOpensHere(window), let area = area(of: window) else { return false }
        return desk.workspaces.slot(of: window)?.slot.area.map { min($0, preview.kind.capacity) } == area
    }

    func toggleAlwaysOpensInThisArea(_ window: WindowID) {
        let area = alwaysOpensInThisArea(window) ? nil : area(of: window)
        asOneStep {
            if !alwaysOpensHere(window) { act(.assignWindow(window, to: tab)) }
            if let (app, slot) = desk.workspaces.slot(of: window) { setArea(area, for: .window(app, number: slot.number)) }
        }
    }

    func canPin(_ window: WindowID) -> Bool { desk.records[window] != nil }

    func pin(of window: WindowID) -> AppRule? {
        guard canPin(window), let info = desk.records[window]?.info else { return nil }
        if let rule = draft.titlePin(of: window), desk.workspaces.rules.contains(where: { $0.rule == rule && $0.tab == tab }) { return rule }
        if let rule = desk.workspaces.titleRule(for: info.bundleID, title: exactTitles[window] ?? info.title) {
            return rule.tab == tab ? .title(info.bundleID, contains: rule.contains) : nil
        }
        return desk.workspaces.slot(of: window).flatMap { $0.slot.tab == tab ? .window($0.bundleID, number: $0.slot.number) : nil }
    }

    func pinExplanation(_ window: WindowID) -> String {
        let place = area(of: window).map { "the \(preview.kind.areaTitle($0)) area of this tab" } ?? "this tab"
        switch pin(of: window) {
        case .window(_, let number)?: return "Pinned. The \(Self.ordinal(number)) window \(appName(window)) opens goes here. Click to unpin."
        case .title(_, let text)?: return "Pinned. \(appName(window)) windows with “\(text)” in the title open here. Click to unpin."
        default: return "Pin to \(place)"
        }
    }

    func pinType(_ window: WindowID) -> String? {
        pin(of: window).map(Self.kind(of:))
    }

    func togglePin(_ window: WindowID) {
        guard canPin(window) else { return }
        select(window)
        if let rule = pin(of: window) {
            act(.removeRule(rule))
            say("\(appName(window)) is no longer pinned.")
        } else {
            pinning = pinning == window ? nil : window
        }
    }

    static func ordinal(_ number: Int) -> String {
        let format = NumberFormatter()
        format.locale = Locale(identifier: "en_US")
        format.numberStyle = .ordinal
        return format.string(from: NSNumber(value: number)) ?? "\(number)"
    }

    private func siblings(of window: WindowID) -> [WindowID] {
        guard let app = desk.records[window]?.info.bundleID else { return [] }
        return desk.records.values.filter { $0.info.bundleID == app && !$0.info.isDialog }.map(\.info.id).sorted()
    }

    func launchNumber(of window: WindowID) -> Int {
        desk.workspaces.slot(of: window)?.slot.number ?? (siblings(of: window).firstIndex(of: window) ?? 0) + 1
    }

    func launchChoices(for window: WindowID) -> [(number: Int, title: String)] {
        guard let app = desk.records[window]?.info.bundleID else { return [] }
        let slots = desk.workspaces.slots(for: app)
        let most = max(siblings(of: window).count, slots.map(\.number).max() ?? 0, 3) + 1
        return (1...most).map { number in
            let isTaken = slots.contains { $0.number == number && $0.window != window }
            return (number, "\(Self.ordinal(number)) window" + (isTaken ? " (moves its pin here)" : ""))
        }
    }

    func fullTitle(_ window: WindowID) -> String { exactTitles[window] ?? title(window) }

    func canPin(_ window: WindowID, title: String) -> Bool {
        let text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && (exactTitles[window]?.range(of: text, options: .caseInsensitive) != nil || exactTitles[window] == nil)
    }

    func opensAfterRestart(_ window: WindowID) -> Bool { desk.records[window].map { desk.workspaces.opensAfterRestart($0.info.bundleID) } ?? false }

    func setOpensAfterRestart(_ window: WindowID, _ value: Bool) {
        guard let app = desk.records[window]?.info.bundleID, opensAfterRestart(window) != value else { return }
        asOneStep {
            if value, !desk.workspaces.rules.contains(where: { $0.rule.bundleID == app && $0.tab != nil }) { act(.assignWindow(window, to: tab)) }
            act(.openAfterRestart(app, value))
        }
        say(value ? "\(look(app).name) opens here after a restart." : "\(look(app).name) does not open after a restart.")
    }

    func pin(_ window: WindowID, number: Int, opensAfterRestart: Bool? = nil) {
        guard let app = desk.records[window]?.info.bundleID else { return }
        let area = area(of: window)
        pinning = nil
        asOneStep {
            act(.assignWindow(window, to: tab, number: number))
            if let area { setArea(area, for: .window(app, number: number)) }
            if let opensAfterRestart { setOpensAfterRestart(window, opensAfterRestart) }
        }
        say("Pinned. The \(Self.ordinal(number)) window \(appName(window)) opens goes here.")
    }

    func pin(_ window: WindowID, title: String, opensAfterRestart: Bool? = nil) {
        guard let app = desk.records[window]?.info.bundleID, canPin(window, title: title) else { return }
        let area = area(of: window)
        pinning = nil
        asOneStep {
            change { $0.pin(window, app, title: title, area: area) }
            if let opensAfterRestart { setOpensAfterRestart(window, opensAfterRestart) }
        }
        say("Pinned. \(appName(window)) windows with this title open here.")
    }

    func alwaysFloats(_ window: WindowID) -> Bool { desk.alwaysFloats(window) }
    func alwaysFloatsAll(_ window: WindowID) -> Bool { desk.records[window].map { desk.workspaces.floats(.all($0.info.bundleID)) } ?? false }
    func toggleAlwaysFloat(_ window: WindowID) { act(.alwaysFloatWindow(window, !alwaysFloats(window))) }

    func fillsScreen(_ window: WindowID) -> Bool { desk.isFilling(window) }
    func canFillScreen(_ window: WindowID) -> Bool { desk.canFill(window) }
    func toggleFillScreen(_ window: WindowID) {
        let value = !fillsScreen(window)
        change { $0.fillScreen(window, value) }
        say(value ? "\(label(window)) fills the screen." : "\(label(window)) is back in its place.")
    }

    func alwaysOpensHere(_ window: WindowID) -> Bool { desk.workspaces.slot(of: window)?.slot.tab == tab }
    func toggleAlwaysOpensHere(_ window: WindowID) {
        if alwaysOpensHere(window), let (app, slot) = desk.workspaces.slot(of: window) { return act(.removeRule(.window(app, number: slot.number))) }
        act(.assignWindow(window, to: tab))
    }

    func toggleAlwaysFloatAll(_ window: WindowID) {
        guard let app = desk.records[window]?.info.bundleID else { return }
        setFloats(.all(app), !alwaysFloatsAll(window))
    }
}

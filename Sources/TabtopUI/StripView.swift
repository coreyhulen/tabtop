// SPDX-License-Identifier: MIT

import AppKit
import TileCore

struct StripModel {
    struct Item: Equatable {
        let tab: Tab
        let apps: [String]
        let image: NSImage?

        var tip: String {
            let names = TabName.full(apps)
            return tab.hasOwnName && !apps.isEmpty ? "\(tab.name): \(names)" : tab.hasOwnName ? tab.name : names
        }
    }
    var items: [Item] = []
    var groups: [StripGroup] = []
    var activeIndex: Int?
    var other: Item?
    var isOtherActive = false
    var showsDesktop = false
    var dropTarget: DropTarget?
}

extension StripModel: Equatable {}

enum StripAction {
    case select(TabID)
    case close(TabID)
    case newTab
    case rename(TabID, String)
    case finishedRenaming
    case place(TabID, TabSpot)
    case tabMenu(TabID, NSEvent)
    case clickGroup(GroupID)
    case renameGroup(GroupID, String)
    case moveGroup(GroupID, Int)
    case groupMenu(GroupID, NSEvent)
    case emptyMenu(NSEvent)
    case toggleDesktop
    case openSettings
}

extension TabColor {
    var nsColor: NSColor { rgb.nsColor }
    var chipTextColor: NSColor { rgb.textColor.nsColor }

    func visible(on background: NSColor) -> NSColor { RGB(background).map { rgb.visible(on: $0).nsColor } ?? nsColor }

    func needsOutline(on background: NSColor) -> Bool { RGB(background).map { rgb.contrast(with: $0) < 1.6 } ?? false }
}

final class StripView: NSView, NSTextFieldDelegate, NSViewToolTipOwner {
    var model = StripModel() {
        didSet {
            guard model != oldValue else { return }
            updateToolTips()
            if let drag, !exists(drag.item) { self.drag = nil }
            followDraggedTab()
            needsDisplay = true
        }
    }
    var onAction: (StripAction) -> Void = { _ in }
    var onNamesDrawn: ([CGRect]) -> Void = { _ in }
    var onTabsMoved: () -> Void = {}
    private var drawnNames: [CGRect] = []
    var hoverPoint: CGPoint? { didSet { needsDisplay = true } }

    private enum Item: Equatable { case tab(TabID), group(GroupID) }

    private struct Drag {
        let item: Item
        var grabOffset: CGFloat
        let startX: CGFloat
        var x: CGFloat
        var isMoving = false
        var tabWidth: CGFloat = 0
        var path = TabDrag()
    }
    private static let groupLine: CGFloat = 2
    private var drag: Drag?
    var isDragging: Bool { drag?.isMoving == true }
    private var pressedClose: TabID?
    private var groupsHeldOpen: Set<GroupID> = []
    private var pendingRelease: DispatchWorkItem?
    private var pendingHoldCheck: DispatchWorkItem?
    private var editor: NSTextField?
    private var edited: Item?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var layout: StripLayout {
        let groups = model.groups.map { groupsHeldOpen.contains($0.group.id) ? $0.expanded : $0 }
        return StripLayout(width: bounds.width, count: model.items.count, groups: groups, hasOther: model.other != nil, height: bounds.height)
    }

    private func holdOpenGroups() {
        groupsHeldOpen.formUnion(model.groups.filter { !$0.group.isCollapsed }.map(\.group.id))
    }

    private func releaseGroupsAfterDoubleClickTime() {
        pendingRelease?.cancel()
        guard !groupsHeldOpen.isEmpty else { return }
        let release = DispatchWorkItem { [weak self] in self?.releaseGroups() }
        pendingRelease = release
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: release)
    }

    func releaseGroups() {
        guard drag == nil, editor == nil, !groupsHeldOpen.isEmpty else { return }
        groupsHeldOpen = []
        updateToolTips()
        needsDisplay = true
        onTabsMoved()
    }

    private func followDraggedTab() {
        pendingHoldCheck?.cancel()
        guard var current = drag, current.isMoving, case .tab(let id) = current.item, let index = index(of: id) else { return }
        let layout = layout
        current.grabOffset *= layout.tabWidth / current.tabWidth
        current.tabWidth = layout.tabWidth
        let now = ProcessInfo.processInfo.systemUptime
        let opened = current.path.update(moving: index, midX: current.x - current.grabOffset + layout.tabWidth / 2,
                                         pointer: current.x, in: layout, now: now)
        drag = current
        needsDisplay = true
        if let opened {
            groupsHeldOpen.insert(opened)
            updateToolTips()
            return followDraggedTab()
        }
        guard let next = current.path.nextCheck else { return }
        let check = DispatchWorkItem { [weak self] in self?.followDraggedTab() }
        pendingHoldCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + max(next - now, 0), execute: check)
    }

    private func index(of tab: TabID) -> Int? { model.items.firstIndex { $0.tab.id == tab } }
    private func index(ofGroup id: GroupID) -> Int? { model.groups.firstIndex { $0.group.id == id } }

    private func exists(_ item: Item) -> Bool {
        switch item {
        case .tab(let id): return index(of: id) != nil
        case .group(let id): return index(ofGroup: id) != nil
        }
    }

    private func hit(_ point: CGPoint) -> StripLayout.Hit { layout.hit(point, activeIndex: model.activeIndex) }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        updateToolTips()
    }

    private func updateToolTips() {
        removeAllToolTips()
        let layout = layout
        let tabs = model.items.indices.filter(layout.isShown).map(layout.tab)
        for rect in tabs + model.groups.indices.map(layout.chip) + [layout.other, layout.desktopArea, layout.settingsArea].compactMap({ $0 }) {
            addToolTip(rect, owner: self, userData: nil)
        }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        switch hit(point) {
        case .tab(let index), .close(let index): return model.items[index].tip
        case .group(let index): return tip(for: model.groups[index])
        case .other: return model.other?.tip ?? ""
        case .desktop: return model.showsDesktop ? "Bring Windows Back" : "Show Desktop"
        case .settings: return "Settings"
        case .plus, .empty: return ""
        }
    }

    private func tip(for group: StripGroup) -> String {
        let tabs = group.tabs.map { model.items[$0] }.map { $0.tab.hasOwnName || $0.apps.isEmpty ? $0.tab.name : TabName.full($0.apps) }
        return (group.group.name.isEmpty ? "Unnamed group" : group.group.name) + ": " + tabs.joined(separator: ", ")
    }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private var barColor: NSColor { isDark ? NSColor(white: 0.12, alpha: 1) : NSColor(red: 0.87, green: 0.88, blue: 0.9, alpha: 1) }
    private var activeColor: NSColor { isDark ? NSColor(white: 0.25, alpha: 1) : .white }
    private var hoverColor: NSColor { isDark ? NSColor(white: 0.18, alpha: 1) : NSColor(white: 1, alpha: 0.45) }
    private var textColor: NSColor { isDark ? NSColor(white: 0.93, alpha: 1) : NSColor(white: 0.12, alpha: 1) }
    private var quietTextColor: NSColor { isDark ? NSColor(white: 0.7, alpha: 1) : NSColor(white: 0.3, alpha: 1) }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        drawnNames = editor.map { [$0.frame] } ?? []
        defer { onNamesDrawn(drawnNames.map { $0.insetBy(dx: -1, dy: -1).integral }) }
        barColor.setFill()
        bounds.fill()
        let layout = layout
        let hit = hoverPoint.map { layout.hit($0, activeIndex: model.activeIndex) }
        let arranged = arrangement(layout)
        let shown = arranged.layout
        let order = arranged.order
        let lifted = liftedSlots(arranged)
        var opening: StripLayout.Opening?
        if case .newTab(_, let spot?) = model.dropTarget { opening = layout.opening(at: spot) }
        func frame(_ slot: Int) -> CGRect {
            var frame = shown.tab(slot)
            guard let opening, slot == opening.left || slot == opening.right else { return frame }
            frame.size.width -= opening.shrink
            if slot == opening.right { frame.origin.x += opening.shrink }
            return frame
        }
        func groupColor(_ slot: Int) -> TabColor? { shown.groupIndex(of: slot).map { shown.groups[$0].group.color } }

        for index in shown.groups.indices where !isDragged(shown.groups[index]) { drawGroup(index, in: shown, shiftedBy: 0) }
        for (slot, index) in order.enumerated() where index != model.activeIndex && shown.isShown(slot) && !lifted.contains(slot) {
            drawTab(index, in: frame(slot), layout: layout, hit: hit, groupColor: groupColor(slot))
            let next = order.indices.contains(slot + 1) ? order[slot + 1] : nil
            let endsAtChip = shown.groups.contains { $0.first == slot + 1 }
            if next != model.activeIndex && !endsAtChip && slot != opening?.left && !isHovered(index, hit) && !(next.map { isHovered($0, hit) } ?? false) {
                quietTextColor.withAlphaComponent(0.35).setFill()
                CGRect(x: shown.tab(slot).maxX - 0.5, y: shown.tab(slot).midY - 6, width: 1, height: 12).fill()
            }
        }
        if let active = model.activeIndex, let slot = order.firstIndex(of: active), !lifted.contains(slot) {
            drawTab(active, in: frame(slot), layout: layout, hit: hit, groupColor: groupColor(slot))
        }
        if let drag, drag.isMoving, let first = lifted.first {
            let group = shown.groups.firstIndex(where: isDragged)
            let resting = group.map(shown.extent) ?? shown.tab(first)
            let x = min(max(drag.x - drag.grabOffset, layout.desktopArea.maxX), max(layout.settingsArea.minX - resting.width, layout.desktopArea.maxX))
            let shift = x - resting.minX
            if let group {
                barColor.setFill()
                resting.offsetBy(dx: shift, dy: 0).fill()
                drawGroup(group, in: shown, shiftedBy: shift)
            }
            for slot in lifted where shown.isShown(slot) {
                drawTab(order[slot], in: shown.tab(slot).offsetBy(dx: shift, dy: 0), layout: layout, hit: nil, groupColor: groupColor(slot))
            }
        }
        if case .newTab(_, nil) = model.dropTarget { drawDropTarget(layout.plus.insetBy(dx: -2, dy: 0)) }
        drawButton("plus", in: layout.plus, size: 10.5, isHovered: hit == .plus)
        if let other = model.other, let frame = layout.other {
            quietTextColor.withAlphaComponent(0.35).setFill()
            CGRect(x: frame.minX - StripLayout.otherGap / 2 - 1, y: frame.midY - 7.5, width: 1, height: 15).fill()
            drawBackground(in: frame, isActive: model.isOtherActive, isHovered: hit == .other)
            if model.dropTarget == .tab(other.tab.id) { drawDropTarget(frame.insetBy(dx: 2, dy: 1)) }
            let size: CGFloat = 14
            drawIcon(other, in: CGRect(x: frame.minX + 10, y: frame.midY - size / 2, width: size, height: size), isActive: model.isOtherActive)
            drawName(other.tab.name, in: CGRect(x: frame.minX + 29, y: frame.midY - 7.5, width: frame.width - 35, height: 15),
                     isActive: model.isOtherActive)
        }
        if case .newTab(_, let spot?) = model.dropTarget, let opening { drawGap(at: opening.x, joining: spot.group) }
        drawButton("menubar.dock.rectangle", in: layout.desktop, size: 11.5, isHovered: hit == .desktop, isOn: model.showsDesktop)
        drawButton("gearshape.fill", in: layout.settings, size: 11.5, isHovered: hit == .settings)
    }

    private func drawGap(at x: CGFloat, joining group: GroupID?) {
        let joined = model.groups.first { $0.group.id == group }?.group.color
        let color = joined?.visible(on: barColor) ?? .controlAccentColor
        let badge = CGRect(x: x - 7, y: bounds.midY - 7, width: 14, height: 14)
        barColor.setFill()
        NSBezierPath(ovalIn: badge.insetBy(dx: -1.5, dy: -1.5)).fill()
        color.setFill()
        NSBezierPath(roundedRect: CGRect(x: x - 1.5, y: 1, width: 3, height: bounds.height - 2), xRadius: 1.5, yRadius: 1.5).fill()
        NSBezierPath(ovalIn: badge).fill()
        drawSymbol("plus", in: badge, size: 8, weight: .bold, color: joined == nil ? .white : RGB(color)?.textColor.nsColor ?? .white)
    }

    private func drawDropTarget(_ frame: CGRect) {
        let shape = NSBezierPath(roundedRect: frame, xRadius: 6, yRadius: 6)
        NSColor.controlAccentColor.withAlphaComponent(0.3).setFill()
        shape.fill()
        shape.lineWidth = 1.5
        NSColor.controlAccentColor.setStroke()
        shape.stroke()
    }

    private func drawBackground(in frame: CGRect, isActive: Bool, isHovered: Bool, groupColor: TabColor? = nil) {
        if isActive {
            let outline = tabOutline(frame, inset: groupColor == nil ? 0 : Self.groupLine / 2)
            activeColor.setFill()
            filled(outline, downTo: frame.maxY).fill()
            if let groupColor {
                outline.lineWidth = Self.groupLine
                groupColor.visible(on: barColor).setStroke()
                outline.stroke()
            }
        } else if isHovered {
            hoverColor.setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 2), xRadius: 6, yRadius: 6).fill()
        }
    }

    private func isDragged(_ group: StripGroup) -> Bool { drag?.isMoving == true && drag?.item == .group(group.group.id) }

    private func liftedSlots(_ arranged: StripLayout.Arrangement) -> [Int] {
        guard let drag, drag.isMoving else { return [] }
        if let group = arranged.layout.groups.first(where: isDragged) { return Array(group.tabs) }
        return arranged.order.indices.filter { drag.item == .tab(model.items[arranged.order[$0]].tab.id) }
    }

    private func drawGroup(_ index: Int, in layout: StripLayout, shiftedBy shift: CGFloat) {
        let group = layout.groups[index]
        let color = group.group.color
        let area = layout.chip(index).offsetBy(dx: shift, dy: 0)
        let shade = color.visible(on: barColor)
        shade.setFill()
        if !group.group.isCollapsed {
            let extent = layout.extent(ofGroup: index).offsetBy(dx: shift, dy: 0)
            NSBezierPath(roundedRect: CGRect(x: extent.minX + 2, y: extent.maxY - Self.groupLine, width: extent.width - 4, height: Self.groupLine), xRadius: 1, yRadius: 1).fill()
        }
        let showsEmoji = group.group.icon.map(IconCatalog.isEmoji) ?? false
        if group.group.name.isEmpty, !showsEmoji {
            let place = CGRect(x: area.midX - 8, y: area.midY - 8, width: 16, height: 16)
            if !drawArt(group.group.icon, in: place, size: 12.5, color: shade) { drawDot(in: place, size: 10, color: shade) }
        } else {
            drawPill(group.group, in: CGRect(x: area.minX + 2, y: area.midY - 8, width: area.width - 4, height: 16))
        }
        if group.group.isCollapsed, group.tabs.contains(where: { model.items.indices.contains($0) && model.dropTarget == .tab(model.items[$0].tab.id) }) {
            drawDropTarget(area.insetBy(dx: 0, dy: 1))
        }
    }

    private func drawPill(_ group: TabGroup, in pill: CGRect) {
        group.color.nsColor.setFill()
        NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
        if group.color.needsOutline(on: barColor) {
            group.color.visible(on: barColor).setStroke()
            NSBezierPath(roundedRect: pill.insetBy(dx: 0.5, dy: 0.5), xRadius: 4.5, yRadius: 4.5).stroke()
        }
        let textColor = group.color.chipTextColor
        var place = CGRect(x: pill.minX + 4, y: pill.minY + 1, width: pill.width - 8, height: 14)
        if let icon = group.icon {
            let hasRoomForText = pill.width >= TabGroup.iconSpace + 22
            let spot = CGRect(x: hasRoomForText ? pill.minX + 4 : pill.midX - 7, y: pill.minY + 1, width: 14, height: 14)
            if !drawArt(icon, in: spot, size: 10.5, color: textColor) { drawDot(in: spot, size: 7, color: textColor) }
            guard hasRoomForText else { return }
            place.origin.x += TabGroup.iconSpace + 1
            place.size.width -= TabGroup.iconSpace + 1
        }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .center
        if !group.name.isEmpty { drawnNames.append(place) }
        NSAttributedString(string: group.name, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: textColor, .paragraphStyle: style,
        ]).draw(with: place, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func drawDot(in frame: CGRect, size: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: frame.midX - size / 2, y: frame.midY - size / 2, width: size, height: size)).fill()
    }

    private func isHovered(_ index: Int, _ hit: StripLayout.Hit?) -> Bool { hit == .tab(index) || hit == .close(index) }

    private func arrangement(_ layout: StripLayout) -> StripLayout.Arrangement {
        if let drag, drag.isMoving {
            switch drag.item {
            case .tab(let id):
                if let from = index(of: id), let spot = drag.path.spot { return layout.moving(from, to: spot) }
            case .group(let id):
                if let from = index(ofGroup: id) {
                    return layout.movingGroup(from, to: layout.spot(movingGroup: from, minX: drag.x - drag.grabOffset))
                }
            }
        }
        return layout.arrangement
    }

    private func drawTab(_ index: Int, in frame: CGRect, layout: StripLayout, hit: StripLayout.Hit?, groupColor: TabColor?) {
        let item = model.items[index]
        let isActive = index == model.activeIndex
        let hovered = isHovered(index, hit)
        drawBackground(in: frame, isActive: isActive, isHovered: hovered, groupColor: groupColor)
        if model.dropTarget == .tab(item.tab.id) { drawDropTarget(frame.insetBy(dx: 2, dy: 1)) }
        let showsClose = layout.showsClose(isActive: isActive, isHovered: hovered)
        let showsName = layout.showsName
        let iconSize: CGFloat = 14
        let iconX = showsName ? frame.minX + layout.iconInset : frame.midX - iconSize / 2
        drawIcon(item, in: CGRect(x: iconX, y: frame.midY - iconSize / 2, width: iconSize, height: iconSize), isActive: isActive)
        if showsName && edited != .tab(item.tab.id) {
            let place = nameFrame(in: frame, showsClose: showsClose)
            let font = nameFont(isActive: isActive)
            let name = item.tab.hasOwnName ? item.tab.name : TabName.fitting(item.apps) {
                ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) <= place.width
            }
            drawName(name, in: place, isActive: isActive)
        }
        if showsClose {
            drawClose(layout.closeButton(in: frame), isHovered: hit == .close(index), isActive: isActive)
        }
        if let color = item.tab.color {
            color.visible(on: isActive ? activeColor : barColor).setFill()
            let bottom = frame.maxY - (groupColor == nil ? 0 : Self.groupLine + 1)
            let line = CGRect(x: frame.minX + 10, y: bottom - 2, width: max(frame.width - 20, 6), height: 2)
            NSBezierPath(roundedRect: line, xRadius: 1, yRadius: 1).fill()
        }
    }

    private func tabOutline(_ frame: CGRect, inset: CGFloat) -> NSBezierPath {
        let body = CGRect(x: frame.minX + inset, y: frame.minY + inset, width: max(frame.width - inset * 2, 0), height: frame.height - inset * 2)
        let r = 6 - inset
        let path = NSBezierPath()
        path.move(to: CGPoint(x: body.minX - r, y: body.maxY))
        path.curve(to: CGPoint(x: body.minX, y: body.maxY - r), controlPoint1: CGPoint(x: body.minX - r / 2, y: body.maxY),
                   controlPoint2: CGPoint(x: body.minX, y: body.maxY - r / 2))
        path.line(to: CGPoint(x: body.minX, y: body.minY + r))
        path.curve(to: CGPoint(x: body.minX + r, y: body.minY), controlPoint1: CGPoint(x: body.minX, y: body.minY + r / 2),
                   controlPoint2: CGPoint(x: body.minX + r / 2, y: body.minY))
        path.line(to: CGPoint(x: body.maxX - r, y: body.minY))
        path.curve(to: CGPoint(x: body.maxX, y: body.minY + r), controlPoint1: CGPoint(x: body.maxX - r / 2, y: body.minY),
                   controlPoint2: CGPoint(x: body.maxX, y: body.minY + r / 2))
        path.line(to: CGPoint(x: body.maxX, y: body.maxY - r))
        path.curve(to: CGPoint(x: body.maxX + r, y: body.maxY), controlPoint1: CGPoint(x: body.maxX, y: body.maxY - r / 2),
                   controlPoint2: CGPoint(x: body.maxX + r / 2, y: body.maxY))
        return path
    }

    private func filled(_ outline: NSBezierPath, downTo bottom: CGFloat) -> NSBezierPath {
        let shape = outline.copy() as! NSBezierPath
        let ends = outline.bounds
        shape.line(to: CGPoint(x: ends.maxX, y: bottom))
        shape.line(to: CGPoint(x: ends.minX, y: bottom))
        shape.close()
        return shape
    }

    private func nameFrame(in frame: CGRect, showsClose: Bool) -> CGRect {
        let left = frame.minX + layout.iconInset + 19
        let right = frame.maxX - (showsClose ? layout.closeInset + 2 : 8)
        return CGRect(x: left, y: frame.midY - 7.5, width: max(right - left, 0), height: 15)
    }

    private func nameFont(isActive: Bool) -> NSFont { .systemFont(ofSize: 11.5, weight: isActive ? .medium : .regular) }

    private func drawName(_ name: String, in frame: CGRect, isActive: Bool) {
        guard frame.width > 6 else { return }
        drawnNames.append(frame)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: name, attributes: [
            .font: nameFont(isActive: isActive),
            .foregroundColor: isActive ? textColor : quietTextColor,
            .paragraphStyle: style,
        ]).draw(with: frame, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func drawIcon(_ item: StripModel.Item, in frame: CGRect, isActive: Bool) {
        let tint = item.tab.color?.visible(on: isActive ? activeColor : barColor) ?? (isActive ? textColor : quietTextColor)
        if drawArt(item.tab.icon, in: frame, size: 11.5, color: tint) { return }
        if let image = item.image {
            image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: isActive ? 1 : 0.85,
                       respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        } else {
            drawSymbol("square.on.square.dashed", in: frame, size: 10.5, color: isActive ? textColor : quietTextColor)
        }
    }

    private func drawArt(_ icon: String?, in frame: CGRect, size: CGFloat, color: NSColor) -> Bool {
        guard let icon else { return false }
        guard IconCatalog.isEmoji(icon) else { return drawSymbol(icon, in: frame, size: size, color: color) }
        let text = NSAttributedString(string: icon, attributes: [.font: NSFont.systemFont(ofSize: size)])
        let wide = text.size()
        text.draw(at: CGPoint(x: frame.midX - wide.width / 2, y: frame.midY - wide.height / 2))
        return true
    }

    @discardableResult
    private func drawSymbol(_ name: String, in frame: CGRect, size: CGFloat, weight: NSFont.Weight = .medium, color: NSColor) -> Bool {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return false }
        let target = CGRect(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2,
                            width: image.size.width, height: image.size.height)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        return true
    }

    private func drawClose(_ frame: CGRect, isHovered: Bool, isActive: Bool) {
        if isHovered {
            quietTextColor.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: frame).fill()
        }
        drawSymbol("xmark", in: frame, size: 7.5, weight: .bold, color: isActive ? textColor : quietTextColor)
    }

    private func drawButton(_ symbol: String, in frame: CGRect, size: CGFloat, isHovered: Bool, isOn: Bool = false) {
        if isHovered || isOn {
            (isOn ? NSColor.controlAccentColor : quietTextColor.withAlphaComponent(0.2)).setFill()
            NSBezierPath(roundedRect: frame, xRadius: isOn ? 5 : frame.width / 2, yRadius: isOn ? 5 : frame.height / 2).fill()
        }
        drawSymbol(symbol, in: frame, size: size, weight: .semibold, color: isOn ? .white : quietTextColor)
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways],
                                       owner: self, userInfo: nil))
        super.updateTrackingAreas()
    }

    private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    override func mouseMoved(with event: NSEvent) { hoverPoint = point(event) }
    override func mouseEntered(with event: NSEvent) { hoverPoint = point(event) }
    override func mouseExited(with event: NSEvent) { hoverPoint = nil }

    override func mouseDown(with event: NSEvent) {
        endRenaming(saving: true)
        if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
        let point = point(event)
        switch layout.hit(point, activeIndex: model.activeIndex) {
        case .plus: onAction(.newTab)
        case .other: if let other = model.other { onAction(.select(other.tab.id)) }
        case .desktop: onAction(.toggleDesktop)
        case .settings: onAction(.openSettings)
        case .empty: break
        case .group(let index):
            drag = Drag(item: .group(model.groups[index].group.id), grabOffset: point.x - layout.chip(index).minX, startX: point.x, x: point.x)
        case .close(let index): pressedClose = model.items[index].tab.id
        case .tab(let index):
            let id = model.items[index].tab.id
            if event.clickCount == 2 { return beginRenaming(id) }
            drag = Drag(item: .tab(id), grabOffset: point.x - layout.tab(index).minX, startX: point.x, x: point.x,
                        tabWidth: layout.tabWidth)
            holdOpenGroups()
            onAction(.select(id))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard var current = drag else { return }
        current.x = point(event).x
        if abs(current.x - current.startX) > 5 { current.isMoving = true }
        drag = current
        followDraggedTab()
        hoverPoint = nil
        if isDragging { onTabsMoved() }
    }

    override func mouseUp(with event: NSEvent) {
        let point = point(event)
        if let id = pressedClose, case .close(let index) = layout.hit(point, activeIndex: model.activeIndex),
           model.items[index].tab.id == id { onAction(.close(id)) }
        pressedClose = nil
        if let drag {
            let layout = layout
            self.drag = nil
            pendingHoldCheck?.cancel()
            switch drag.item {
            case .tab(let id):
                if drag.isMoving, let spot = drag.path.spot { onAction(.place(id, spot)) }
            case .group(let id):
                guard let index = index(ofGroup: id) else { break }
                if drag.isMoving {
                    onAction(.moveGroup(id, layout.spot(movingGroup: index, minX: drag.x - drag.grabOffset)))
                } else if event.clickCount < 2 {
                    holdOpenGroups()
                    groupsHeldOpen.remove(id)
                    onAction(.clickGroup(id))
                }
            }
            needsDisplay = true
        }
        releaseGroupsAfterDoubleClickTime()
        hoverPoint = bounds.contains(point) ? point : nil
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return }
        switch layout.hit(point(event), activeIndex: model.activeIndex) {
        case .tab(let index), .close(let index): onAction(.close(model.items[index].tab.id))
        case .group, .plus, .other, .desktop, .settings, .empty: break
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        endRenaming(saving: true)
        switch layout.hit(point(event), activeIndex: model.activeIndex) {
        case .tab(let index), .close(let index): onAction(.tabMenu(model.items[index].tab.id, event))
        case .group(let index): onAction(.groupMenu(model.groups[index].group.id, event))
        case .other: break
        case .plus, .desktop, .settings, .empty: onAction(.emptyMenu(event))
        }
    }

    func middle(ofGroup id: GroupID) -> CGFloat? { index(ofGroup: id).map { layout.chip($0).midX } }

    func middle(of id: TabID) -> CGFloat {
        if id == model.other?.tab.id, let other = layout.other { return other.midX }
        guard let index = index(of: id), layout.isShown(index) else { return bounds.midX }
        return layout.tab(index).midX
    }

    func beginRenaming(_ id: TabID) {
        guard let index = index(of: id) else { return }
        var frame = layout.showsName ? nameFrame(in: layout.tab(index), showsClose: false) : layout.tab(index)
        frame.size.width = max(frame.width, 110)
        let tab = model.items[index].tab
        edit(.tab(id), tab.hasOwnName ? tab.name : "", placeholder: TabName.full(model.items[index].apps), in: frame)
    }

    func beginRenaming(group id: GroupID) {
        guard let index = index(ofGroup: id) else { return }
        let chip = layout.chip(index)
        edit(.group(id), model.groups[index].group.name, placeholder: "Group name",
             in: CGRect(x: chip.minX + 3, y: chip.midY - 7.5, width: max(chip.width - 6, 130), height: 15))
    }

    private func edit(_ item: Item, _ text: String, placeholder: String, in place: CGRect) {
        endRenaming(saving: true)
        drag = nil
        guard let panel = window as? StripPanel else { return }
        var frame = place
        frame.origin.x = min(frame.minX, bounds.width - frame.width - 4)
        let field = NSTextField(string: text)
        field.placeholderString = placeholder
        field.frame = frame.insetBy(dx: -3, dy: -1)
        field.font = .systemFont(ofSize: 11.5)
        field.isBezeled = false
        field.focusRingType = .default
        field.drawsBackground = true
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        editor = field
        edited = item
        addSubview(field)
        panel.acceptsKeys = true
        panel.makeKey()
        panel.makeFirstResponder(field)
        needsDisplay = true
    }

    func endRenaming(saving: Bool) {
        guard let field = editor, let item = edited else { return }
        editor = nil
        edited = nil
        let name = field.stringValue
        field.delegate = nil
        field.removeFromSuperview()
        (window as? StripPanel)?.releaseKeys()
        needsDisplay = true
        if saving {
            switch item {
            case .tab(let id): onAction(.rename(id, name))
            case .group(let id): onAction(.renameGroup(id, name))
            }
        }
        onAction(.finishedRenaming)
        releaseGroupsAfterDoubleClickTime()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            endRenaming(saving: true)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            endRenaming(saving: false)
            return true
        default: return false
        }
    }

    func controlTextDidEndEditing(_ notification: Notification) { endRenaming(saving: true) }
}

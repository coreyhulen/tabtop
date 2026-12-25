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
    var sections: [StripSection] = []
    var shown = TabSection.ungrouped
    var activeIndex: Int?
    var other: Item?
    var isOtherActive = false
    var showsDesktop = false
    var dropTarget: DropTarget?
}

extension StripModel: Equatable {}

extension StripModel {
    init(_ strip: Strip, in workspaces: Workspaces, dropTarget: DropTarget? = nil, peek: StripPeek? = nil, item: (Tab) -> Item) {
        let other = workspaces.showsOther(on: strip.display) ? workspaces.other(on: strip.display) : nil
        self.init(items: strip.tabs.map(item), sections: workspaces.stripSections(on: strip.display),
                  shown: peek?.display == strip.display ? peek!.section : workspaces.shownSection(on: strip.display),
                  activeIndex: strip.activeIndex, other: other.map(item), isOtherActive: other?.id == strip.activeID,
                  showsDesktop: workspaces.desktops.contains(strip.display), dropTarget: dropTarget)
    }
}

enum StripAction {
    case select(TabID)
    case close(TabID)
    case newTab
    case newGroup
    case rename(TabID, String)
    case finishedRenaming
    case drop(TabID, TabDrag.Target)
    case tabMenu(TabID, NSEvent)
    case clickSection(TabSection)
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

    private enum Item: Equatable { case tab(TabID), section(TabSection) }

    private struct Drag {
        let item: Item
        var grabOffset: CGFloat
        let startX: CGFloat
        var pointer: CGPoint
        var isMoving = false
        var tabWidth: CGFloat = 0
        var path = TabDrag()
    }
    private static let groupLine: CGFloat = 2
    private var drag: Drag?
    var isDragging: Bool { drag?.isMoving == true }
    private var pressedClose: TabID?
    private var pendingHoldCheck: DispatchWorkItem?
    private var editor: NSTextField?
    private var edited: Item?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var layout: StripLayout {
        StripLayout(width: bounds.width, sections: model.sections, shown: drag?.path.peeked ?? model.shown, hasOther: model.other != nil)
    }

    private func followDraggedTab() {
        pendingHoldCheck?.cancel()
        guard var current = drag, current.isMoving, case .tab(let id) = current.item, let index = index(of: id) else { return }
        let layout = layout
        let place = layout.place(moving: index, midX: current.pointer.x)
        let width = layout.moving(index, to: place).tabWidth
        current.grabOffset *= width / current.tabWidth
        current.tabWidth = width
        let now = ProcessInfo.processInfo.systemUptime
        let peeked = current.path.peeked
        current.path.update(moving: index, midX: current.pointer.x - current.grabOffset + width / 2, pointer: current.pointer, in: layout, now: now)
        drag = current
        needsDisplay = true
        if current.path.peeked != peeked {
            updateToolTips()
            return followDraggedTab()
        }
        guard let next = current.path.nextCheck else { return }
        let check = DispatchWorkItem { [weak self] in self?.followDraggedTab() }
        pendingHoldCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + max(next - now, 0), execute: check)
    }

    private func index(of tab: TabID) -> Int? { model.items.firstIndex { $0.tab.id == tab } }
    private func index(of section: TabSection) -> Int? { model.sections.firstIndex { $0.id == section } }

    private func exists(_ item: Item) -> Bool {
        switch item {
        case .tab(let id): return index(of: id) != nil
        case .section(let id): return index(of: id) != nil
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
        for rect in layout.row.indices.map(layout.slot) + model.sections.indices.map(layout.chip) + [layout.other, layout.desktopArea, layout.settingsArea].compactMap({ $0 }) {
            addToolTip(rect, owner: self, userData: nil)
        }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        switch hit(point) {
        case .tab(let index), .close(let index): return model.items[index].tip
        case .section(let index): return tip(for: model.sections[index])
        case .other: return model.other?.tip ?? ""
        case .desktop: return model.showsDesktop ? "Bring Windows Back" : "Show Desktop"
        case .settings: return "Settings"
        case .newGroup, .plus, .emptyTop, .empty: return ""
        }
    }

    private func tip(for section: StripSection) -> String {
        let tabs = section.tabs.map { model.items[$0] }.map { $0.tab.hasOwnName || $0.apps.isEmpty ? $0.tab.name : TabName.full($0.apps) }
        return name(of: section, unnamed: "Unnamed group") + ": " + tabs.joined(separator: ", ")
    }

    private func name(of section: StripSection, unnamed: String) -> String {
        guard let group = section.group else { return TabSection.ungroupedName }
        return group.name.isEmpty ? unnamed : group.name
    }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private var barColor: NSColor { isDark ? NSColor(white: 0.12, alpha: 1) : NSColor(red: 0.87, green: 0.88, blue: 0.9, alpha: 1) }
    private var topRowColor: NSColor { isDark ? NSColor(white: 0.07, alpha: 1) : NSColor(red: 0.79, green: 0.8, blue: 0.83, alpha: 1) }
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
        drawGroupRow(layout, hit)
        let arranged = arrangement(layout)
        let lifted = liftedTab
        var opening: StripLayout.Opening?
        if case .newTab(_, let spot?) = model.dropTarget { opening = layout.opening(at: spot) }
        func frame(_ place: Int) -> CGRect {
            var frame = arranged.slot(place)
            guard let opening, arranged.row[place] == opening.left || arranged.row[place] == opening.right else { return frame }
            frame.size.width -= opening.shrink
            if arranged.row[place] == opening.right { frame.origin.x += opening.shrink }
            return frame
        }

        for (place, index) in arranged.row.enumerated() where index != model.activeIndex && index != lifted {
            drawTab(index, in: frame(place), layout: arranged, hit: hit)
            let next = arranged.row.indices.contains(place + 1) ? arranged.row[place + 1] : nil
            if next != model.activeIndex && index != opening?.left && !isHovered(index, hit) && !(next.map { isHovered($0, hit) } ?? false) {
                quietTextColor.withAlphaComponent(0.35).setFill()
                CGRect(x: arranged.slot(place).maxX - 0.5, y: arranged.slot(place).midY - 6, width: 1, height: 12).fill()
            }
        }
        if let active = model.activeIndex, active != lifted, let place = arranged.row.firstIndex(of: active) {
            drawTab(active, in: frame(place), layout: arranged, hit: hit)
        }
        drawButton("plus", in: arranged.plus, size: 10.5, isHovered: hit == .plus)
        if let drag, let lifted {
            var frame = arranged.slot(0)
            frame.origin.x = min(max(drag.pointer.x - drag.grabOffset, 0), max((layout.other?.minX ?? bounds.width) - frame.width, 0))
            drawTab(lifted, in: frame, layout: arranged, hit: nil)
        }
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
    }

    private func drawGroupRow(_ layout: StripLayout, _ hit: StripLayout.Hit?) {
        topRowColor.setFill()
        CGRect(x: 0, y: 0, width: bounds.width, height: StripLayout.groupRowHeight).fill()
        var arranged = layout
        var lifted: Int?
        if let drag, drag.isMoving, case .section(let id) = drag.item, let from = index(of: id) {
            let place = layout.place(movingSection: from, minX: drag.pointer.x - drag.grabOffset)
            arranged = layout.movingSection(from, to: place)
            lifted = place
        }
        func frame(_ index: Int) -> CGRect {
            var frame = arranged.chip(index)
            if let drag, index == lifted {
                frame.origin.x = min(max(drag.pointer.x - drag.grabOffset, layout.desktopArea.maxX), max(layout.settingsArea.minX - frame.width, layout.desktopArea.maxX))
            }
            return frame
        }
        let selected = arranged.sections.firstIndex { $0.id == layout.shown }
        drawBoundary(under: selected.map(frame), color: selected.flatMap { arranged.sections[$0].group?.color })
        for index in arranged.sections.indices where index != lifted {
            drawChip(arranged.sections[index], in: frame(index), isSelected: index == selected, isHovered: hit == .section(index))
        }
        if let lifted { drawChip(arranged.sections[lifted], in: frame(lifted), isSelected: lifted == selected, isHovered: true) }
        if drag?.path.target == .newGroup { drawDropTarget(layout.newGroup.insetBy(dx: -2, dy: 0)) }
        drawButton("plus", in: layout.newGroup, size: 10.5, isHovered: hit == .newGroup)
        drawButton("menubar.dock.rectangle", in: layout.desktop, size: 11.5, isHovered: hit == .desktop, isOn: model.showsDesktop)
        drawButton("gearshape.fill", in: layout.settings, size: 11.5, isHovered: hit == .settings)
    }

    private func drawBoundary(under chip: CGRect?, color: TabColor?) {
        let shade = color?.visible(on: barColor) ?? quietTextColor.withAlphaComponent(0.45)
        let bottom = StripLayout.groupRowHeight
        let line = Self.groupLine
        shade.setFill()
        guard let chip else { return CGRect(x: 0, y: bottom - line, width: bounds.width, height: line).fill() }
        let outline = tabOutline(chip, inset: line / 2)
        let ends = outline.bounds
        CGRect(x: 0, y: bottom - line, width: ends.minX, height: line).fill()
        CGRect(x: ends.maxX, y: bottom - line, width: max(bounds.width - ends.maxX, 0), height: line).fill()
        barColor.setFill()
        filled(outline, downTo: bottom).fill()
        outline.lineWidth = line
        shade.setStroke()
        outline.stroke()
    }

    private func drawGap(at x: CGFloat, joining group: GroupID?) {
        let joined = model.sections.first { $0.id.group == group }?.group?.color
        let color = joined?.visible(on: barColor) ?? .controlAccentColor
        let row = CGRect(x: 0, y: StripLayout.groupRowHeight, width: bounds.width, height: StripLayout.tabRowHeight)
        let badge = CGRect(x: x - 7, y: row.midY - 7, width: 14, height: 14)
        barColor.setFill()
        NSBezierPath(ovalIn: badge.insetBy(dx: -1.5, dy: -1.5)).fill()
        color.setFill()
        NSBezierPath(roundedRect: CGRect(x: x - 1.5, y: row.minY + 1, width: 3, height: row.height - 2), xRadius: 1.5, yRadius: 1.5).fill()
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

    private func drawBackground(in frame: CGRect, isActive: Bool, isHovered: Bool) {
        if isActive {
            activeColor.setFill()
            filled(tabOutline(frame, inset: 0), downTo: frame.maxY).fill()
        } else if isHovered {
            drawHover(in: frame)
        }
    }

    private func drawHover(in frame: CGRect) {
        hoverColor.setFill()
        NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 2), xRadius: 6, yRadius: 6).fill()
    }

    private var liftedTab: Int? {
        guard let drag, drag.isMoving, case .tab(let id) = drag.item else { return nil }
        return index(of: id)
    }

    private func isDropTarget(_ section: StripSection) -> Bool {
        if drag?.path.target == .join(section.id) { return true }
        guard case .tab(let tab) = model.dropTarget, section.id != layout.shown, let index = index(of: tab) else { return false }
        return section.tabs.contains(index)
    }

    private func drawChip(_ section: StripSection, in frame: CGRect, isSelected: Bool, isHovered: Bool) {
        if isHovered && !isSelected { drawHover(in: frame) }
        if isDropTarget(section) { drawDropTarget(frame.insetBy(dx: 1, dy: 1)) }
        let area = frame.insetBy(dx: 5, dy: 0)
        guard let group = section.group else { return drawUngrouped(in: area, isSelected: isSelected) }
        let shade = group.color.visible(on: isSelected ? barColor : topRowColor)
        let showsEmoji = group.icon.map(IconCatalog.isEmoji) ?? false
        if group.name.isEmpty, !showsEmoji {
            let place = CGRect(x: area.midX - 8, y: area.midY - 8, width: 16, height: 16)
            if !drawArt(group.icon, in: place, size: 12.5, color: shade) { drawDot(in: place, size: 10, color: shade) }
        } else {
            drawPill(group, in: CGRect(x: area.minX + 2, y: area.midY - 8, width: area.width - 4, height: 16), on: isSelected ? barColor : topRowColor)
        }
    }

    private func drawUngrouped(in area: CGRect, isSelected: Bool) {
        drawLabel(TabSection.ungroupedName, in: CGRect(x: area.minX + 2, y: area.midY - 7, width: area.width - 4, height: 14),
                  color: isSelected ? textColor : quietTextColor)
    }

    private func drawLabel(_ name: String, in place: CGRect, color: NSColor) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = .center
        if !name.isEmpty { drawnNames.append(place) }
        NSAttributedString(string: name, attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: color, .paragraphStyle: style,
        ]).draw(with: place, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func drawPill(_ group: TabGroup, in pill: CGRect, on background: NSColor) {
        group.color.nsColor.setFill()
        NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
        if group.color.needsOutline(on: background) {
            group.color.visible(on: background).setStroke()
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
        drawLabel(group.name, in: place, color: textColor)
    }

    private func drawDot(in frame: CGRect, size: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: CGRect(x: frame.midX - size / 2, y: frame.midY - size / 2, width: size, height: size)).fill()
    }

    private func isHovered(_ index: Int, _ hit: StripLayout.Hit?) -> Bool { hit == .tab(index) || hit == .close(index) }

    private func arrangement(_ layout: StripLayout) -> StripLayout {
        guard let lifted = liftedTab, let drag, case .spot = drag.path.target else { return layout }
        return layout.moving(lifted, to: layout.place(moving: lifted, midX: drag.pointer.x - drag.grabOffset + drag.tabWidth / 2))
    }

    private func drawTab(_ index: Int, in frame: CGRect, layout: StripLayout, hit: StripLayout.Hit?) {
        let item = model.items[index]
        let isActive = index == model.activeIndex
        let hovered = isHovered(index, hit)
        drawBackground(in: frame, isActive: isActive, isHovered: hovered)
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
            let line = CGRect(x: frame.minX + 10, y: frame.maxY - 2, width: max(frame.width - 20, 6), height: 2)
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
        case .newGroup: onAction(.newGroup)
        case .emptyTop, .empty: break
        case .section(let index):
            drag = Drag(item: .section(model.sections[index].id), grabOffset: point.x - layout.chip(index).minX, startX: point.x, pointer: point)
        case .close(let index): pressedClose = model.items[index].tab.id
        case .tab(let index):
            let id = model.items[index].tab.id
            if event.clickCount == 2 { return beginRenaming(id) }
            drag = Drag(item: .tab(id), grabOffset: point.x - layout.tab(index)!.minX, startX: point.x, pointer: point,
                        tabWidth: layout.tabWidth)
            onAction(.select(id))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard var current = drag else { return }
        current.pointer = point(event)
        if current.item != .section(.ungrouped), hasLeft(current) { current.isMoving = true }
        drag = current
        followDraggedTab()
        hoverPoint = nil
        if isDragging { onTabsMoved() }
    }

    private func hasLeft(_ drag: Drag) -> Bool {
        if abs(drag.pointer.x - drag.startX) > 5 { return true }
        guard case .tab = drag.item else { return false }
        return StripLayout.isInGroupRow(drag.pointer)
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
                if drag.isMoving, let target = drag.path.target { onAction(.drop(id, target)) }
            case .section(let id):
                guard let index = index(of: id) else { break }
                if drag.isMoving, let group = id.group {
                    onAction(.moveGroup(group, layout.place(movingSection: index, minX: drag.pointer.x - drag.grabOffset)))
                } else if event.clickCount < 2, layout.hit(point, activeIndex: nil) == .section(index) {
                    onAction(.clickSection(id))
                }
            }
            updateToolTips()
            needsDisplay = true
        }
        hoverPoint = bounds.contains(point) ? point : nil
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return }
        switch layout.hit(point(event), activeIndex: model.activeIndex) {
        case .tab(let index), .close(let index): onAction(.close(model.items[index].tab.id))
        case .section, .newGroup, .plus, .other, .desktop, .settings, .emptyTop, .empty: break
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        endRenaming(saving: true)
        switch layout.hit(point(event), activeIndex: model.activeIndex) {
        case .tab(let index), .close(let index): onAction(.tabMenu(model.items[index].tab.id, event))
        case .section(let index):
            onAction(model.sections[index].group.map { .groupMenu($0.id, event) } ?? .emptyMenu(event))
        case .other: break
        case .newGroup, .plus, .desktop, .settings, .emptyTop, .empty: onAction(.emptyMenu(event))
        }
    }

    func middle(of section: TabSection) -> CGFloat? { index(of: section).map { layout.chip($0).midX } }

    func middle(of id: TabID) -> CGFloat {
        if id == model.other?.tab.id, let other = layout.other { return other.midX }
        return index(of: id).flatMap(layout.tab)?.midX ?? bounds.midX
    }

    func beginRenaming(_ id: TabID) {
        guard let index = index(of: id), let tab = layout.tab(index) else { return }
        var frame = layout.showsName ? nameFrame(in: tab, showsClose: false) : tab
        frame.size.width = max(frame.width, 110)
        let item = model.items[index].tab
        edit(.tab(id), item.hasOwnName ? item.name : "", placeholder: TabName.full(model.items[index].apps), in: frame)
    }

    func beginRenaming(group id: GroupID) {
        guard let index = index(of: .group(id)), let group = model.sections[index].group else { return }
        let chip = layout.chip(index)
        edit(.section(.group(id)), group.name, placeholder: "Group name",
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
            case .section(let id): if let group = id.group { onAction(.renameGroup(group, name)) }
            }
        }
        onAction(.finishedRenaming)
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

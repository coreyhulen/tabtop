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
    case reorder(TabID, Int)
    case tabMenu(TabID, NSEvent)
    case emptyMenu(NSEvent)
    case toggleDesktop
    case openSettings
}

extension TabColor {
    var nsColor: NSColor {
        switch self {
        case .gray: return .systemGray
        case .blue: return .systemBlue
        case .red: return .systemRed
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .pink: return .systemPink
        case .purple: return .systemPurple
        case .cyan: return .systemCyan
        }
    }
}

final class StripView: NSView, NSTextFieldDelegate, NSViewToolTipOwner {
    var model = StripModel() {
        didSet {
            guard model != oldValue else { return }
            updateToolTips()
            if let drag, !model.items.contains(where: { $0.tab.id == drag.tab }) { self.drag = nil }
            needsDisplay = true
        }
    }
    var onAction: (StripAction) -> Void = { _ in }
    var hoverPoint: CGPoint? { didSet { needsDisplay = true } }

    private struct Drag {
        let tab: TabID
        let grabOffset: CGFloat
        let startX: CGFloat
        var x: CGFloat
        var isMoving = false
    }
    private var drag: Drag?
    private var pressedClose: TabID?
    private var editor: NSTextField?
    private var editedTab: TabID?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var layout: StripLayout { StripLayout(width: bounds.width, count: model.items.count, hasOther: model.other != nil, height: bounds.height) }

    private func hit(_ point: CGPoint) -> StripLayout.Hit { layout.hit(point, activeIndex: model.activeIndex) }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        updateToolTips()
    }

    private func updateToolTips() {
        removeAllToolTips()
        let layout = layout
        for rect in model.items.indices.map(layout.tab) + [layout.other, layout.desktopArea, layout.settingsArea].compactMap({ $0 }) {
            addToolTip(rect, owner: self, userData: nil)
        }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        switch hit(point) {
        case .tab(let index), .close(let index): return model.items[index].tip
        case .other: return model.other?.tip ?? ""
        case .desktop: return model.showsDesktop ? "Bring Windows Back" : "Show Desktop"
        case .settings: return "Settings"
        case .plus, .empty: return ""
        }
    }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private var barColor: NSColor { isDark ? NSColor(white: 0.12, alpha: 1) : NSColor(red: 0.87, green: 0.88, blue: 0.9, alpha: 1) }
    private var activeColor: NSColor { isDark ? NSColor(white: 0.25, alpha: 1) : .white }
    private var hoverColor: NSColor { isDark ? NSColor(white: 0.18, alpha: 1) : NSColor(white: 1, alpha: 0.45) }
    private var textColor: NSColor { isDark ? NSColor(white: 0.93, alpha: 1) : NSColor(white: 0.12, alpha: 1) }
    private var quietTextColor: NSColor { isDark ? NSColor(white: 0.7, alpha: 1) : NSColor(white: 0.3, alpha: 1) }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        barColor.setFill()
        bounds.fill()
        let layout = layout
        let hit = hoverPoint.map { layout.hit($0, activeIndex: model.activeIndex) }
        let order = displayOrder(layout)

        for (slot, index) in order.enumerated() where index != model.activeIndex && !isDragged(index) {
            drawTab(index, in: layout.tab(slot), layout: layout, hit: hit)
            let next = order.indices.contains(slot + 1) ? order[slot + 1] : nil
            if next != model.activeIndex && !isHovered(index, hit) && !(next.map { isHovered($0, hit) } ?? false) {
                quietTextColor.withAlphaComponent(0.35).setFill()
                CGRect(x: layout.tab(slot).maxX - 0.5, y: layout.tab(slot).midY - 6, width: 1, height: 12).fill()
            }
        }
        if let active = model.activeIndex, let slot = order.firstIndex(of: active), !isDragged(active) {
            drawTab(active, in: layout.tab(slot), layout: layout, hit: hit)
        }
        if let drag, drag.isMoving, let index = model.items.firstIndex(where: { $0.tab.id == drag.tab }) {
            var frame = layout.tab(index)
            frame.origin.x = min(max(drag.x - drag.grabOffset, layout.desktopArea.maxX), layout.settingsArea.minX - frame.width)
            drawTab(index, in: frame, layout: layout, hit: nil)
        }
        if case .newTab = model.dropTarget { drawDropTarget(layout.plus.insetBy(dx: -2, dy: 0)) }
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
        drawButton("menubar.dock.rectangle", in: layout.desktop, size: 11.5, isHovered: hit == .desktop, isOn: model.showsDesktop)
        drawButton("gearshape.fill", in: layout.settings, size: 11.5, isHovered: hit == .settings)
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
            tabShape(frame).fill()
        } else if isHovered {
            hoverColor.setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 2), xRadius: 6, yRadius: 6).fill()
        }
    }

    private func isDragged(_ index: Int) -> Bool { drag?.isMoving == true && model.items[index].tab.id == drag?.tab }

    private func isHovered(_ index: Int, _ hit: StripLayout.Hit?) -> Bool { hit == .tab(index) || hit == .close(index) }

    private func displayOrder(_ layout: StripLayout) -> [Int] {
        var order = Array(model.items.indices)
        if let drag, drag.isMoving, let from = model.items.firstIndex(where: { $0.tab.id == drag.tab }) {
            order.remove(at: from)
            order.insert(from, at: layout.dropIndex(draggedMidX: drag.x - drag.grabOffset + layout.tabWidth / 2))
        }
        return order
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
        if showsName && editedTab != item.tab.id {
            let place = nameFrame(in: frame, showsClose: showsClose)
            let font = nameFont(isActive: isActive)
            let name = item.tab.hasOwnName ? item.tab.name : TabName.fitting(item.apps) {
                ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) <= place.width
            }
            drawName(name, in: place, isActive: isActive)
        }
        if showsClose {
            let button = layout.closeButton(index).offsetBy(dx: frame.minX - layout.tab(index).minX, dy: 0)
            drawClose(button, isHovered: hit == .close(index), isActive: isActive)
        }
        if let color = item.tab.color {
            color.nsColor.setFill()
            let line = CGRect(x: frame.minX + 10, y: frame.maxY - 2, width: max(frame.width - 20, 6), height: 2)
            NSBezierPath(roundedRect: line, xRadius: 1, yRadius: 1).fill()
        }
    }

    private func tabShape(_ frame: CGRect) -> NSBezierPath {
        let r: CGFloat = 6
        let path = NSBezierPath()
        path.move(to: CGPoint(x: frame.minX - r, y: frame.maxY))
        path.curve(to: CGPoint(x: frame.minX, y: frame.maxY - r), controlPoint1: CGPoint(x: frame.minX - r / 2, y: frame.maxY),
                   controlPoint2: CGPoint(x: frame.minX, y: frame.maxY - r / 2))
        path.line(to: CGPoint(x: frame.minX, y: frame.minY + r))
        path.curve(to: CGPoint(x: frame.minX + r, y: frame.minY), controlPoint1: CGPoint(x: frame.minX, y: frame.minY + r / 2),
                   controlPoint2: CGPoint(x: frame.minX + r / 2, y: frame.minY))
        path.line(to: CGPoint(x: frame.maxX - r, y: frame.minY))
        path.curve(to: CGPoint(x: frame.maxX, y: frame.minY + r), controlPoint1: CGPoint(x: frame.maxX - r / 2, y: frame.minY),
                   controlPoint2: CGPoint(x: frame.maxX, y: frame.minY + r / 2))
        path.line(to: CGPoint(x: frame.maxX, y: frame.maxY - r))
        path.curve(to: CGPoint(x: frame.maxX + r, y: frame.maxY), controlPoint1: CGPoint(x: frame.maxX, y: frame.maxY - r / 2),
                   controlPoint2: CGPoint(x: frame.maxX + r / 2, y: frame.maxY))
        path.close()
        return path
    }

    private func nameFrame(in frame: CGRect, showsClose: Bool) -> CGRect {
        let left = frame.minX + layout.iconInset + 19
        let right = frame.maxX - (showsClose ? layout.closeInset + 2 : 8)
        return CGRect(x: left, y: frame.midY - 7.5, width: max(right - left, 0), height: 15)
    }

    private func nameFont(isActive: Bool) -> NSFont { .systemFont(ofSize: 11.5, weight: isActive ? .medium : .regular) }

    private func drawName(_ name: String, in frame: CGRect, isActive: Bool) {
        guard frame.width > 6 else { return }
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        NSAttributedString(string: name, attributes: [
            .font: nameFont(isActive: isActive),
            .foregroundColor: isActive ? textColor : quietTextColor,
            .paragraphStyle: style,
        ]).draw(with: frame, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func drawIcon(_ item: StripModel.Item, in frame: CGRect, isActive: Bool) {
        if let name = item.tab.icon {
            drawSymbol(name, in: frame, size: 11.5, color: item.tab.color?.nsColor ?? (isActive ? textColor : quietTextColor))
        } else if let image = item.image {
            image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: isActive ? 1 : 0.85,
                       respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
        } else {
            drawSymbol("square.on.square.dashed", in: frame, size: 10.5, color: isActive ? textColor : quietTextColor)
        }
    }

    private func drawSymbol(_ name: String, in frame: CGRect, size: CGFloat, weight: NSFont.Weight = .medium, color: NSColor) {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let target = CGRect(x: frame.midX - image.size.width / 2, y: frame.midY - image.size.height / 2,
                            width: image.size.width, height: image.size.height)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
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
        case .close(let index): pressedClose = model.items[index].tab.id
        case .tab(let index):
            let id = model.items[index].tab.id
            if event.clickCount == 2 { return beginRenaming(id) }
            drag = Drag(tab: id, grabOffset: point.x - layout.tab(index).minX, startX: point.x, x: point.x)
            onAction(.select(id))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard var current = drag else { return }
        current.x = point(event).x
        if abs(current.x - current.startX) > 5 { current.isMoving = true }
        drag = current
        hoverPoint = nil
    }

    override func mouseUp(with event: NSEvent) {
        let point = point(event)
        if let id = pressedClose, case .close(let index) = layout.hit(point, activeIndex: model.activeIndex),
           model.items[index].tab.id == id { onAction(.close(id)) }
        pressedClose = nil
        if let drag, drag.isMoving {
            let index = layout.dropIndex(draggedMidX: drag.x - drag.grabOffset + layout.tabWidth / 2)
            self.drag = nil
            onAction(.reorder(drag.tab, index))
        }
        drag = nil
        hoverPoint = bounds.contains(point) ? point : nil
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else { return }
        switch layout.hit(point(event), activeIndex: model.activeIndex) {
        case .tab(let index), .close(let index): onAction(.close(model.items[index].tab.id))
        case .plus, .other, .desktop, .settings, .empty: break
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        endRenaming(saving: true)
        switch layout.hit(point(event), activeIndex: model.activeIndex) {
        case .tab(let index), .close(let index): onAction(.tabMenu(model.items[index].tab.id, event))
        case .other: break
        case .plus, .desktop, .settings, .empty: onAction(.emptyMenu(event))
        }
    }

    func beginRenaming(_ id: TabID) {
        endRenaming(saving: true)
        drag = nil
        guard let index = model.items.firstIndex(where: { $0.tab.id == id }), let panel = window as? StripPanel else { return }
        var frame = layout.showsName ? nameFrame(in: layout.tab(index), showsClose: false) : layout.tab(index)
        frame.size.width = max(frame.width, 110)
        frame.origin.x = min(frame.minX, bounds.width - frame.width - 4)
        let tab = model.items[index].tab
        let field = NSTextField(string: tab.hasOwnName ? tab.name : "")
        field.placeholderString = TabName.full(model.items[index].apps)
        field.frame = frame.insetBy(dx: -3, dy: -1)
        field.font = .systemFont(ofSize: 11.5)
        field.isBezeled = false
        field.focusRingType = .default
        field.drawsBackground = true
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.delegate = self
        editor = field
        editedTab = id
        addSubview(field)
        panel.acceptsKeys = true
        panel.makeKey()
        panel.makeFirstResponder(field)
        needsDisplay = true
    }

    func endRenaming(saving: Bool) {
        guard let field = editor, let id = editedTab else { return }
        editor = nil
        editedTab = nil
        let name = field.stringValue
        field.delegate = nil
        field.removeFromSuperview()
        (window as? StripPanel)?.releaseKeys()
        needsDisplay = true
        if saving { onAction(.rename(id, name)) }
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

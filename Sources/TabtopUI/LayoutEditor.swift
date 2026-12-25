// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI
import TileCore

final class LayoutEditor: NSPanel, NSWindowDelegate {
    let model: LayoutEditorModel
    private let onClose: () -> Void
    static let size = NSSize(width: LayoutEditorView.width, height: 568)

    override var canBecomeKey: Bool { true }

    init(model: LayoutEditorModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        title = "Edit Layout"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .ignoresCycle]
        animationBehavior = .none
        delegate = self
        let content = NSHostingView(rootView: LayoutEditorView(model: model))
        content.sizingOptions = []
        contentView = content
        model.onLeave = { [weak self] in self?.close() }
        model.announce = { [weak self] text in
            guard let self else { return }
            NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }

    static func origin(near point: CGPoint, size: CGSize, in area: CGRect) -> CGPoint {
        CGPoint(x: max(min(point.x, area.maxX - size.width), area.minX), y: max(min(point.y, area.maxY) - size.height, area.minY))
    }

    static func frame(_ wanted: CGSize, under x: CGFloat, in area: CGRect) -> CGRect {
        let size = CGSize(width: min(wanted.width, area.width), height: min(wanted.height, area.height - 8))
        let origin = Self.origin(near: CGPoint(x: (x - size.width / 2).rounded(), y: area.maxY - 4), size: size, in: area)
        return CGRect(origin: origin, size: size)
    }

    func place(under x: CGFloat, in area: CGRect) {
        let displayPicker: CGFloat = model.displays.count > 1 ? 37 : 0
        let content = CGRect(origin: .zero, size: CGSize(width: Self.size.width, height: Self.size.height + displayPicker - LayoutEditorModel.largest.height + max(model.canvas.height, 150)))
        setFrame(Self.frame(frameRect(forContentRect: content).size, under: x, in: area), display: true)
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    override func close() {
        model.saveName()
        super.close()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, event.charactersIgnoringModifiers?.lowercased() == "z", !(firstResponder is NSText) else {
            return super.performKeyEquivalent(with: event)
        }
        model.undo()
        return true
    }

    override func cancelOperation(_ sender: Any?) { model.cancel() }

    func windowWillClose(_ notification: Notification) { onClose() }
}

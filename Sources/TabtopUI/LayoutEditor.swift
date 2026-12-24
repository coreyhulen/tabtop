// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI
import TileCore

final class LayoutEditor: NSPanel, NSWindowDelegate {
    enum Answer { case save, discard, keepEditing }

    let model: LayoutEditorModel
    var ask: ((@escaping (Answer) -> Void) -> Void)?
    private var isAsking = false
    private var whenLeft: () -> Void = {}
    private var closing: (() -> Void) -> Void = { $0() }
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
        model.onCancel = { [weak self] in self?.leave() }
        model.onDiscard = { [weak self] in self?.close() }
        model.announce = { [weak self] text in
            guard let self else { return }
            NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        }
    }

    static func frame(_ wanted: CGSize, under x: CGFloat, in area: CGRect) -> CGRect {
        let size = CGSize(width: min(wanted.width, area.width), height: min(wanted.height, area.height - 8))
        let origin = ColorPicker.origin(near: CGPoint(x: (x - size.width / 2).rounded(), y: area.maxY - 4), size: size, in: area)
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

    func leave(closing: @escaping (() -> Void) -> Void = { $0() }, then next: @escaping () -> Void = {}) {
        (self.closing, whenLeft) = (closing, next)
        guard !isAsking else { return }
        guard model.hasChanges else { return finish(.discard) }
        isAsking = true
        (ask ?? askInASheet) { [weak self] answer in
            guard let self, self.isAsking else { return }
            self.isAsking = false
            self.finish(answer)
        }
    }

    private func finish(_ answer: Answer) {
        let next = whenLeft
        whenLeft = {}
        switch answer {
        case .keepEditing: return
        case .save: closing { model.done() }
        case .discard: closing { close() }
        }
        next()
    }

    private func askInASheet(_ answer: @escaping (Answer) -> Void) {
        let alert = Self.unsavedAlert(model.name.isEmpty ? model.automaticName : model.name)
        alert.beginSheetModal(for: self) { response in
            alert.window.orderOut(nil)
            let choice: Answer = response == .alertFirstButtonReturn ? .save : response == .alertThirdButtonReturn ? .discard : .keepEditing
            DispatchQueue.main.async { answer(choice) }
        }
    }

    static func unsavedAlert(_ name: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = name.isEmpty ? "Save your changes to this tab?" : "Save your changes to “\(name.shortened(to: 40))”?"
        alert.informativeText = "If you don't save, the tab stays as it was."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Keep Editing").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Don't Save").hasDestructiveAction = true
        return alert
    }

    override func close() {
        isAsking = false
        if let sheet = attachedSheet { endSheet(sheet, returnCode: .cancel) }
        super.close()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.hasChanges else { return true }
        leave()
        return false
    }

    var isKey: Bool { isKeyWindow || attachedSheet?.isKeyWindow == true }

    override func cancelOperation(_ sender: Any?) { model.cancel() }

    func windowWillClose(_ notification: Notification) { onClose() }
}

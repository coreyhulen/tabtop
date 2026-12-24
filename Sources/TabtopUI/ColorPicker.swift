// SPDX-License-Identifier: MIT

import AppKit
import TileCore

extension RGB {
    init?(_ color: NSColor) {
        guard let color = color.usingColorSpace(.sRGB) else { return nil }
        self.init(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent)
    }

    var nsColor: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

final class ColorPicker: NSObject {
    var onClose: () -> Void = {}
    private var start: RGB?
    private var picked: TabColor?
    private var change: (TabColor) -> Void = { _ in }
    private var done: (TabColor?) -> Void = { _ in }
    private var panel: NSColorPanel?
    private var closing: NSObjectProtocol?

    deinit { closing.map(NotificationCenter.default.removeObserver) }

    var isKey: Bool { panel?.isKeyWindow ?? false }

    func begin(from color: TabColor?, change: @escaping (TabColor) -> Void, done: @escaping (TabColor?) -> Void) {
        finish()
        start = color.flatMap { RGB($0.nsColor) }
        self.change = change
        self.done = done
    }

    func update(to color: NSColor) {
        guard let rgb = RGB(color), rgb != start || picked != nil else { return }
        let new = TabColor(custom: rgb)
        guard new != picked else { return }
        picked = new
        change(new)
    }

    func finish() {
        let (finished, last) = (done, picked)
        change = { _ in }
        done = { _ in }
        picked = nil
        finished(last)
    }

    func show(near point: CGPoint, in area: CGRect?) {
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .ignoresCycle]
        if let start { panel.color = start.nsColor }
        start = RGB(panel.color)
        panel.setTarget(self)
        panel.setAction(#selector(colorChanged))
        if closing == nil {
            closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: nil) { [weak self] _ in
                self?.finish()
                self?.onClose()
            }
        }
        self.panel = panel
        if let area { panel.setFrameOrigin(Self.origin(near: point, size: panel.frame.size, in: area)) }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    static func origin(near point: CGPoint, size: CGSize, in area: CGRect) -> CGPoint {
        CGPoint(x: max(min(point.x, area.maxX - size.width), area.minX), y: max(min(point.y, area.maxY) - size.height, area.minY))
    }

    func close() { if panel?.isVisible == true { panel?.close() } }

    @objc private func colorChanged(_ sender: NSColorPanel) { update(to: sender.color) }
}

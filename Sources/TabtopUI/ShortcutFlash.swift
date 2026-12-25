// SPDX-License-Identifier: MIT

import AppKit
import TileCore

final class ShortcutFlash: NSPanel {
    static let visibleTime = 0.3
    private static let fadeIn = 0.04
    private static let fadeOut = 0.1

    var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    let keys = ShortcutKeysView()
    private var pendingEnd: DispatchWorkItem?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        ignoresMouseEvents = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        contentView = keys
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    static func frame(_ size: CGSize, in screen: CGRect) -> CGRect {
        CGRect(x: (screen.midX - size.width / 2).rounded(), y: (screen.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    func flash(_ shortcuts: [Shortcut], in screen: CGRect, for time: Double = visibleTime) {
        pendingEnd?.cancel()
        keys.shortcuts = shortcuts
        setFrame(Self.frame(keys.fittingSize, in: screen), display: true)
        alphaValue = reducesMotion() ? 1 : 0
        orderFrontRegardless()
        fade(to: 1, in: Self.fadeIn)
        schedule(after: time) { [weak self] in
            guard let self else { return }
            let fading = self.reducesMotion() ? 0 : Self.fadeOut
            self.fade(to: 0, in: fading)
            self.schedule(after: fading) { [weak self] in self?.end() }
        }
    }

    func end() {
        pendingEnd?.cancel()
        pendingEnd = nil
        orderOut(nil)
    }

    private func schedule(after time: Double, _ run: @escaping () -> Void) {
        let work = DispatchWorkItem(block: run)
        pendingEnd = work
        DispatchQueue.main.asyncAfter(deadline: .now() + time, execute: work)
    }

    private func fade(to alpha: CGFloat, in time: Double) {
        guard !reducesMotion() else { return }
        NSAnimationContext.runAnimationGroup {
            $0.duration = time
            animator().alphaValue = alpha
        }
    }
}

final class ShortcutKeysView: NSView {
    private struct Piece {
        let text: NSAttributedString
        let isKey: Bool
        let frame: CGRect
    }

    private static let margin: CGFloat = 24
    private static let keySize: CGFloat = 80
    private static let gap: CGFloat = 12

    var shortcuts: [Shortcut] = [] { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    var steps: [[String]] {
        shortcuts.enumerated().map { index, shortcut in index == 0 ? shortcut.keys : shortcut.keys.suffix(1) }
    }

    private var pieces: [Piece] {
        var x = Self.margin
        var pieces: [Piece] = []
        func add(_ text: String, isKey: Bool) {
            let text = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: isKey ? 46 : 26, weight: isKey ? .semibold : .regular),
                .foregroundColor: NSColor.white,
            ])
            let width = isKey ? max(text.size().width.rounded(.up) + 36, Self.keySize) : text.size().width.rounded(.up) + 8
            pieces.append(Piece(text: text, isKey: isKey, frame: CGRect(x: x, y: Self.margin, width: width, height: Self.keySize)))
            x += width + Self.gap
        }
        for (index, step) in steps.enumerated() {
            if index > 0 { add("then", isKey: false) }
            step.forEach { add($0, isKey: true) }
        }
        return pieces
    }

    override var fittingSize: NSSize {
        CGSize(width: (pieces.last?.frame.maxX ?? Self.margin) + Self.margin, height: Self.keySize + Self.margin * 2)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: 0.5).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 28, yRadius: 28).fill()
        for piece in pieces {
            if piece.isKey { drawKey(piece.frame) }
            let size = piece.text.size()
            piece.text.draw(at: CGPoint(x: piece.frame.midX - size.width / 2, y: piece.frame.midY - size.height / 2))
        }
    }

    private func drawKey(_ frame: CGRect) {
        let shape = NSBezierPath(roundedRect: frame.insetBy(dx: 1, dy: 1), xRadius: 16, yRadius: 16)
        NSColor(white: 1, alpha: 0.12).setFill()
        shape.fill()
        shape.lineWidth = 2
        NSColor(white: 1, alpha: 0.5).setStroke()
        shape.stroke()
    }
}

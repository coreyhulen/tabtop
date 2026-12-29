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

    func flash(_ shortcut: Shortcut, in screen: CGRect, for time: Double = visibleTime) {
        pendingEnd?.cancel()
        keys.shortcut = shortcut
        keys.fit(in: screen.width)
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
        let frame: CGRect
    }

    private static let margin: CGFloat = 48
    private static let keySize: CGFloat = 160
    private static let gap: CGFloat = 24
    private static let widestShare: CGFloat = 0.9

    var shortcut: Shortcut? { didSet { needsDisplay = true } }
    private var scale: CGFloat = 1 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    private var pieces: [Piece] {
        var x = Self.margin
        return (shortcut?.keys ?? []).map { key in
            let text = NSAttributedString(string: key, attributes: [.font: NSFont.systemFont(ofSize: 92, weight: .semibold), .foregroundColor: NSColor.white])
            let width = max(text.size().width.rounded(.up) + 72, Self.keySize)
            defer { x += width + Self.gap }
            return Piece(text: text, frame: CGRect(x: x, y: Self.margin, width: width, height: Self.keySize))
        }
    }

    private var fullSize: CGSize {
        CGSize(width: (pieces.last?.frame.maxX ?? Self.margin) + Self.margin, height: Self.keySize + Self.margin * 2)
    }

    override var fittingSize: NSSize { CGSize(width: fullSize.width * scale, height: fullSize.height * scale) }

    func fit(in width: CGFloat) { scale = min(1, width * Self.widestShare / fullSize.width) }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = NSAffineTransform()
        transform.scale(by: scale)
        transform.concat()
        NSColor(white: 0, alpha: 0.5).setFill()
        NSBezierPath(roundedRect: CGRect(origin: .zero, size: fullSize), xRadius: 56, yRadius: 56).fill()
        for piece in pieces {
            drawKey(piece.frame)
            let size = piece.text.size()
            piece.text.draw(at: CGPoint(x: piece.frame.midX - size.width / 2, y: piece.frame.midY - size.height / 2))
        }
    }

    private func drawKey(_ frame: CGRect) {
        let shape = NSBezierPath(roundedRect: frame.insetBy(dx: 2, dy: 2), xRadius: 32, yRadius: 32)
        NSColor(white: 1, alpha: 0.12).setFill()
        shape.fill()
        shape.lineWidth = 4
        NSColor(white: 1, alpha: 0.5).setStroke()
        shape.stroke()
    }
}

// SPDX-License-Identifier: MIT

import AppKit
import TileCore

final class ShortcutFlash: NSPanel {
    static let visibleTime = 1.5
    private static let fadeIn = 0.12
    private static let fadeOut = 0.25
    private static let gapBelowStrip: CGFloat = 6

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
        hasShadow = true
        animationBehavior = .none
        contentView = keys
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    static func frame(_ size: CGSize, under middle: CGFloat, of strip: CGRect) -> CGRect {
        let x = min(max(strip.minX + middle - size.width / 2, strip.minX + gapBelowStrip), strip.maxX - size.width - gapBelowStrip)
        return CGRect(origin: CGPoint(x: x.rounded(), y: strip.minY - gapBelowStrip - size.height), size: size)
    }

    func prepare(_ shortcuts: [Shortcut]) { keys.shortcuts = shortcuts }

    func place(under middle: CGFloat, of strip: CGRect) {
        let place = Self.frame(keys.fittingSize, under: middle, of: strip)
        if frame != place { setFrame(place, display: true) }
    }

    func flash(for time: Double = visibleTime, onEnd: @escaping () -> Void = {}) {
        pendingEnd?.cancel()
        alphaValue = reducesMotion() ? 1 : 0
        orderFrontRegardless()
        invalidateShadow()
        fade(to: 1, in: Self.fadeIn)
        schedule(after: time) { [weak self] in
            guard let self else { return }
            let fading = self.reducesMotion() ? 0 : Self.fadeOut
            self.fade(to: 0, in: fading)
            self.schedule(after: fading) { [weak self] in
                self?.end()
                onEnd()
            }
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

    private static let margin: CGFloat = 7
    private static let keySize: CGFloat = 24

    var shortcuts: [Shortcut] = [] { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }

    var steps: [[String]] {
        shortcuts.enumerated().map { index, shortcut in index == 0 ? shortcut.keys : shortcut.keys.suffix(1) }
    }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private var textColor: NSColor { NSColor(white: isDark ? 0.95 : 0.12, alpha: 1) }

    private var pieces: [Piece] {
        var x = Self.margin
        var pieces: [Piece] = []
        func add(_ text: String, isKey: Bool) {
            let text = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: isKey ? 14 : 11.5, weight: isKey ? .semibold : .regular),
                .foregroundColor: isKey ? textColor : textColor.withAlphaComponent(0.7),
            ])
            let width = isKey ? max(text.size().width.rounded(.up) + 12, Self.keySize) : text.size().width.rounded(.up) + 4
            pieces.append(Piece(text: text, isKey: isKey, frame: CGRect(x: x, y: Self.margin, width: width, height: Self.keySize)))
            x += width + 4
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
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        NSColor(white: isDark ? 0.17 : 0.97, alpha: 1).setFill()
        shape.fill()
        NSColor(white: isDark ? 1 : 0, alpha: 0.18).setStroke()
        shape.stroke()
        for piece in pieces {
            if piece.isKey { drawKey(piece.frame) }
            let size = piece.text.size()
            piece.text.draw(at: CGPoint(x: piece.frame.midX - size.width / 2, y: piece.frame.midY - size.height / 2))
        }
    }

    private func drawKey(_ frame: CGRect) {
        NSColor(white: isDark ? 0.08 : 0.68, alpha: 1).setFill()
        NSBezierPath(roundedRect: frame, xRadius: 5, yRadius: 5).fill()
        NSColor(white: isDark ? 0.32 : 1, alpha: 1).setFill()
        NSBezierPath(roundedRect: CGRect(x: frame.minX + 0.5, y: frame.minY + 0.5, width: frame.width - 1, height: frame.height - 2.5), xRadius: 4.5, yRadius: 4.5).fill()
    }
}

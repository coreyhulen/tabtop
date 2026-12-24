// SPDX-License-Identifier: MIT

import AppKit
import TileCore

final class StripPanel: NSPanel {
    var acceptsKeys = false
    let strip = StripView()

    override var canBecomeKey: Bool { acceptsKeys }
    override var canBecomeMain: Bool { false }

    init(frame: CGRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        hasShadow = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        allowsToolTipsWhenApplicationIsInactive = true
        strip.frame = CGRect(origin: .zero, size: frame.size)
        strip.autoresizingMask = [.width, .height]
        strip.wantsLayer = true
        strip.layerContentsRedrawPolicy = .onSetNeedsDisplay
        contentView = strip
    }

    func releaseKeys() {
        guard acceptsKeys else { return }
        acceptsKeys = false
        orderOut(nil)
        orderFrontRegardless()
    }

    func show(_ model: StripModel) {
        guard strip.model != model else { return }
        strip.model = model
        strip.displayIfNeeded()
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

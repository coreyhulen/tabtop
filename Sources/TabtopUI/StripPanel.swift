// SPDX-License-Identifier: MIT

import AppKit
import TileCore

final class StripPanel: NSPanel {
    var acceptsKeys = false
    let strip = StripView()
    private var nameCover = NameCover()
    private var pendingSettle: DispatchWorkItem?

    var hidesNames = false {
        didSet {
            guard hidesNames != oldValue else { return }
            if hidesNames { return coverNames() }
            CaptureCover.cover([], of: self)
            sharingType = .readOnly
        }
    }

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
        strip.onNamesDrawn = { [weak self] in self?.drew(names: $0) }
    }

    private func drew(names: [CGRect]) {
        guard nameCover.drew(names) else { return }
        coverNames()
        settleSoon()
    }

    private func coverNames() {
        if hidesNames, !CaptureCover.cover(nameCover.covered, of: self) { sharingType = .none }
    }

    private func settleSoon() {
        guard pendingSettle == nil else { return }
        let settle = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingSettle = nil
            if self.nameCover.settle() { self.settleSoon() }
            self.coverNames()
        }
        pendingSettle = settle
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: settle)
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

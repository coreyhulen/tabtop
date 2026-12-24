// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI
import TileCore

struct SizeMemory {
    let load: () -> NSSize?
    let save: (NSSize) -> Void

    private static let key = "SettingsWindowSize"
    static let real = SizeMemory(load: { UserDefaults.standard.string(forKey: key).map(NSSizeFromString) },
                                 save: { UserDefaults.standard.set(NSStringFromSize($0), forKey: key) })
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    let model: SettingsModel
    let window: NSWindow
    private let onClose: () -> Void
    private let sizes: SizeMemory
    private var area: CGRect?
    static let size = NSSize(width: 760, height: 520)
    static let smallest = NSSize(width: 700, height: 360)

    static func sections(_ model: SettingsModel) -> [(name: String, symbol: String, view: AnyView)] {
        SettingsSection.allCases.map { section in
            switch section {
            case .general: return (section.title, "gearshape", AnyView(GeneralSettings(model: model)))
            case .layout: return (section.title, "rectangle.split.3x1", AnyView(LayoutSettings(model: model)))
            case .apps: return (section.title, "square.grid.2x2", AnyView(AppSettings(model: model)))
            case .shortcuts: return (section.title, "command", AnyView(ShortcutSettings(model: model)))
            case .ai: return (section.title, "sparkles", AnyView(AISettings(model: model)))
            case .about: return (section.title, "info.circle", AnyView(AboutSettings(model: model)))
            }
        }
    }

    func select(_ section: SettingsSection) {
        (window.contentViewController as? NSTabViewController)?.selectedTabViewItemIndex = SettingsSection.allCases.firstIndex(of: section)!
    }

    init(model: SettingsModel, sizes: SizeMemory = .real, onClose: @escaping () -> Void) {
        self.sizes = sizes
        self.model = model
        self.onClose = onClose
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for section in Self.sections(model) {
            let content = NSHostingController(rootView: section.view.frame(maxWidth: .infinity, maxHeight: .infinity))
            content.sizingOptions = []
            content.title = section.name
            let item = NSTabViewItem(viewController: content)
            item.label = section.name
            item.image = NSImage(systemSymbolName: section.symbol, accessibilityDescription: section.name)
            tabs.addTabViewItem(item)
        }
        window = NSWindow(contentViewController: tabs)
        super.init()
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .preference
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace]
        window.isReleasedWhenClosed = false
        window.contentMinSize = Self.smallest
        window.setContentSize(Self.size)
        window.delegate = self
        model.panels = .attached { [weak self] in self?.window }
    }

    var isKey: Bool {
        var shown: NSWindow? = window
        while let current = shown {
            if current.isKeyWindow { return true }
            shown = current.attachedSheet
        }
        return false
    }

    static func fitted(_ wanted: CGSize, in area: CGRect) -> CGRect {
        let size = CGSize(width: min(wanted.width, area.width - 24), height: min(wanted.height, area.height - 24))
        return CGRect(x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(), width: size.width, height: size.height)
    }

    func place(in area: CGRect) {
        self.area = area
        let content = CGRect(origin: .zero, size: sizes.load() ?? Self.size)
        window.setFrame(Self.fitted(window.frameRect(forContentRect: content).size, in: area), display: false)
    }

    func keep(in area: CGRect) {
        self.area = area
        guard !area.contains(window.frame) else { return }
        var frame = window.frame
        frame.size = CGSize(width: min(frame.width, area.width), height: min(frame.height, area.height))
        frame.origin.x = min(max(frame.minX, area.minX), area.maxX - frame.width)
        frame.origin.y = min(max(frame.minY, area.minY), area.maxY - frame.height)
        window.setFrame(frame, display: true)
    }

    var screen: NSScreen? { window.screen }

    func show(on screen: NSScreen?, below strip: CGFloat) {
        if let area = screen?.area(below: strip), !window.isVisible || window.screen != screen { place(in: area) }
        NSApp.activate(ignoringOtherApps: true)
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    func windowDidEndLiveResize(_ notification: Notification) { sizes.save(window.contentRect(forFrameRect: window.frame).size) }
    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame: NSRect) -> NSRect { area ?? defaultFrame }

    func windowDidBecomeKey(_ notification: Notification) { model.refreshStatus() }
    func windowDidResignKey(_ notification: Notification) { model.stopRecording() }

    func windowWillClose(_ notification: Notification) {
        model.stopRecording()
        onClose()
    }
}

extension NSScreen {
    func area(below strip: CGFloat) -> CGRect {
        CGRect(x: visibleFrame.minX, y: visibleFrame.minY, width: visibleFrame.width, height: visibleFrame.height - strip)
    }
}

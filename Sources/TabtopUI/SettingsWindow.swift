import AppKit
import SwiftUI

final class SettingsWindow: NSObject, NSWindowDelegate {
    let model: SettingsModel
    private let window: NSWindow
    private let onClose: () -> Void
    static let size = NSSize(width: 700, height: 460)

    static func sections(_ model: SettingsModel) -> [(name: String, symbol: String, view: AnyView)] {
        [("General", "gearshape", AnyView(GeneralSettings(model: model))),
         ("Layout", "rectangle.split.3x1", AnyView(LayoutSettings(model: model))),
         ("Apps", "square.grid.2x2", AnyView(AppSettings(model: model))),
         ("Shortcuts", "command", AnyView(ShortcutSettings(model: model))),
         ("About", "info.circle", AnyView(AboutSettings(model: model)))]
    }

    init(model: SettingsModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for section in Self.sections(model) {
            let content = NSHostingController(rootView: section.view.frame(width: Self.size.width, height: Self.size.height))
            content.title = section.name
            let item = NSTabViewItem(viewController: content)
            item.label = section.name
            item.image = NSImage(systemSymbolName: section.symbol, accessibilityDescription: section.name)
            tabs.addTabViewItem(item)
        }
        window = NSWindow(contentViewController: tabs)
        super.init()
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace]
        window.isReleasedWhenClosed = false
        window.delegate = self
    }

    var isKey: Bool { window.isKeyWindow }

    func show(on screen: NSScreen?) {
        if let area = screen?.visibleFrame, !window.isVisible || window.screen != screen {
            window.setFrameOrigin(CGPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
        }
        NSApp.activate(ignoringOtherApps: true)
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    func windowDidBecomeKey(_ notification: Notification) { model.refreshStatus() }
    func windowDidResignKey(_ notification: Notification) { model.stopRecording() }

    func windowWillClose(_ notification: Notification) {
        model.stopRecording()
        onClose()
    }
}

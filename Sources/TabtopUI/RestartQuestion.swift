// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI

struct RestartCheck {
    private static let key = "LastMacStart"
    var start: () -> String? = RestartCheck.currentStart
    var load: () -> String? = { UserDefaults.standard.string(forKey: RestartCheck.key) }
    var save: (String) -> Void = { UserDefaults.standard.set($0, forKey: RestartCheck.key) }

    static func currentStart() -> String? {
        let name = "kern.bootsessionuuid"
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var text = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &text, &size, nil, 0) == 0 else { return nil }
        return String(decoding: text.prefix { $0 != 0 }, as: UTF8.self)
    }

    func isFirstSinceRestart() -> Bool {
        guard let now = start(), case let last = load(), last != now else { return false }
        save(now)
        return last != nil
    }
}

struct RestartApp: Equatable, Identifiable {
    let id: String
    let name: String
    let icon: NSImage?
    let tabs: String
}

final class RestartModel: ObservableObject {
    @Published var apps: [RestartApp]
    init(apps: [RestartApp]) { self.apps = apps }
}

struct RestartView: View {
    static let rowHeight: CGFloat = 28
    static let mostRows = 8
    @ObservedObject var model: RestartModel
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.apps.count == 1 ? "Open your app again?" : "Open your apps again?").font(.headline)
            Text(model.apps.count == 1 ? "Your Mac restarted. This app opens in the tab you chose for it." : "Your Mac restarted. These apps open in the tabs you chose for them.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 0) { ForEach(model.apps, content: row) }.padding(.trailing, model.apps.count > Self.mostRows ? 12 : 0)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(model.apps.count, Self.mostRows)) * Self.rowHeight)
            HStack {
                Spacer()
                Button("Not Now", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button(model.apps.count == 1 ? "Open App" : "Open \(model.apps.count) Apps", action: open).keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 380)
    }

    private func row(_ app: RestartApp) -> some View {
        HStack(spacing: 8) {
            (app.icon.map(Image.init(nsImage:)) ?? Image(systemName: "macwindow")).resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true)
            Text(app.name).lineLimit(1).truncationMode(.middle).layoutPriority(1)
            Spacer(minLength: 8)
            Text(app.tabs).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
        }.frame(height: Self.rowHeight).accessibilityElement(children: .combine)
    }
}

final class RestartQuestion: NSPanel, NSWindowDelegate {
    let model: RestartModel
    private let onClose: () -> Void

    override var canBecomeKey: Bool { true }

    init(apps: [RestartApp], open: @escaping () -> Void, onClose: @escaping () -> Void) {
        model = RestartModel(apps: apps)
        self.onClose = onClose
        super.init(contentRect: CGRect(x: 0, y: 0, width: 380, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: true)
        title = "Tabtop"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace]
        delegate = self
        let content = NSHostingView(rootView: RestartView(model: model, open: { [weak self] in
            self?.close()
            open()
        }, close: { [weak self] in self?.close() }))
        contentView = content
        setContentSize(content.fittingSize)
    }

    func update(_ apps: [RestartApp]) {
        guard apps != model.apps else { return }
        if apps.isEmpty { return close() }
        model.apps = apps
    }

    func show(on screen: NSScreen?) {
        if let area = screen?.visibleFrame {
            setFrameOrigin(CGPoint(x: (area.midX - frame.width / 2).rounded(), y: (area.midY - frame.height / 2).rounded()))
        } else {
            center()
        }
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { onClose() }
}

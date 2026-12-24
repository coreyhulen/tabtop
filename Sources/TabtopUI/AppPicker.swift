// SPDX-License-Identifier: MIT

import AppKit
import TileCore

struct InstalledApp {
    let url: URL
    let name: String
    let bundleID: String

    static func findAll() -> [InstalledApp] {
        let folders = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
                       NSHomeDirectory() + "/Applications", "/System/Library/CoreServices/Finder.app/.."]
        var seen: Set<String> = []
        return folders.flatMap { folder -> [InstalledApp] in
            let urls = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder).standardizedFileURL,
                                                                     includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            return urls.filter { $0.pathExtension == "app" }.compactMap { url in
                if folder.hasSuffix("..") && url.lastPathComponent != "Finder.app" { return nil }
                guard let id = Bundle(url: url)?.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return InstalledApp(url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: id)
            }
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func matching(_ text: String, in apps: [InstalledApp]) -> [InstalledApp] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return apps }
        let starts = apps.filter { $0.name.range(of: text, options: [.caseInsensitive, .anchored]) != nil }
        let contains = apps.filter { app in
            app.name.localizedCaseInsensitiveContains(text) && !starts.contains { $0.bundleID == app.bundleID }
        }
        return starts + contains
    }
}

final class AppPicker: NSPanel, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    var onPick: (InstalledApp) -> Void = { _ in }
    private var apps: [InstalledApp] = []
    private var shown: [InstalledApp] = []
    private let search = NSSearchField()
    private let table = NSTableView()

    override var canBecomeKey: Bool { true }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 380, height: 420), styleMask: [.titled, .closable, .fullSizeContentView],
                   backing: .buffered, defer: true)
        title = "Open an App in This Tab"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .normal
        collectionBehavior = [.moveToActiveSpace, .ignoresCycle]
        animationBehavior = .none

        search.placeholderString = "Search apps"
        search.delegate = self
        table.headerView = nil
        table.rowHeight = 30
        table.style = .inset
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app")))
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(pickClicked)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false

        let content = NSView()
        for view in [search, scroll] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        contentView = content
        let guide = contentLayoutGuide as! NSLayoutGuide
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
            search.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            search.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = InstalledApp.findAll()
            DispatchQueue.main.async { self?.setApps(found) }
        }
    }

    func setApps(_ found: [InstalledApp]) {
        apps = found
        filter()
    }

    func present(on screen: NSScreen) {
        search.stringValue = ""
        filter()
        let area = screen.visibleFrame
        setFrameOrigin(CGPoint(x: area.midX - frame.width / 2, y: area.midY - frame.height / 2))
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(search)
    }

    private func filter() {
        shown = InstalledApp.matching(search.stringValue, in: apps)
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
    }

    @objc private func pickClicked() { pick(table.clickedRow) }

    private func pick(_ row: Int) {
        guard shown.indices.contains(row) else { return }
        let app = shown[row]
        orderOut(nil)
        onPick(app)
    }

    func controlTextDidChange(_ notification: Notification) { filter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        func step(_ offset: Int) {
            let row = min(max(table.selectedRow + offset, 0), shown.count - 1)
            guard row >= 0 else { return }
            table.selectRowIndexes([row], byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
        switch selector {
        case #selector(NSResponder.moveDown(_:)): step(1)
        case #selector(NSResponder.moveUp(_:)): step(-1)
        case #selector(NSResponder.insertNewline(_:)): pick(table.selectedRow)
        case #selector(NSResponder.cancelOperation(_:)): orderOut(nil)
        default: return false
        }
        return true
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: shown[row].url.path))
        let label = NSTextField(labelWithString: shown[row].name)
        label.lineBreakMode = .byTruncatingTail
        let stack = NSStackView(views: [icon, label])
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 20), icon.heightAnchor.constraint(equalToConstant: 20),
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

import AppKit
import ApplicationServices
import TileCore
import TileEngine

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var manager: WindowManager?
    private var panels: [DisplayID: StripPanel] = [:]
    private var picker: AppPicker?
    private var hotKeys: HotKeys?
    private var statusItem: NSStatusItem?
    private var blocker: NSWindow?
    private var blockedBy: Blocker?
    private var signals: [DispatchSourceSignal] = []
    private var saveFailed = false
    private var lookedUp: [String: (name: String, icon: NSImage?)] = [:]

    private enum Blocker { case permission, aeroSpace }

    public override init() { super.init() }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let twins = NSRunningApplication.runningApplications(withBundleIdentifier: Engine.appBundleID)
        if twins.contains(where: { $0.processIdentifier != getpid() }) { exit(0) }
        addStatusItem()
        catchSignals()
        watchForUnblocking()
        startWhenAllowed()
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        stopManaging()
        return .terminateNow
    }

    private func catchSignals() {
        signals = [SIGINT, SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                self?.stopManaging()
                exit(0)
            }
            source.resume()
            return source
        }
    }

    private func watchForUnblocking() {
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.accessibility.api"),
                                                            object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.startWhenAllowed() }
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if self?.blockedBy != nil || app?.bundleIdentifier == Engine.aeroSpaceBundleID { self?.startWhenAllowed() }
            }
        }
    }

    private func startWhenAllowed() {
        if !Engine.isTrusted { return block(.permission) }
        if Engine.isAeroSpaceRunning {
            stopManaging()
            return block(.aeroSpace)
        }
        blockedBy = nil
        blocker?.orderOut(nil)
        blocker = nil
        if manager == nil && !NSScreen.screens.isEmpty { startManaging() }
    }

    private func startManaging() {
        let manager = WindowManager(store: StateStore())
        self.manager = manager
        manager.onChange = { [weak self] in self?.updateStrips() }
        manager.onDisplaysChanged = { [weak self] in self?.placeStrips() }
        manager.onEmptyTab = { [weak self] in self?.showPicker(for: $0) }
        manager.onSaveFailure = { [weak self] _ in self?.saveFailed = true }
        let hotKeys = HotKeys { [weak self] in self?.press($0) }
        self.hotKeys = hotKeys
        if !hotKeys.failed.isEmpty {
            log.error("Shortcuts that could not be registered: \(hotKeys.failed.joined(separator: ", "), privacy: .public)")
        }
        placeStrips()
        manager.start()
    }

    private func stopManaging() {
        guard let manager else { return }
        self.manager = nil
        hotKeys = nil
        picker?.orderOut(nil)
        panels.values.forEach { $0.orderOut(nil) }
        panels = [:]
        manager.stopAndRestoreWindows()
    }

    private func block(_ reason: Blocker) {
        guard blockedBy != reason else { return }
        blockedBy = reason
        blocker?.orderOut(nil)
        let window = BlockerWindow.make(
            title: reason == .permission ? "Tabtop Needs Your Permission" : "Quit AeroSpace First",
            text: reason == .permission
                ? "Tabtop moves other apps' windows, so macOS asks you to allow it under Accessibility. "
                    + "Turn on Tabtop in the list and it carries on by itself."
                : "AeroSpace and Tabtop would fight over your windows. Tabtop starts as soon as AeroSpace quits.",
            button: reason == .permission ? "Open Accessibility Settings" : nil
        ) {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        blocker = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func screen(for display: DisplayID) -> NSScreen? {
        NSScreen.screens.first { Engine.displayID(of: $0) == display }
    }

    private func placeStrips() {
        guard let manager else { return }
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        let displays = manager.desk.displays
        for (id, panel) in panels where !displays.contains(where: { $0.id == id }) {
            panel.orderOut(nil)
            panels[id] = nil
        }
        for display in displays {
            let frame = CGRect(x: display.bounds.minX, y: primaryHeight - display.usable.minY,
                               width: display.bounds.width, height: StripLayout.height)
            let panel = panels[display.id] ?? StripPanel(frame: frame)
            panels[display.id] = panel
            panel.strip.onAction = { [weak self] in self?.perform($0, on: display.id) }
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
        }
        updateStrips()
    }

    private func updateStrips() {
        guard let manager else { return }
        for strip in manager.desk.workspaces.strips {
            let workspaces = manager.desk.workspaces
            let other = workspaces.showsOther(on: strip.display) ? workspaces.other(on: strip.display) : nil
            panels[strip.display]?.show(StripModel(
                items: strip.tabs.map(item), activeIndex: strip.activeIndex, other: other.map(item),
                isOtherActive: other?.id == strip.activeID, showsDesktop: workspaces.desktops.contains(strip.display)))
        }
        CATransaction.flush()
    }

    private func item(for tab: Tab) -> StripModel.Item {
        guard let manager else { return StripModel.Item(tab: tab, apps: [], image: nil) }
        let (apps, isOpen) = manager.appNames(for: tab.id)
        var image: NSImage?
        if tab.icon == nil { image = tab.hasOwnName && isOpen ? manager.appIcon(for: tab.id) : apps.first.flatMap { look(of: $0).icon } }
        return StripModel.Item(tab: tab, apps: apps.map { TabName.short(look(of: $0).name) }, image: image)
    }

    private func look(of bundleID: String) -> (name: String, icon: NSImage?) {
        if let running = manager?.runningApp(bundleID) { return running }
        if let known = lookedUp[bundleID] { return known }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let found = (url?.deletingPathExtension().lastPathComponent ?? bundleID, url.map { NSWorkspace.shared.icon(forFile: $0.path) })
        lookedUp[bundleID] = found
        return found
    }

    private func title(of tab: Tab) -> String { tab.hasOwnName ? tab.name : TabName.full(item(for: tab).apps) }

    private func perform(_ action: StripAction, on display: DisplayID) {
        guard let manager else { return }
        switch action {
        case .select(let id): manager.act("click") { $0.workspaces.select(id) }
        case .close(let id): manager.act("close tab") { $0.workspaces.close(id) }
        case .newTab: manager.act("new tab") { $0.workspaces.addTab(on: display) }
        case .rename(let id, let name): manager.act("rename") { $0.workspaces.rename(id, to: name) }
        case .finishedRenaming: manager.act("rename", alwaysFocus: true) { _ in }
        case .reorder(let id, let index): manager.act("reorder") { $0.workspaces.reorder(id, to: index) }
        case .toggleDesktop: manager.act("desktop") { $0.toggleDesktop(on: display) }
        case .tabMenu(let id, let event): showTabMenu(id, event, on: display)
        case .emptyMenu(let event): showEmptyMenu(event, on: display)
        }
    }

    private func press(_ action: HotKeyAction) {
        guard let manager else { return }
        let workspaces = manager.desk.workspaces
        guard let strip = workspaces.focusedStrip, case let active = strip.activeID else { return }
        func select(_ id: TabID?, _ trigger: String) {
            if let id { manager.act(trigger) { $0.workspaces.select(id) } }
        }
        switch action {
        case .goTo(let position): select(workspaces.tabAt(position: position), "shortcut")
        case .last: select(workspaces.lastTab, "shortcut")
        case .next: select(workspaces.tab(offsetFromActive: 1), "shortcut")
        case .previous: select(workspaces.tab(offsetFromActive: -1), "shortcut")
        case .newTab: manager.act("new tab") { $0.workspaces.addTab() }
        case .closeTab: manager.act("close tab") { $0.workspaces.close(active) }
        case .reopen: manager.act("reopen") { $0.workspaces.reopen() }
        case .moveRight: manager.act("reorder") { $0.workspaces.nudge(active, by: 1) }
        case .moveLeft: manager.act("reorder") { $0.workspaces.nudge(active, by: -1) }
        case .desktop: manager.act("desktop") { $0.toggleDesktop(on: strip.display) }
        case .maximize: manager.act("maximize", alwaysFocus: true) { $0.toggleMaximized() }
        case .float: manager.act("float", alwaysFocus: true) { $0.toggleFloating() }
        case .nextLayout: manager.act("layout") { $0.setLayout(workspaces.layout(of: active).kind.next, of: active) }
        case .evenOut: manager.act("even out") { $0.evenOut(active) }
        case .focus(let side): manager.act("focus", alwaysFocus: true) { $0.focusNeighbor(on: side) }
        case .swap(let side): manager.act("swap") { $0.swapNeighbor(on: side) }
        case .send(let position): manager.sendFocusedWindow(toTabAt: position)
        }
    }

    private func menuApps(including workspaces: Workspaces) -> [MenuApp] {
        var names: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier { names[id] = app.localizedName ?? id }
        }
        for id in Array(workspaces.appRules.keys) + workspaces.slottedApps + workspaces.titleRules.map(\.bundleID) where names[id] == nil {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            names[id] = url?.deletingPathExtension().lastPathComponent ?? id
        }
        names[Workspaces.finder] = nil
        return names.map { MenuApp(bundleID: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func showTabMenu(_ id: TabID, _ event: NSEvent, on display: DisplayID) {
        guard let manager, let tab = manager.desk.workspaces.tab(id), let strip = panels[display]?.strip else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let current = front.flatMap { app -> MenuApp? in
            guard let bundleID = app.bundleIdentifier, bundleID != Engine.appBundleID, bundleID != Workspaces.finder,
                  app.activationPolicy == .regular else { return nil }
            let focused = manager.desk.focused.flatMap { manager.desk.records[$0]?.info.pid == app.processIdentifier ? $0 : nil }
            return MenuApp(bundleID: bundleID, name: app.localizedName ?? bundleID, window: focused ?? manager.desk.lastUsed(bundleID))
        }
        let builder = TabMenuBuilder(
            workspaces: manager.desk.workspaces, tab: tab,
            displayNames: manager.desk.displays.map { ($0.id, screen(for: $0.id)?.localizedName ?? "Display") },
            currentApp: current, apps: menuApps(including: manager.desk.workspaces),
            tabNames: manager.desk.workspaces.strips.flatMap(\.tabs).map { ($0.id, title(of: $0)) },
            otherApps: manager.desk.workspaces.isOther(id) ? manager.desk.apps(in: id).map {
                MenuApp(bundleID: $0, name: look(of: $0).name, window: manager.desk.lastUsed($0, in: id))
            } : [],
            act: { name, change in manager.act(name, change) },
            rename: { [weak strip] in strip?.beginRenaming(id) },
            addTitleRule: { [weak self] in if let current { self?.askForTitleRule(current, tab: id) } })
        NSMenu.popUpContextMenu(builder.build(), with: event, for: strip)
    }

    private func showEmptyMenu(_ event: NSEvent, on display: DisplayID) {
        guard let manager, let strip = panels[display]?.strip else { return }
        NSMenu.popUpContextMenu(.make("", [
            ActionItem("New Tab") { manager.act("new tab") { $0.workspaces.addTab(on: display) } },
            ActionItem("Reopen Closed Tab", enabled: !manager.desk.workspaces.closed.isEmpty) {
                manager.act("reopen") { $0.workspaces.reopen() }
            },
            .separator(),
            ActionItem("Quit Tabtop and Put Windows Back") { NSApp.terminate(nil) },
        ]), with: event, for: strip)
    }

    private func askForTitleRule(_ app: MenuApp, tab: TabID) {
        let alert = NSAlert()
        alert.messageText = "Open \(app.name) windows in this tab when the title contains:"
        alert.informativeText = "This beats the app's own tab. Matching windows move now, and new ones open here."
        let field = NSTextField(frame: CGRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runModal()
        defer { if answer == .alertFirstButtonReturn { manager?.sortByTitle(bundleID: app.bundleID) } }
        manager?.act("rule", alwaysFocus: true) {
            if answer == .alertFirstButtonReturn {
                $0.workspaces.addTitleRule(bundleID: app.bundleID, contains: field.stringValue, tab: tab)
            }
        }
    }

    private func showPicker(for tab: TabID?) {
        guard let manager, let tab, let display = manager.desk.workspaces.strip(holding: tab)?.display,
              let screen = screen(for: display) else {
            picker?.orderOut(nil)
            return
        }
        let picker = picker ?? AppPicker()
        self.picker = picker
        picker.onPick = { [weak self] in self?.open($0) }
        if !picker.isVisible { picker.present(on: screen) }
    }

    private func open(_ app: InstalledApp) {
        guard let manager else { return }
        manager.pick(bundleID: app.bundleID) {
            NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error { log.error("Could not open the app: \(error.localizedDescription, privacy: .public)") }
            }
        }
    }

    private func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "Tabtop")
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func note(_ text: String) {
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        if blockedBy == .permission { note("Waiting for Accessibility permission") }
        if blockedBy == .aeroSpace { note("Waiting for AeroSpace to quit") }
        if saveFailed { note("Could not save window positions, so windows were not moved") }
        if let failed = hotKeys?.failed, !failed.isEmpty { note("Shortcuts not available: \(failed.joined(separator: " "))") }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        if let manager {
            menu.addItem(ActionItem("New Tab") { manager.act("new tab") { $0.workspaces.addTab() } })
            menu.addItem(ActionItem("Reopen Closed Tab", enabled: !manager.desk.workspaces.closed.isEmpty) {
                manager.act("reopen") { $0.workspaces.reopen() }
            })
            menu.addItem(.separator())
        }
        menu.addItem(ActionItem("Quit Tabtop and Put Windows Back") { NSApp.terminate(nil) })
    }
}

enum BlockerWindow {
    static func make(title: String, text: String, button: String?, action: @escaping () -> Void) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 180), styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "Tabtop"
        window.isReleasedWhenClosed = false
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 15)
        let body = NSTextField(wrappingLabelWithString: text)
        body.preferredMaxLayoutWidth = 372
        var views: [NSView] = [heading, body]
        let quit = ClosureButton("Quit Tabtop") { NSApp.terminate(nil) }
        let buttons = button.map { [quit, ClosureButton($0, isDefault: true, action)] } ?? [quit]
        views.append(NSStackView(views: buttons))
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
        return window
    }
}

final class ClosureButton: NSButton {
    private let run: () -> Void

    init(_ title: String, isDefault: Bool = false, _ run: @escaping () -> Void) {
        self.run = run
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        if isDefault { keyEquivalent = "\r" }
        target = self
        action = #selector(fire)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { run() }
}

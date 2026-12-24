import AppKit
import ApplicationServices
import TileCore
import TileEngine

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var manager: WindowManager?
    private var panels: [DisplayID: StripPanel] = [:]
    private var picker: AppPicker?
    private var settingsWindow: SettingsWindow?
    private var iconPicker: IconPicker?
    private let colorPicker = ColorPicker()
    private var isSwitchingPicker = false
    private var dockPreview: DockPreview?
    private var dropTarget: DropTarget?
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
        NSApp.mainMenu = Self.editingMenu()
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
        manager.onDrag = { [weak self] in self?.showDrag($0, $1) }
        manager.isTypingInTabtop = { [weak self] in
            guard let self else { return false }
            return self.settingsWindow?.isKey == true || self.iconPicker?.isKeyWindow == true || self.colorPicker.isKey
        }
        manager.onSaveFailure = { [weak self] _ in self?.saveFailed = true }
        let hotKeys = HotKeys { [weak self] in self?.press($0) }
        self.hotKeys = hotKeys
        registerShortcuts()
        placeStrips()
        manager.start()
    }

    private func registerShortcuts() {
        guard let manager, let hotKeys else { return }
        hotKeys.register(manager.desk.workspaces.settings.shortcuts)
        if !hotKeys.failed.isEmpty {
            log.error("Shortcuts that could not be registered: \(hotKeys.failed.map(\.label).joined(separator: ", "), privacy: .public)")
        }
    }

    private func showDrag(_ target: DropTarget?, _ preview: CGRect?) {
        if dropTarget != target {
            dropTarget = target
            updateStrips()
        }
        guard let preview else {
            dockPreview?.orderOut(nil)
            return
        }
        let panel = dockPreview ?? DockPreview()
        dockPreview = panel
        let height = CGDisplayBounds(CGMainDisplayID()).height
        panel.setFrame(CGRect(x: preview.minX, y: height - preview.maxY, width: preview.width, height: preview.height), display: true)
        panel.orderFrontRegardless()
    }

    private func settingsState() -> SettingsState {
        guard let workspaces = manager?.desk.workspaces else { return SettingsState() }
        let several = workspaces.strips.count > 1
        let tabs = workspaces.strips.flatMap { strip in
            strip.tabs.enumerated().map { index, tab in
                let place = several ? " (\(screen(for: strip.display)?.localizedName ?? "Display"))" : ""
                return SettingsState.TabChoice(id: tab.id, name: "\(index + 1). \(title(of: tab))\(place)")
            }
        }
        let rules = workspaces.rules
        let looks = rules.reduce(into: [String: AppLook]()) { looks, row in
            let found = look(of: row.rule.bundleID)
            looks[row.rule.bundleID] = AppLook(name: found.name, icon: found.icon)
        }
        return SettingsState(settings: workspaces.settings, rules: rules, tabs: tabs, looks: looks)
    }

    private func updateSettings() {
        guard let model = settingsWindow?.model else { return }
        let state = settingsState()
        if model.state != state { model.state = state }
    }

    private func showSettings(on screen: NSScreen?) {
        guard let manager else { return }
        if settingsWindow == nil {
            let model = SettingsModel(state: settingsState()) { [weak self] change in
                let old = manager.desk.workspaces.settings.shortcuts
                manager.changeSettings(change)
                if manager.desk.workspaces.settings.shortcuts != old, self?.settingsWindow?.model.recording == nil { self?.registerShortcuts() }
            }
            model.sortTitles = { manager.sortByTitle(bundleID: $0) }
            model.pauseShortcuts = { [weak self] in if $0 { self?.hotKeys?.unregister() } else { self?.registerShortcuts() } }
            settingsWindow = SettingsWindow(model: model) { [weak self] in
                self?.settingsWindow = nil
                self?.giveFocusBack()
            }
            DispatchQueue.global(qos: .userInitiated).async { [weak model] in
                let apps = InstalledApp.findAll().filter { $0.bundleID != Workspaces.finder && $0.bundleID != Engine.appBundleID }
                DispatchQueue.main.async { model?.apps = apps }
            }
        }
        picker?.orderOut(nil)
        settingsWindow?.show(on: screen, below: manager.desk.workspaces.settings.stripHeight)
    }

    private func giveFocusBack() {
        if NSApp.isActive, settingsWindow == nil, !isSwitchingPicker { manager?.act("settings", alwaysFocus: true) { _ in } }
    }

    private func replacePicker(_ close: () -> Void) {
        isSwitchingPicker = true
        close()
        isSwitchingPicker = false
    }

    private func pickIcon(current: String?, on display: DisplayID, set: @escaping (inout Desk, String) -> Void) {
        replacePicker(colorPicker.close)
        let picker = iconPicker ?? IconPicker()
        iconPicker = picker
        picker.choose(current: current, on: screen(for: display), onClose: { [weak self] in self?.giveFocusBack() }) { [weak self] icon in
            self?.manager?.restyle { set(&$0, icon) }
        }
    }

    private func pickColor(current: TabColor?, on display: DisplayID, set: @escaping (inout Desk, TabColor) -> Void) {
        replacePicker { iconPicker?.close() }
        colorPicker.onClose = { [weak self] in self?.giveFocusBack() }
        colorPicker.begin(from: current, change: { [weak self] color in self?.manager?.restyle { set(&$0, color) } }) { [weak self] last in
            if let last { self?.manager?.restyle { $0.workspaces.rememberColor(last) } }
        }
        let height = manager?.desk.workspaces.settings.stripHeight ?? 0
        colorPicker.show(near: NSEvent.mouseLocation, in: screen(for: display)?.area(below: height))
    }

    static func editingMenu() -> NSMenu {
        func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem { NSMenuItem(title: title, action: action, keyEquivalent: key) }
        let edit = NSMenu(title: "Edit")
        for entry in [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "Z"), .separator(),
                      item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                      item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")] {
            edit.addItem(entry)
        }
        let window = NSMenu(title: "Window")
        window.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        let main = NSMenu()
        for menu in [NSMenu(title: "Tabtop"), edit, window] {
            let holder = NSMenuItem()
            holder.submenu = menu
            main.addItem(holder)
        }
        return main
    }

    private func stopManaging() {
        guard let manager else { return }
        self.manager = nil
        settingsWindow?.close()
        iconPicker?.close()
        colorPicker.close()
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
            SettingsLinks.open(SettingsLinks.accessibility)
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
                               width: display.bounds.width, height: manager.desk.workspaces.settings.stripHeight)
            let panel = panels[display.id] ?? StripPanel(frame: frame)
            panels[display.id] = panel
            panel.strip.onAction = { [weak self] in self?.perform($0, on: display.id) }
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
        }
        if let settingsWindow, let screen = settingsWindow.screen ?? NSScreen.main {
            settingsWindow.keep(in: screen.area(below: manager.desk.workspaces.settings.stripHeight))
        }
        updateStrips()
    }

    private func updateStrips() {
        guard let manager else { return }
        for strip in manager.desk.workspaces.strips {
            let workspaces = manager.desk.workspaces
            let other = workspaces.showsOther(on: strip.display) ? workspaces.other(on: strip.display) : nil
            panels[strip.display]?.show(StripModel(
                items: strip.tabs.map(item), groups: workspaces.stripGroups(on: strip.display), activeIndex: strip.activeIndex, other: other.map(item),
                isOtherActive: other?.id == strip.activeID, showsDesktop: workspaces.desktops.contains(strip.display),
                dropTarget: dropTarget.flatMap { isShown($0, on: strip.display, workspaces) ? $0 : nil }))
        }
        updateSettings()
        CATransaction.flush()
    }

    private func isShown(_ target: DropTarget, on display: DisplayID, _ workspaces: Workspaces) -> Bool {
        switch target {
        case .tab(let tab), .dock(let tab, _): return workspaces.strip(holding: tab)?.display == display
        case .newTab(let place, _): return place == display
        }
    }

    private func item(for tab: Tab) -> StripModel.Item {
        guard let manager else { return StripModel.Item(tab: tab, apps: [], image: nil) }
        let (apps, isOpen) = manager.appNames(for: tab.id)
        var image: NSImage?
        if tab.icon.map(IconCatalog.exists) != true { image = tab.hasOwnName && isOpen ? manager.appIcon(for: tab.id) : apps.first.flatMap { look(of: $0).icon } }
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
        case .place(let id, let spot): manager.act("reorder") { $0.workspaces.place(id, at: spot) }
        case .toggleGroup(let id): manager.act("group") { $0.workspaces.setCollapsed($0.workspaces.group(id)?.isCollapsed == false, id) }
        case .renameGroup(let id, let name): manager.act("rename") { $0.workspaces.renameGroup(id, to: name) }
        case .moveGroup(let id, let index): manager.act("reorder") { $0.workspaces.moveGroup(id, to: index) }
        case .groupMenu(let id, let event): showGroupMenu(id, event, on: display)
        case .toggleDesktop: manager.act("desktop") { $0.toggleDesktop(on: display) }
        case .openSettings: showSettings(on: screen(for: display))
        case .tabMenu(let id, let event): showTabMenu(id, event, on: display)
        case .emptyMenu(let event): showEmptyMenu(event, on: display)
        }
    }

    private func press(_ action: ShortcutAction) {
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
        case .newTab: manager.act("new tab") { $0.workspaces.addTabFromActive() }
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
        let desk = manager.desk
        let current = lastFocusedApp(desk)
        let builder = TabMenuBuilder(
            desk: desk, tab: tab,
            displayNames: displayNames(desk),
            currentApp: current, apps: menuApps(including: manager.desk.workspaces),
            windows: manager.menuWindows(in: id),
            act: { name, change in manager.act(name, change) },
            bringToFront: { id in manager.act("window list", alwaysFocus: true) { $0.bringToFront(id) } },
            rename: { [weak strip] in strip?.beginRenaming(id) },
            nameNewGroup: { [weak self] group in
                guard let desk = self?.manager?.desk, let member = desk.workspaces.members(of: group).first,
                      let home = desk.workspaces.strip(holding: member)?.display else { return }
                self?.panels[home]?.strip.beginRenaming(group: group)
            },
            addTitleRule: { [weak self] in if let current { self?.askForTitleRule(current, tab: id) } },
            pickColor: { [weak self] in self?.pickColor(current: tab.color, on: display) { $0.workspaces.setColor($1, for: id) } },
            pickIcon: { [weak self] in self?.pickIcon(current: tab.icon, on: display) { $0.workspaces.setIcon($1, for: id) } })
        NSMenu.popUpContextMenu(builder.build(), with: event, for: strip)
    }

    private func displayNames(_ desk: Desk) -> [(id: DisplayID, name: String)] {
        desk.displays.map { ($0.id, screen(for: $0.id)?.localizedName ?? "Display") }
    }

    private func showGroupMenu(_ id: GroupID, _ event: NSEvent, on display: DisplayID) {
        guard let manager, let group = manager.desk.workspaces.group(id), let strip = panels[display]?.strip else { return }
        let builder = GroupMenuBuilder(workspaces: manager.desk.workspaces, group: group, displayNames: displayNames(manager.desk),
                                       act: { name, change in manager.act(name, change) },
                                       rename: { [weak strip] in strip?.beginRenaming(group: id) },
                                       pickColor: { [weak self] in
                                           self?.pickColor(current: group.color, on: display) { $0.workspaces.setGroupColor($1, for: id) }
                                       },
                                       pickIcon: { [weak self] in
                                           self?.pickIcon(current: group.icon, on: display) { $0.workspaces.setGroupIcon($1, for: id) }
                                       })
        NSMenu.popUpContextMenu(builder.build(), with: event, for: strip)
    }

    private func lastFocusedApp(_ desk: Desk) -> MenuApp? {
        if let app = NSWorkspace.shared.frontmostApplication, let bundleID = app.bundleIdentifier, app.activationPolicy == .regular,
           bundleID != Engine.appBundleID, bundleID != Workspaces.finder {
            let focused = desk.focused.flatMap { desk.records[$0]?.info.pid == app.processIdentifier ? $0 : nil }
            return MenuApp(bundleID: bundleID, name: app.localizedName ?? bundleID, window: focused ?? desk.lastUsed(bundleID))
        }
        guard let window = desk.workspaces.recent.first(where: { desk.records[$0].map { $0.info.bundleID != Workspaces.finder } ?? false }),
              let bundleID = desk.records[window]?.info.bundleID else { return nil }
        return MenuApp(bundleID: bundleID, name: look(of: bundleID).name, window: window)
    }

    private func showEmptyMenu(_ event: NSEvent, on display: DisplayID) {
        guard let manager, let strip = panels[display]?.strip else { return }
        NSMenu.popUpContextMenu(.make("", [
            ActionItem("New Tab") { manager.act("new tab") { $0.workspaces.addTab(on: display) } },
            ActionItem("Reopen Closed Tab", enabled: !manager.desk.workspaces.closed.isEmpty) {
                manager.act("reopen") { $0.workspaces.reopen() }
            },
            .separator(),
            ActionItem("Settings…") { [weak self] in self?.showSettings(on: self?.screen(for: display)) },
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
        func note(_ text: String) { menu.addItem(.note(text)) }
        if blockedBy == .permission { note("Waiting for Accessibility permission") }
        if blockedBy == .aeroSpace { note("Waiting for AeroSpace to quit") }
        if saveFailed { note("Could not save window positions, so windows were not moved") }
        if let failed = hotKeys?.failed, !failed.isEmpty { note("Shortcuts not available: \(failed.map(\.label).joined(separator: " "))") }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        if let manager {
            menu.addItem(ActionItem("New Tab") { manager.act("new tab") { $0.workspaces.addTab() } })
            menu.addItem(ActionItem("Reopen Closed Tab", enabled: !manager.desk.workspaces.closed.isEmpty) {
                manager.act("reopen") { $0.workspaces.reopen() }
            })
            menu.addItem(.separator())
            menu.addItem(ActionItem("Settings…") { [weak self] in
                self?.showSettings(on: NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) })
            })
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

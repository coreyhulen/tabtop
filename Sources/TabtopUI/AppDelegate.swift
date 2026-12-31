// SPDX-License-Identifier: MIT

import AppKit
import ApplicationServices
import TabtopControl
import TileCore
import TileEngine

public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var manager: WindowManager?
    private var panels: [DisplayID: StripPanel] = [:]
    private var stripReveal = StripReveal()
    private var pointerMonitors: [Any] = []
    private var displayWithOpenMenu: DisplayID?
    private var picker: AppPicker?
    private var settingsWindow: SettingsWindow?
    private var iconPicker: IconPicker?
    private var layoutEditor: LayoutEditor?
    private var restartQuestion: RestartQuestion?
    private let restarts = RestartCheck()
    private static let timeForMacOSToReopenApps = 5.0
    private var isSwitchingPicker = false
    private var controlServer: ControlServer?
    private var controlFeed: ChangeFeed?
    public let aiChanges = AIChanges()
    public let aiConnections = AIConnections(file: StateStore.folder.appendingPathComponent("ai-apps.json"))
    private let imports = Imports(backups: Backups(folder: StateStore.folder))
    private let updater = Updater(version: AppInfo.version, app: Bundle.main.bundleURL, restart: Outside.restart)
    private var dockPreview: DockPreview?
    private lazy var shortcutFlash = ShortcutFlash()
    private var dropTarget: DropTarget?
    private var peek: StripPeek?
    private var hotKeys: HotKeys?
    private let windowHider = WindowHider()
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
        aiChanges.onChange = { [weak self] in self?.updateSettings() }
        aiConnections.onChange = { [weak self] in self?.updateSettings() }
        imports.onChange = { [weak self] in self?.updateSettings() }
        updater.onChange = { [weak self] in self?.updateSettings() }
        startAnsweringCommands()
        watchForUnblocking()
        startWhenAllowed()
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        stopAnsweringCommands()
        stopManaging()
        return .terminateNow
    }

    private func catchSignals() {
        signals = [SIGINT, SIGTERM, SIGHUP].map { number in
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [weak self] in
                self?.stopAnsweringCommands()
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
        manager.onChange = { [weak self] in
            self?.updateStrips()
            self?.updateRestartQuestion()
            self?.followUpdateSetting()
            self?.followNameSetting()
            if self?.controlServer?.isWatched == true { self?.controlFeed?.changed() }
        }
        manager.onDisplaysChanged = { [weak self] in self?.placeStrips() }
        manager.onEmptyTab = { [weak self] in self?.showPicker(for: $0) }
        manager.openPages = { Outside.launch($0, activates: false, pages: $1, again: true, done: $2) }
        manager.onDrag = { [weak self] in self?.showDrag($0) }
        manager.isTypingInTabtop = { [weak self] in
            guard let self else { return false }
            return self.settingsWindow?.isKey == true || self.layoutEditor?.isKeyWindow == true || self.iconPicker?.isKeyWindow == true || self.restartQuestion?.isKeyWindow == true
        }
        manager.onSaveFailure = { [weak self] _ in self?.saveFailed = true }
        let hotKeys = HotKeys { [weak self] in self?.press($0) }
        self.hotKeys = hotKeys
        registerShortcuts()
        placeStrips()
        manager.start()
        followUpdateSetting()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeForMacOSToReopenApps) { [weak self] in self?.askAfterRestart() }
    }

    private func chosenAppsToOpen() -> [String] {
        (manager?.desk.workspaces.appsToOpenAfterRestart ?? []).filter { NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty && isInstalled($0) }
    }

    private func restartApps() -> [RestartApp] {
        guard let workspaces = manager?.desk.workspaces else { return [] }
        return chosenAppsToOpen().map { app in
            let found = look(of: app)
            let tabs = workspaces.strips.flatMap(\.tabs).filter { $0.hasOwnName && workspaces.assignedApps(to: $0.id).contains(app) }
            return RestartApp(id: app, name: found.name, icon: found.icon, tabs: tabs.map(\.name).joined(separator: ", "))
        }
    }

    private func askAfterRestart() {
        guard manager != nil, restarts.isFirstSinceRestart(), case let apps = restartApps(), !apps.isEmpty else { return }
        let question = RestartQuestion(apps: apps, open: { [weak self] in self?.perform(.openChosenApps()) }) { [weak self] in
            guard let self else { return }
            let closed = self.restartQuestion
            self.restartQuestion = nil
            DispatchQueue.main.async { withExtendedLifetime(closed) {} }
            self.giveFocusBack()
        }
        restartQuestion = question
        question.show(on: manager?.desk.workspaces.focusedStrip.flatMap { screen(for: $0.display) })
        windowHider.hideShownWindows()
    }

    private func updateRestartQuestion() {
        guard let restartQuestion else { return }
        restartQuestion.update(restartApps())
    }

    private func followNameSetting() {
        guard let hides = manager?.desk.workspaces.settings.hidesNamesFromViewers else { return }
        windowHider.isOn = hides
        panels.values.forEach { $0.hidesNames = hides }
    }

    private func followUpdateSetting() {
        guard let settings = manager?.desk.workspaces.settings else { return }
        updater.setIncludesPrereleases(settings.includesPrereleases)
        updater.setAutomatic(settings.checksForUpdates)
    }

    private func stopAnsweringCommands() {
        controlServer?.stop()
        controlServer = nil
        controlFeed = nil
    }

    private func startAnsweringCommands() {
        let service = ControlService(host: self)
        let feed = ChangeFeed(state: { [weak service] in service?.state ?? .null }) { [weak self] in self?.controlServer?.publish($0) }
        let server = ControlServer(folder: StateStore.folder, begin: { [weak feed] in feed?.begin(isFirst: $0) ?? Data() }) { service.respond(to: $0) }
        do {
            try server.start()
            controlServer = server
            controlFeed = feed
        } catch { log.error("Commands are off: \((error as? ControlError)?.message ?? error.localizedDescription, privacy: .public)") }
    }

    private func registerShortcuts() {
        guard let manager, let hotKeys else { return }
        hotKeys.register(manager.desk.workspaces.settings.shortcuts)
        if !hotKeys.failed.isEmpty {
            log.error("Shortcuts that could not be registered: \(hotKeys.failed.map(\.label).joined(separator: ", "), privacy: .public)")
        }
    }

    private func showDrag(_ drag: WindowDrag?) {
        if dropTarget != drag?.target || peek != drag?.peek {
            dropTarget = drag?.target
            peek = drag?.peek
            updateStrips()
        }
        guard let preview = drag?.preview else {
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
        guard let desk = manager?.desk else { return SettingsState() }
        let workspaces = desk.workspaces
        let displays = LayoutTree.all(in: workspaces, displayName: { screen(for: $0)?.localizedName ?? "Display" }, look: { tab in
            let item = item(for: tab)
            return (tab.hasOwnName ? tab.name : TabName.full(item.apps), item.image)
        })
        let rules = desk.rulesFromLeftToRight
        let looks = rules.reduce(into: [String: AppLook]()) { looks, row in
            let found = look(of: row.rule.bundleID)
            looks[row.rule.bundleID] = AppLook(name: found.name, icon: found.icon)
        }
        let changes = aiChanges.all.reversed().map { SettingsState.AIChange(id: $0.id, date: $0.date, client: $0.client, summary: $0.summary) }
        let connections = Dictionary(uniqueKeysWithValues: AIApp.allCases.map { ($0, aiConnections.status(of: $0, command: command)) })
        return SettingsState(settings: workspaces.settings, rules: rules, displays: displays, looks: looks, aiChanges: changes, connections: connections,
                             command: command, canUndoImport: imports.canUndo, update: updater.status)
    }

    private func updateSettings() {
        guard let model = settingsWindow?.model else { return }
        let state = settingsState()
        if model.state != state { model.state = state }
    }

    private func showSettings(_ section: SettingsSection? = nil, on screen: NSScreen?) {
        guard manager != nil else { return }
        if settingsWindow == nil {
            let model = SettingsModel(state: settingsState(), commandStatus: Outside.commandStatus) { [weak self] action in
                guard let self else { return ActionResult() }
                return try self.carryOut(action, focusing: .never)
            }
            model.pauseShortcuts = { [weak self] in if $0 { self?.hotKeys?.unregister() } else { self?.registerShortcuts() } }
            model.setupText = { [weak self] in try self?.desk.config.encoded() ?? "" }
            model.readSetup = { [weak self] text in
                guard let self else { throw ControlError.failed("Tabtop is quitting.") }
                return try SetupFile(text, for: self)
            }
            settingsWindow = SettingsWindow(model: model) { [weak self] in
                self?.settingsWindow = nil
                self?.giveFocusBack()
            }
        }
        picker?.orderOut(nil)
        if let section { settingsWindow?.select(section) }
        settingsWindow?.show(on: screen, below: StripLayout.compactHeight)
    }

    @discardableResult
    private func perform(_ action: Action, focusing: WindowManager.Focusing? = nil) -> ActionResult? {
        do { return try carryOut(action, focusing: focusing) } catch {
            log.info("\(action.kind.rawValue, privacy: .public) was refused")
            return nil
        }
    }

    private func carryOut(_ action: Action, focusing: WindowManager.Focusing?) throws -> ActionResult {
        switch action {
        case .quit: Outside.quit()
        case .openLink(let link): Outside.open(link)
        case .installCommand: return ActionResult(note: try Outside.installCommand())
        case .checkForUpdates: try updater.check()
        case .installUpdate: try updater.install()
        case .openAtLogin(let value):
            try Outside.setOpensAtLogin(value)
            settingsWindow?.model.refreshStatus()
        default:
            guard let manager else { throw ActionError.refused("Tabtop is not managing windows yet.") }
            return try carryOut(action, focusing: focusing, with: manager)
        }
        return ActionResult()
    }

    private func carryOut(_ action: Action, focusing: WindowManager.Focusing?, with manager: WindowManager) throws -> ActionResult {
        switch action {
        case .openSettings(let section): showSettings(section, on: manager.desk.workspaces.focusedStrip.flatMap { screen(for: $0.display) })
        case .closeSettings: settingsWindow?.close()
        case .openLayoutEditor(let tab): try editLayout(of: tab, with: manager)
        case .closeLayoutEditor: layoutEditor?.close()
        case .undoLayoutEdit:
            guard let model = layoutEditor?.model else { throw ActionError.refused("The layout editor is not open.") }
            manager.adopt(try model.undone(on: manager.desk), after: [], trigger: "undo layout edit", focusing: .never)
        case .openApp(let bundleID):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { throw ActionError.refused("That app is not installed.") }
            manager.pick(bundleID: bundleID) { Outside.launch(url) }
        case .openChosenApps:
            let apps = chosenAppsToOpen()
            if apps.isEmpty, !manager.desk.workspaces.appsToOpenAfterRestart.isEmpty { throw ActionError.refused("The apps you chose are open already or not installed.") }
            try manager.perform(.openChosenApps(only: apps), focusing: .never)
            for app in apps {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { continue }
                Outside.launch(url, activates: false, pages: manager.desk.pagesToLaunch(app))
            }
        case .undoAI(let steps, let force): try aiChanges.undo(steps, on: self, force: force)
        case .undoImport(let force): try imports.undo(on: self, force: force)
        default:
            return try imports.watching([action], on: self) { try registeringNewShortcuts(manager) { try manager.perform(action, focusing: focusing) } }
        }
        return ActionResult()
    }

    private func registeringNewShortcuts<Result>(_ manager: WindowManager, _ change: () throws -> Result) rethrows -> Result {
        let old = manager.desk.workspaces.settings.shortcuts
        let result = try change()
        if manager.desk.workspaces.settings.shortcuts != old, settingsWindow?.model.recording == nil { registerShortcuts() }
        return result
    }

    private func giveFocusBack() {
        if NSApp.isActive, !isSwitchingPicker { layoutEditor?.makeKeyAndOrderFront(nil) }
        if NSApp.isActive, settingsWindow == nil, layoutEditor == nil, !isSwitchingPicker { manager?.refocus() }
    }

    private func replacePicker(_ close: () -> Void) {
        let wasSwitching = isSwitchingPicker
        isSwitchingPicker = true
        close()
        isSwitchingPicker = wasSwitching
    }

    private func editLayout(of tab: TabID, with manager: WindowManager) throws {
        if let layoutEditor, layoutEditor.model.tab == tab { return layoutEditor.show() }
        let model = LayoutEditorModel(tab: tab, desk: manager.desk, look: { [weak self] in self?.look(of: $0) ?? ($0, nil) }) { [weak self] desk in
            guard let self, let names = self.manager?.appNames(for: tab).bundleIDs else { return "" }
            return TabName.full(names.map { TabName.short(self.look(of: $0).name) })
        }
        guard let model else { throw ActionError.refused("That tab has no layout to edit.") }
        replacePicker { layoutEditor?.close() }
        model.displayName = { [weak self] in self?.screen(for: $0)?.localizedName ?? "Display" }
        model.tabTitle = { [weak self] in self?.title(of: $0) ?? $0.name }
        model.readTitles = { [weak self, weak model] ids in self?.manager?.readTitles(of: ids) { model?.setTitle($1, of: $0) } }
        model.pickIcon = { [weak self] in self?.pickIcon(current: $0, on: self?.display(of: tab), pick: $1) }
        model.onSave = { [weak self] in self?.save($0) }
        model.onUndo = { [weak self] in self?.perform(.undoLayoutEdit) }
        let editor = LayoutEditor(model: model) { [weak self] in
            guard let self else { return }
            self.replacePicker { self.iconPicker?.close() }
            let closed = self.layoutEditor
            self.layoutEditor = nil
            DispatchQueue.main.async { withExtendedLifetime(closed) {} }
            self.giveFocusBack()
        }
        layoutEditor = editor
        picker?.orderOut(nil)
        placeEditor()
        editor.show()
        DispatchQueue.main.async { [weak self, weak model] in
            guard let self, let model, let workspaces = self.manager?.desk.workspaces else { return }
            model.askForTitles()
            model.apps = self.menuApps(including: workspaces)
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak model] in
            let installed = InstalledApp.findAll().filter { $0.bundleID != Engine.appBundleID }.map { MenuApp(bundleID: $0.bundleID, name: $0.name) }
            DispatchQueue.main.async { model?.installed = installed }
        }
    }

    private func display(of tab: TabID) -> DisplayID? { manager?.desk.workspaces.strip(holding: tab)?.display }

    private func placeEditor() {
        guard let layoutEditor, let display = display(of: layoutEditor.model.tab), let screen = screen(for: display) else { return }
        let middle = panels[display]?.strip.middle(of: layoutEditor.model.tab) ?? screen.frame.width / 2
        layoutEditor.place(under: screen.frame.minX + middle, in: screen.area(below: StripLayout.compactHeight))
    }

    private func updateEditor() {
        guard let layoutEditor, let manager else { return }
        let shownOn = layoutEditor.model.display
        guard layoutEditor.model.update(to: manager.desk) else { return layoutEditor.close() }
        if layoutEditor.model.display != shownOn { placeEditor() }
    }

    private func save(_ draft: LayoutDraft) {
        guard let manager, let layoutEditor else { return }
        let before = manager.desk
        let (next, actions) = draft.applied(to: before)
        guard !actions.isEmpty else { return }
        if actions.allSatisfy({ [.renameTab, .iconTab].contains($0.kind) }) {
            actions.forEach(manager.restyle)
        } else {
            manager.adopt(next, after: actions, trigger: "edit layout", focusing: .never)
        }
        layoutEditor.model.record(from: before)
    }

    private func pickIcon(current: String?, on display: DisplayID?, pick: @escaping (String) -> Void) {
        let picker = iconPicker ?? IconPicker()
        iconPicker = picker
        picker.choose(current: current, on: display.flatMap(screen), onClose: { [weak self] in self?.giveFocusBack() }, pick: pick)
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
        layoutEditor?.model.saveName()
        guard let manager else { return }
        self.manager = nil
        if controlServer?.isWatched == true { controlFeed?.changed() }
        settingsWindow?.close()
        layoutEditor?.close()
        restartQuestion?.close()
        iconPicker?.close()
        hotKeys = nil
        shortcutFlash.end()
        picker?.orderOut(nil)
        watchPointer(false)
        stripReveal = StripReveal()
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
        ) { [weak self] in
            self?.perform(.openLink(.accessibility))
        } quit: { [weak self] in
            self?.perform(.quit)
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
            let frame = stripReveal.frame(on: display, height: StripLayout.compactHeight, isDragging: false)
            let panel = panels[display.id] ?? StripPanel(frame: DisplayArea.topLeftOrigin(fromAppKit: frame, primaryHeight: primaryHeight))
            panels[display.id] = panel
            panel.strip.onAction = { [weak self] in self?.perform($0, on: display.id) }
        }
        followNameSetting()
        showOrHideStrips()
        panels.values.filter(\.isVisible).forEach { $0.orderFrontRegardless() }
        if let settingsWindow, let screen = settingsWindow.screen ?? NSScreen.main {
            settingsWindow.keep(in: screen.area(below: StripLayout.compactHeight))
        }
        updateStrips()
        placeEditor()
    }

    private func showOrHideStrips() {
        guard let manager else { return }
        let desk = manager.desk
        let height = StripLayout.compactHeight
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        let covers = desk.filledDisplays.reduce(into: [:]) { $0[$1] = StripCover.filled }
            .merging(manager.fullScreenDisplays.map { ($0, .fullScreen) }) { $1 }
        let dragged = Set(desk.displays.map(\.id).filter { display in dropTarget.map { isShown($0, on: display, desk.workspaces) } ?? false })
        let inUse = dragged.union(panels.filter { $0.value.acceptsKeys }.keys).union(displayWithOpenMenu.map { [$0] } ?? [])
        stripReveal.update(covers: covers, displays: desk.displays, height: height, pointer: WindowManager.pointer, inUse: inUse)
        for display in desk.displays {
            guard let panel = panels[display.id] else { continue }
            let place = stripReveal.frame(on: display, height: height, isDragging: dragged.contains(display.id))
            let frame = DisplayArea.topLeftOrigin(fromAppKit: place, primaryHeight: primaryHeight)
            if panel.frame != frame { panel.setFrame(frame, display: true) }
            let shows = stripReveal.isShown(on: display.id)
            if shows != panel.isVisible { if shows { panel.orderFrontRegardless() } else { panel.orderOut(nil) } }
        }
        watchPointer(!covers.isEmpty)
    }

    private func watchPointer(_ watches: Bool) {
        guard watches == pointerMonitors.isEmpty else { return }
        pointerMonitors.forEach(NSEvent.removeMonitor)
        pointerMonitors = []
        guard watches else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        pointerMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in self?.showOrHideStrips() },
            NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
                self?.showOrHideStrips()
                return event
            },
        ].compactMap { $0 }
    }

    private func openMenu(_ menu: NSMenu, _ event: NSEvent, for strip: StripView, on display: DisplayID) {
        whileMenuIsOpen(on: display) { NSMenu.popUpContextMenu(menu, with: event, for: strip) }
    }

    private func whileMenuIsOpen(on display: DisplayID, _ track: () -> Void) {
        displayWithOpenMenu = display
        track()
        displayWithOpenMenu = nil
        showOrHideStrips()
    }

    private func updateStrips() {
        guard let manager else { return }
        for strip in manager.desk.workspaces.strips {
            let workspaces = manager.desk.workspaces
            let target = dropTarget.flatMap { isShown($0, on: strip.display, workspaces) ? $0 : nil }
            panels[strip.display]?.show(StripModel(strip, in: workspaces, dropTarget: target, peek: peek, item: item))
        }
        showOrHideStrips()
        updateSettings()
        updateEditor()
        windowHider.hideShownWindows()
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
        case .select(let id): click(.selectTab(id), on: display)
        case .close(let id): perform(.closeTab(id))
        case .newTab(let group): perform(newTab(in: group, on: display))
        case .newMenu(let place): showNewMenu(under: place, on: display)
        case .rename(let id, let name): perform(.renameTab(id, name))
        case .finishedRenaming: finishRenaming()
        case .drop(let id, let target): perform(manager.desk.action(forDropping: id, on: target))
        case .clickGroup(let id): if let action = manager.desk.action(forClickOn: id) { click(action, on: display) }
        case .renameGroup(let id, let name): perform(.renameGroup(id, name))
        case .moveGroup(let id, let index): perform(.moveGroup(id, to: index))
        case .groupMenu(let id, let event): showGroupMenu(id, event, on: display)
        case .toggleDesktop: perform(.showDesktop(display, !manager.desk.workspaces.desktops.contains(display)))
        case .openSettings: showSettings(on: screen(for: display))
        case .tabMenu(let id, let event): showTabMenu(id, event, on: display)
        case .topRowMenu(let event): showBarMenu(topRowMenu(on: display), event, on: display)
        case .secondRowMenu(let group, let event): showBarMenu(barMenu(newTabIn: group, on: display), event, on: display)
        }
    }

    private func click(_ action: Action, on display: DisplayID) {
        let shortcut = manager?.desk.shortcut(for: action, refused: hotKeys?.failed ?? [])
        shortcutFlash.end()
        guard perform(action) != nil, let shortcut else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.manager != nil, let screen = self.screen(for: display) else { return }
            self.shortcutFlash.flash(shortcut, in: screen.frame)
        }
    }

    private func press(_ shortcut: ShortcutAction) {
        guard let manager else { return }
        if let action = manager.desk.action(for: shortcut) { perform(action) }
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
        return names.map { MenuApp(bundleID: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func showTabMenu(_ id: TabID, _ event: NSEvent, on display: DisplayID) {
        guard let manager, let tab = manager.desk.workspaces.tab(id), let strip = panels[display]?.strip else { return }
        let desk = manager.desk
        let builder = TabMenuBuilder(
            desk: desk, tab: tab,
            displayNames: displayNames(desk),
            windows: { [weak manager] in manager?.menuWindows(in: id) ?? [] },
            act: { [weak self] in self?.perform($0) },
            editLayout: { [weak self] in self?.perform(.openLayoutEditor(id)) },
            newGroup: { [weak self] in self?.makeGroup(.newGroup(id)) })
        openMenu(builder.build(), event, for: strip, on: display)
    }

    private func displayNames(_ desk: Desk) -> [(id: DisplayID, name: String)] {
        desk.displays.map { ($0.id, screen(for: $0.id)?.localizedName ?? "Display") }
    }

    private func showGroupMenu(_ id: GroupID, _ event: NSEvent, on display: DisplayID) {
        guard let manager, let group = manager.desk.workspaces.group(id), let strip = panels[display]?.strip else { return }
        let builder = GroupMenuBuilder(workspaces: manager.desk.workspaces, group: group, displayNames: displayNames(manager.desk),
                                       act: { [weak self] in self?.perform($0) },
                                       rename: { [weak strip] in strip?.beginRenaming(group: id) },
                                       pickIcon: { [weak self] in
                                           self?.pickIcon(current: group.icon, on: display) { self?.manager?.restyle(.iconGroup(id, $0)) }
                                       })
        openMenu(builder.build(), event, for: strip, on: display)
    }

    private func makeGroup(_ action: Action) {
        guard let group = perform(action)?.group, let workspaces = manager?.desk.workspaces, let member = workspaces.members(of: group).first,
              let home = workspaces.strip(holding: member)?.display else { return }
        panels[home]?.strip.beginRenaming(group: group)
    }

    private func newTab(in group: GroupID?, on display: DisplayID) -> Action { group.map { .newTabInGroup($0) } ?? .newTab(on: display) }

    private func barMenu(newTabIn group: GroupID?, on display: DisplayID) -> BarMenuBuilder {
        BarMenuBuilder(newTab: newTab(in: group, on: display), act: { [weak self] in self?.perform($0) })
    }

    private func topRowMenu(on display: DisplayID) -> BarMenuBuilder {
        var builder = barMenu(newTabIn: nil, on: display)
        builder.newGroup = { [weak self] in self?.makeGroup(.newTabInNewGroup(on: display)) }
        return builder
    }

    private func showNewMenu(under place: CGRect, on display: DisplayID) {
        guard let strip = panels[display]?.strip else { return }
        let menu = topRowMenu(on: display).build()
        whileMenuIsOpen(on: display) { menu.popUp(positioning: nil, at: CGPoint(x: place.minX, y: place.maxY), in: strip) }
    }

    private func showBarMenu(_ builder: BarMenuBuilder, _ event: NSEvent, on display: DisplayID) {
        guard let strip = panels[display]?.strip else { return }
        var builder = builder
        builder.openSettings = { [weak self] in self?.showSettings(on: self?.screen(for: display)) }
        openMenu(builder.build(), event, for: strip, on: display)
    }

    private func finishRenaming() {
        manager?.refocus()
        if NSApp.isActive, let picker, picker.isVisible { picker.makeKey() }
    }

    private func showPicker(for tab: TabID?) {
        guard let manager, let tab, let display = manager.desk.workspaces.strip(holding: tab)?.display,
              let screen = screen(for: display) else {
            picker?.orderOut(nil)
            return
        }
        let picker = picker ?? AppPicker()
        self.picker = picker
        picker.onPick = { [weak self] in self?.perform(.openApp($0.bundleID)) }
        if !picker.isVisible { picker.present(on: screen) }
    }

    private func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = TabtopIcon.menuBarImage()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    private func installUpdateShowingProblems() {
        perform(.openSettings(.about))
        settingsWindow?.model.installUpdate()
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func note(_ text: String) { menu.addItem(.note(text)) }
        if blockedBy == .permission { note("Waiting for Accessibility permission") }
        if blockedBy == .aeroSpace { note("Waiting for AeroSpace to quit") }
        problems.forEach(note)
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        if manager != nil {
            menu.addItem(ActionItem("Settings…") { [weak self] in
                self?.showSettings(on: NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) })
            })
            if case .available(let version) = updater.status {
                menu.addItem(ActionItem("Install Tabtop \(version) and Restart") { [weak self] in self?.installUpdateShowingProblems() })
            } else {
                menu.addItem(ActionItem("Check for Updates…") { [weak self] in
                    self?.perform(.checkForUpdates)
                    self?.perform(.openSettings(.about))
                })
            }
        }
        menu.addItem(ActionItem("Quit Tabtop") { [weak self] in self?.perform(.quit) })
    }
}

enum BlockerWindow {
    static func make(title: String, text: String, button: String?, action: @escaping () -> Void, quit: @escaping () -> Void) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 420, height: 180), styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "Tabtop"
        window.isReleasedWhenClosed = false
        let heading = NSTextField(labelWithString: title)
        heading.font = .boldSystemFont(ofSize: 15)
        let body = NSTextField(wrappingLabelWithString: text)
        body.preferredMaxLayoutWidth = 372
        var views: [NSView] = [heading, body]
        let quit = ClosureButton("Quit Tabtop", quit)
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

extension AppDelegate: ControlHost {
    public var desk: Desk { manager?.desk ?? Desk(displays: [DisplayArea(bounds: .zero, usable: .zero)]) }

    public func perform(_ action: Action, asksForFocus: Bool) throws -> ActionResult {
        return try carryOut(action, focusing: asksForFocus ? .always : .onlyIfLost)
    }

    public func adopt(_ desk: Desk, after actions: [Action], asksForFocus: Bool) throws {
        guard let manager else { throw ActionError.refused("Tabtop is not managing windows yet.") }
        try imports.watching(actions, on: self) {
            registeringNewShortcuts(manager) { manager.adopt(desk, after: actions, trigger: "ai", focusing: asksForFocus ? .always : .onlyIfLost) }
        }
    }

    public var command: String { Outside.command.path }
    public var updateStatus: UpdateStatus { updater.status }

    public var isWaitingFor: String? {
        guard manager == nil else { return nil }
        switch blockedBy {
        case .permission: return "Accessibility permission. The person can allow it in System Settings"
        case .aeroSpace: return "AeroSpace to quit"
        case nil: return "a display"
        }
    }

    public var problems: [String] {
        let failed = hotKeys?.failed ?? []
        return (saveFailed ? ["Could not save window positions, so windows were not moved"] : [])
            + (failed.isEmpty ? [] : ["Shortcuts not available: \(failed.map(\.label).joined(separator: " "))"])
    }

    public func isInstalled(_ bundleID: String) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil }
    public func installedApps() -> [AppNames.App] { InstalledApp.findAll().filter { $0.bundleID != Engine.appBundleID }.map { ($0.bundleID, $0.name) } }

    public func icons(matching text: String) -> [String] {
        let catalog = IconCatalog.load()
        return IconCatalog.matching(text, in: catalog.symbols + catalog.emoji).map(\.icon)
    }

    public func appName(_ bundleID: String) -> String { look(of: bundleID).name }

    public func findApps(named name: String) -> [String] {
        AppNames.find(name, known: menuApps(including: desk.workspaces).map { ($0.bundleID, $0.name) }) {
            InstalledApp.findAll().map { ($0.bundleID, $0.name) }
        }
    }

    public func displayName(_ id: DisplayID) -> String { screen(for: id)?.localizedName ?? "Display" }
    public func iconExists(_ icon: String) -> Bool { IconCatalog.isUsable(icon) }
    public func titles(of windows: [WindowID]) -> [WindowID: String] { manager?.titles(of: windows, patience: 0.3) ?? [:] }

    public func problem(with shortcut: Shortcut) -> Shortcuts.Problem? {
        if !shortcut.isSafe { return .tooPlain }
        if HotKeys.usedByMacOS().contains(shortcut) { return .usedByMacOS }
        let isOurs = desk.workspaces.settings.shortcuts.all.contains { $0.shortcut == shortcut }
        return isOurs || HotKeys.accepts(shortcut) ? nil : .refused
    }

    public var opensAtLogin: String {
        switch LoginStatus.current() {
        case .on: return "on"
        case .off: return "off"
        case .needsApproval: return "waiting for you to allow it in System Settings"
        }
    }

    public var version: String { AppInfo.version }
    public var commit: String { AppInfo.commit }
}

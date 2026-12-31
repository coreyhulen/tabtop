// SPDX-License-Identifier: MIT

import AppKit
import TileCore
import TileEngine

final class Session {
    let app: NSRunningApplication
    let worker: AppWorker
    let bundleID: String
    var observer: AppObserver?
    var windows: [WindowID: ManagedWindow] = [:]
    var watched: Set<WindowID> = []
    var watchesTitles = false
    var isReading = false
    var readsAgain = false
    var arrival = Desk.Arrival.existing
    var failedReads = 0
    var settle: DispatchWorkItem?
    var movedByUser = false
    var sortsTitles = false
    var activatedAt: TimeInterval = 0
    var titleRead: DispatchWorkItem?
    var refill: WindowRefill?
    var refillCheck: DispatchWorkItem?
    var isOpeningWindow = false
    lazy var icon = app.icon

    init(_ app: NSRunningApplication) {
        self.app = app
        worker = AppWorker(app: app)
        bundleID = app.bundleIdentifier ?? "process:\(app.localizedName ?? "unknown")"
    }
}

final class WindowManager {
    private(set) var desk: Desk
    var onChange: () -> Void = {}
    var onEmptyTab: (TabID?) -> Void = { _ in }
    var onSaveFailure: (Error) -> Void = { _ in }
    var onDisplaysChanged: () -> Void = {}
    var onDrag: (WindowDrag?) -> Void = { _ in }
    var isTypingInTabtop: () -> Bool = { false }

    private(set) var fullScreenDisplays: Set<DisplayID> = []
    private var checkedFullScreen: Set<WindowID> = []

    private let engine = Engine()
    private let store: StateStore
    private let chromePages = ChromePageKeeper()
    private let queue = DispatchQueue(label: "tabtop.switch", qos: .userInteractive, attributes: .concurrent)
    private let focusEpoch = Epoch()
    private var sessions: [pid_t: Session] = [:]
    private var tokens: [NSObjectProtocol] = []
    private var displaySettle: DispatchWorkItem?
    private var retries = 0
    private var isReadingDrag = false
    private var nextDrag: (session: Session, window: WindowID)?
    private var isRunning = false
    private var windowDrag: (drag: WindowDrag, session: Session)?
    private var dragMonitor: Any?
    private var hoverCheck: DispatchWorkItem?
    private var appsThatStealFocus: Set<String> = []
    private static let desktopClickPeriod = 0.5
    private static let newWindowPatience = 2.0

    init(store: StateStore) {
        self.store = store
        let owners = Engine.windowOwners()
        let journal = (try? Journal.load(from: Journal.defaultURL))?.keeping(windowsOwnedBy: owners)
        let saved = store.load()?.keeping(windowsOwnedBy: owners)
        desk = Desk(displays: Self.currentDisplays(), saved: saved, journal: journal)
    }

    private static func currentDisplays() -> [DisplayArea] { Engine.displayAreas.map { $0.reservingStrip() } }

    private func knownDisplays() -> [DisplayArea] {
        DisplayArea.keepingKnownBars(Self.currentDisplays(), from: desk.displays)
    }

    private var frontmostPID: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
        isRunning = true
        Engine.setAnswerTimeout(0.5)
        listen()
        NSWorkspace.shared.runningApplications.forEach { addSession($0, arrival: .existing) }
        onChange()
    }

    func stopAndRestoreWindows() {
        guard isRunning else { return }
        isRunning = false
        displaySettle?.cancel()
        tokens.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0); NotificationCenter.default.removeObserver($0) }
        tokens = []
        store.saveNow(desk.saved)
        _ = focusEpoch.advance()
        _ = engine.supersedeMoves()
        stopDragging()
        if !Self.currentDisplays().isEmpty { desk.displaysChanged(to: Self.currentDisplays()) }

        let moves = desk.restoreOrders().compactMap { move(for: $0) }
        let stuck = engine.restoreAndVerify(moves, attempts: 3, limit: 2)
        let restored = Set(moves.map(\.window.id)).subtracting(stuck.map(\.window.id))
        let left = desk.journal(ofUnrestored: Set(desk.records.keys).subtracting(restored))
            .keeping(windowsOwnedBy: Engine.windowOwners())
        do {
            if left.entries.isEmpty { try Journal.remove(at: Journal.defaultURL) } else { try left.save(to: Journal.defaultURL) }
        } catch { log.error("Could not update saved positions: \(error.localizedDescription, privacy: .public)") }
        log.info("Put back \(restored.count) windows, \(left.entries.count) left")
        sessions.values.forEach { $0.observer?.stop(); $0.settle?.cancel(); $0.refillCheck?.cancel(); $0.worker.stop() }
        sessions = [:]
    }

    private func listen() {
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping (Notification) -> Void) {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main, using: body))
        }
        func onApp(_ name: Notification.Name, _ body: @escaping (NSRunningApplication) -> Void) {
            on(NSWorkspace.shared.notificationCenter, name) {
                if let app = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { body(app) }
            }
        }
        onApp(NSWorkspace.didLaunchApplicationNotification) { [weak self] in self?.addLaunched($0) }
        onApp(NSWorkspace.didTerminateApplicationNotification) { [weak self] in self?.removeSession($0.processIdentifier) }
        onApp(NSWorkspace.didActivateApplicationNotification) { [weak self] app in
            self?.addSession(app, arrival: .opened)
            if let self, let session = self.sessions[app.processIdentifier] {
                session.activatedAt = self.now
                self.checkFocus(session)
            }
        }
        onApp(NSWorkspace.didHideApplicationNotification) { [weak self] in self?.setHidden($0, true) }
        onApp(NSWorkspace.didUnhideApplicationNotification) { [weak self] in self?.setHidden($0, false) }
        on(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in
            guard let self else { return }
            self.spaceChanged()
            self.sessions.values.forEach { self.refresh($0) }
            if let front = self.frontmostPID.flatMap({ self.sessions[$0] }) { self.checkFocus(front) }
        }
        on(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) { [weak self] _ in self?.displaysMayHaveChanged() }
        on(NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidWakeNotification) { [weak self] _ in self?.displaysMayHaveChanged() }
        on(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in self?.displaysMayHaveChanged() }
    }

    private func spaceChanged() {
        checkFullScreen()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if let self, self.isRunning { self.checkFullScreen() }
        }
    }

    private func checkFullScreen() {
        checkedFullScreen = desk.fullScreenWindows
        let showing = desk.displays(showing: Engine.framesOnScreen(of: checkedFullScreen))
        guard showing != fullScreenDisplays else { return }
        fullScreenDisplays = showing
        onChange()
    }

    private func addLaunched(_ app: NSRunningApplication) {
        addSession(app, arrival: .opened)
        for delay in [1.0, 4.0] where sessions[app.processIdentifier] == nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.addSession(app, arrival: .opened) }
        }
    }

    private func addSession(_ app: NSRunningApplication, arrival: Desk.Arrival) {
        let pid = app.processIdentifier
        guard isRunning, sessions[pid] == nil, pid != getpid(), pid > 0, !app.isTerminated,
              app.activationPolicy == .regular else { return }
        let session = Session(app)
        sessions[pid] = session
        if arrival == .opened || app.launchDate.map({ Date().timeIntervalSince($0) < 10 }) ?? false {
            desk.appLaunched(pid: pid, bundleID: session.bundleID, now: now)
        }
        session.observer = AppObserver(worker: session.worker) { [weak self, weak session] event in
            if let self, let session { self.receive(event, from: session) }
        }
        subscribe(session, attempt: 1, arrival: arrival)
    }

    private func subscribe(_ session: Session, attempt: Int, arrival: Desk.Arrival) {
        guard let observer = session.observer else { return refresh(session, arrival) }
        observer.subscribe { [weak self, weak session] succeeded in
            guard let self, let session, self.isCurrent(session) else { return }
            self.refresh(session, arrival)
            if !succeeded && attempt < 10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 * Double(attempt)) {
                    if self.isCurrent(session) { self.subscribe(session, attempt: attempt + 1, arrival: arrival) }
                }
            }
        }
    }

    private func isCurrent(_ session: Session) -> Bool { isRunning && sessions[session.worker.pid] === session }

    private func removeSession(_ pid: pid_t) {
        guard let session = sessions.removeValue(forKey: pid) else { return }
        session.observer?.stop()
        session.settle?.cancel()
        session.titleRead?.cancel()
        session.refillCheck?.cancel()
        session.worker.stop()
        handle(desk.remove(desk.ids(pid: pid), now: now), trigger: "app quit")
    }

    private func setHidden(_ app: NSRunningApplication, _ hidden: Bool) {
        handle(desk.setHidden(pid: app.processIdentifier, hidden, now: now), trigger: "hide")
    }

    private func receive(_ event: AppEvent, from session: Session) {
        guard isCurrent(session) else { return }
        switch event {
        case .windowCreated:
            refresh(session, .opened)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                if let self, self.isCurrent(session) { self.refresh(session, .opened) }
            }
        case .focusChanged: checkFocus(session)
        case .framesChanged(let element):
            if NSEvent.pressedMouseButtons != 0 {
                session.movedByUser = true
                followDrag(of: element, in: session)
            }
            refreshWhenSettled(session)
        case .stateChanged: refresh(session)
        case .titleChanged:
            if desk.workspaces.titleRules.contains(where: { $0.bundleID == session.bundleID }) {
                refresh(session)
            } else {
                readTitlesLater(session)
            }
        case .destroyed(let element):
            let gone = session.windows.values.filter { $0.isSameElement(as: element) }.map(\.id)
            gone.forEach { session.windows[$0] = nil; session.watched.remove($0) }
            handle(desk.remove(gone, now: now), trigger: "window closed")
        }
    }

    private func followDrag(of element: AXUIElement, in session: Session) {
        guard windowDrag == nil, let id = session.windows.first(where: { $0.value.isSameElement(as: element) })?.key,
              desk.records[id] != nil, desk.draggedWindow == nil || desk.draggedWindow == id else { return }
        guard !isReadingDrag else { return nextDrag = (session, id) }
        readDrag(id, in: session)
    }

    private func readDrag(_ id: WindowID, in session: Session) {
        guard let window = session.windows[id], let version = desk.records[id]?.version else { return }
        isReadingDrag = true
        let started = DispatchTime.now()
        let frameTime = 1 / Double(max(NSScreen.main?.maximumFramesPerSecond ?? 60, 30))
        session.worker.submit { [weak self] in
            let frame = session.worker.currentFrame(window)
            DispatchQueue.main.async {
                guard let self else { return }
                if let frame, self.isCurrent(session), self.windowDrag == nil, NSEvent.pressedMouseButtons == 1,
                   frame.insetBy(dx: -12, dy: -12).contains(Self.pointer), self.desk.isBeingMoved(id, at: frame, version: version) {
                    self.startDragging(id, in: session)
                } else if let frame, self.isCurrent(session), NSEvent.pressedMouseButtons != 0, self.isMouse(on: frame),
                   self.desk.dragging(id, at: frame, version: version) {
                    self.run(focusing: false, trigger: Self.dragTrigger)
                }
                DispatchQueue.main.asyncAfter(deadline: started + frameTime) {
                    self.isReadingDrag = false
                    guard let next = self.nextDrag else { return }
                    self.nextDrag = nil
                    if self.isCurrent(next.session) { self.readDrag(next.window, in: next.session) }
                }
            }
        }
    }

    private func isMouse(on frame: CGRect) -> Bool {
        let point = Self.pointer
        return frame.insetBy(dx: -12, dy: -12).contains(point) && desk.displays.contains { $0.usable.contains(point) }
    }

    private static let dragTrigger = "drag"

    private func startDragging(_ id: WindowID, in session: Session) {
        windowDrag = (WindowDrag(window: id), session)
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            if event.type == .leftMouseUp { self?.finishDragging() } else { self?.updateDragging() }
        }
        updateDragging()
    }

    private func updateDragging() {
        guard var current = windowDrag else { return }
        guard NSEvent.pressedMouseButtons & 1 != 0 else { return finishDragging() }
        current.drag.update(pointer: Self.pointer, desk: desk, now: now)
        windowDrag = current
        onDrag(current.drag)
        hoverCheck?.cancel()
        guard let next = current.drag.nextCheck else { return }
        let check = DispatchWorkItem { [weak self] in self?.updateDragging() }
        hoverCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + max(next - now, 0) + 0.005, execute: check)
    }

    private func finishDragging() {
        guard var drag = windowDrag?.drag, let session = windowDrag?.session else { return }
        drag.update(pointer: Self.pointer, desk: desk, now: now)
        stopDragging()
        guard let target = drag.target else { return }
        session.settle?.cancel()
        session.movedByUser = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.isRunning, self.desk.records[drag.window] != nil else { return }
            if (try? self.perform(.dropWindow(drag.window, target))) == nil { self.act("drop window") { _ in } }
            if self.isCurrent(session) { self.refreshWhenSettled(session) }
        }
    }

    private func stopDragging() {
        windowDrag = nil
        hoverCheck?.cancel()
        dragMonitor.map(NSEvent.removeMonitor)
        dragMonitor = nil
        onDrag(nil)
    }

    private func returnFocus(to front: WindowID, ifTakenBy raised: [WindowID]) {
        let owners = Dictionary(raised.compactMap { id in desk.records[id].map { ($0.info.pid, $0.info.bundleID) } }) { first, _ in first }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.isRunning, self.desk.workspaces.isVisible(front),
                  let active = NSWorkspace.shared.frontmostApplication?.processIdentifier, let thief = owners[active],
                  self.desk.records[front]?.info.pid != active,
                  !raised.contains(where: { self.desk.records[$0]?.home.contains(Self.pointer) == true }),
                  let target = self.targets([front]).first else { return }
            log.info("Raising a window of \(thief, privacy: .public) took focus, so its windows are no longer raised")
            self.appsThatStealFocus.insert(thief)
            target.worker.submit { target.worker.focus(target.window) }
        }
    }

    func restyle(_ action: Action) {
        guard (try? desk.perform(action)) != nil else { return }
        onChange()
        store.save(desk.saved)
    }

    func titles(of ids: [WindowID], patience: TimeInterval) -> [WindowID: String] {
        let lock = NSLock()
        let group = DispatchGroup()
        var titles: [WindowID: String] = [:]
        for target in targets(ids) {
            group.enter()
            target.worker.submit {
                let title = target.worker.title(target.window)
                lock.withLock { titles[target.window.id] = title }
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + patience)
        let found = lock.withLock { titles }
        return found
    }

    func readTitles(of ids: [WindowID], _ found: @escaping (WindowID, String?) -> Void) {
        for target in targets(ids) {
            target.worker.submit {
                let title = target.worker.title(target.window)
                DispatchQueue.main.async { found(target.window.id, title) }
            }
        }
    }

    func menuWindows(in tab: TabID) -> [MenuWindow] {
        let ids = desk.workspaces.windows(in: tab).filter { desk.records[$0] != nil }
        let found = titles(of: ids, patience: 0.15)
        return MenuWindow.labels(ids.map { id in
            let bundleID = desk.records[id]!.info.bundleID
            return (id, runningApp(bundleID)?.name ?? bundleID, found[id])
        })
    }

    func sortByTitle(bundleID: String) {
        for session in sessions.values where session.bundleID == bundleID {
            session.sortsTitles = true
            refresh(session)
        }
    }

    private func readTitlesLater(_ session: Session) {
        guard session.titleRead == nil else { return }
        let work = DispatchWorkItem { [weak self, weak session] in
            guard let self, let session, self.isCurrent(session) else { return }
            session.titleRead = nil
            self.refresh(session)
        }
        session.titleRead = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    private func refreshWhenSettled(_ session: Session) {
        session.settle?.cancel()
        let work = DispatchWorkItem { [weak self, weak session] in
            guard let self, let session, self.isCurrent(session) else { return }
            if NSEvent.pressedMouseButtons != 0 { return self.refreshWhenSettled(session) }
            if self.windowDrag != nil { self.finishDragging() }
            self.refresh(session)
        }
        session.settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func refresh(_ session: Session, _ arrival: Desk.Arrival = .existing) {
        if arrival == .opened { session.arrival = .opened }
        guard !session.isReading else { return session.readsAgain = true }
        session.isReading = true
        let arrival = session.arrival
        session.arrival = .existing
        let versions = desk.confirmedVersions(pid: session.worker.pid)
        let readsTitles = desk.workspaces.titleRules.contains { $0.bundleID == session.bundleID }
            || !desk.workspaces.slots(for: session.bundleID).isEmpty
        let known = Set(desk.ids(pid: session.worker.pid))
        session.worker.submit { [weak self] in
            let snapshot = session.worker.snapshot(readingTitles: readsTitles, known: known)
            DispatchQueue.main.async {
                self?.apply(snapshot, to: session, arrival: arrival, versions: versions, readsTitles: readsTitles)
            }
        }
    }

    private func apply(_ snapshot: [WindowSnapshot]?, to session: Session, arrival: Desk.Arrival,
                       versions: [WindowID: Int], readsTitles: Bool) {
        session.isReading = false
        guard isCurrent(session) else { return }
        defer {
            if session.readsAgain {
                session.readsAgain = false
                refresh(session)
            }
        }
        guard let snapshot else {
            session.failedReads += 1
            handle(adoptFullScreenWindows(of: session, except: []), trigger: "full screen")
            if arrival == .opened { session.arrival = .opened }
            if session.failedReads <= 5 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(session.failedReads)) { [weak self] in
                    if let self, self.isCurrent(session) { self.refresh(session) }
                }
            }
            return
        }
        session.failedReads = 0
        guard displaySettle == nil, knownDisplays() == desk.displays else { return displaysMayHaveChanged() }

        let known = snapshot.filter { $0.isStandard || $0.isDialog || desk.records[$0.window.id] != nil }
        let unseen = known.filter { desk.records[$0.window.id] == nil }
        for item in known { session.windows[item.window.id] = item.window }
        for item in known where !session.watched.contains(item.window.id) || readsTitles != session.watchesTitles {
            session.watched.insert(item.window.id)
            session.observer?.watch(item.window, title: readsTitles)
        }
        session.watchesTitles = readsTitles

        let isPressed = NSEvent.pressedMouseButtons != 0
        var outcome = desk.observe(known.map {
            WindowInfo(id: $0.window.id, pid: session.worker.pid, bundleID: session.bundleID, frame: $0.window.frame,
                       isMinimized: $0.isMinimized, isFullScreen: $0.isFullScreen, isResizable: $0.isResizable ?? true, title: $0.title,
                       isDialog: !$0.isStandard && ($0.isDialog || desk.isDialog($0.window.id)))
        }, arrival: arrival, versions: isPressed ? [:] : versions, byUser: session.movedByUser && !isPressed,
        sortsTitles: readsTitles && session.sortsTitles, now: now)
        let isNew = unseen.contains { $0.isStandard || desk.records[$0.window.id] != nil }
        if !isPressed { session.movedByUser = false }
        if readsTitles { session.sortsTitles = false }

        let missing = Set(desk.ids(pid: session.worker.pid)).subtracting(snapshot.map(\.window.id))
        if !missing.isEmpty {
            let owners = Engine.windowOwners()
            let gone = missing.filter { owners[$0] != session.worker.pid }
            gone.forEach { session.windows[$0] = nil; session.watched.remove($0) }
            let removed = desk.remove(gone.sorted(), now: now)
            outcome = Outcome(needsPlan: outcome.needsPlan || removed.needsPlan, refocus: outcome.refocus || removed.refocus,
                              isWaiting: outcome.isWaiting)
        }
        let fullScreen = adoptFullScreenWindows(of: session, except: Set(snapshot.map(\.window.id)))
        outcome = Outcome(needsPlan: outcome.needsPlan || fullScreen.needsPlan, refocus: outcome.refocus || fullScreen.refocus,
                          isWaiting: outcome.isWaiting || fullScreen.isWaiting)
        if session.app.isHidden { _ = desk.setHidden(pid: session.worker.pid, true, now: now) }
        handle(outcome, trigger: "windows changed")
        if outcome.isWaiting {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                if let self, self.isCurrent(session) { self.refresh(session, arrival) }
            }
        }
        if isNew && !outcome.isWaiting { checkFocus(session) }
        if unseen.contains(where: { $0.isStandard && desk.records[$0.window.id] != nil }) { windowArrived(in: session) }
        if session.bundleID == ChromePageKeeper.app { chromePages.changed(session.worker.pid) { [weak self] in self?.desk } }
    }

    func followChromeSetting() {
        let isOn = desk.workspaces.settings.reopensChromePages
        guard isOn != chromePages.isOn else { return }
        chromePages.setOn(isOn)
        guard let session = sessions.values.first(where: { $0.bundleID == ChromePageKeeper.app }),
              !desk.isOpeningQuietly(session.worker.pid, now: now) else { return }
        chromePages.changed(session.worker.pid, after: 0) { [weak self] in self?.desk }
    }

    private func windowArrived(in session: Session) {
        if session.refill == nil {
            session.refill = WindowRefill(missing: desk.missingWindows(pid: session.worker.pid, now: now), now: now)
            if session.bundleID == ChromePageKeeper.app, desk.isOpeningQuietly(session.worker.pid, now: now) {
                DispatchQueue.main.asyncAfter(deadline: .now() + WindowRefill.restorePatience) { [weak self] in
                    guard let self, self.isCurrent(session) else { return }
                    self.chromePages.fillBlankWindows(session.worker.pid) { [weak self] in self?.desk }
                }
            }
        } else {
            session.refill?.windowArrived(now: now)
        }
        openMissingWindows(of: session)
    }

    private func openMissingWindows(of session: Session) {
        session.refillCheck?.cancel()
        guard isCurrent(session), !session.isOpeningWindow, let step = session.refill?.next(missing: desk.missingWindows(pid: session.worker.pid, now: now), now: now) else { return }
        switch step {
        case .done: break
        case .wait(let delay):
            let check = DispatchWorkItem { [weak self, weak session] in
                if let self, let session { self.openMissingWindows(of: session) }
            }
            session.refillCheck = check
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
        case .open:
            session.isOpeningWindow = true
            let isOpeningPages = session.bundleID == ChromePageKeeper.app && desk.nextNumber(of: session.bundleID).map { number in
                chromePages.openWindow(number, session.worker.pid) { [weak self] opened in
                    if opened { self?.finishOpening(true, in: session) } else { self?.pressNewWindow(in: session) }
                }
            } ?? false
            if !isOpeningPages { pressNewWindow(in: session) }
        }
    }

    private func pressNewWindow(in session: Session) {
        session.worker.submit { [weak self] in
            let opened = session.worker.openNewWindow()
            DispatchQueue.main.async { self?.finishOpening(opened, in: session) }
        }
    }

    private func finishOpening(_ opened: Bool, in session: Session) {
        if !opened { session.refill?.stop() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (opened ? 1 : 0)) { [weak self] in
            session.isOpeningWindow = false
            self?.openMissingWindows(of: session)
        }
    }

    private func adoptFullScreenWindows(of session: Session, except seen: Set<WindowID>) -> Outcome {
        guard displaySettle == nil else { return Outcome() }
        let pid = session.worker.pid
        let found = Engine.fullScreenWindowsOnOtherSpaces(among: desk.unseenWindows(pid: pid).subtracting(seen), of: pid)
        guard !found.isEmpty else { return Outcome() }
        return desk.observe(found.sorted { $0.key < $1.key }.map { id, frame in
            WindowInfo(id: id, pid: pid, bundleID: session.bundleID, frame: frame, isFullScreen: true, isUnread: true)
        }, arrival: .existing, versions: [:], now: now)
    }

    private func checkFocus(_ session: Session) {
        let click = session.bundleID == Workspaces.finder ? recentClick() : nil
        session.worker.submit { [weak self] in
            let id = session.worker.focusedWindowID()
            let isOnDesktop = click.map(session.worker.isDesktop) ?? false
            DispatchQueue.main.async {
                guard let self, let id, self.isCurrent(session) else { return }
                if isOnDesktop && self.now - session.activatedAt < Self.desktopClickPeriod { return }
                self.focusMoved(to: id, in: session, mayWait: true)
            }
        }
    }

    private func recentClick() -> CGPoint? {
        let isRecent = [CGEventType.leftMouseDown, .rightMouseDown].contains {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < Self.desktopClickPeriod
        }
        return isRecent ? Self.pointer : nil
    }

    static var pointer: CGPoint {
        let location = NSEvent.mouseLocation
        return CGPoint(x: location.x, y: CGDisplayBounds(CGMainDisplayID()).height - location.y)
    }

    private func focusMoved(to id: WindowID, in session: Session, mayWait: Bool) {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == session.worker.pid else { return }
        guard desk.records[id] != nil else {
            if mayWait { refresh(session, .opened) }
            return
        }
        guard !desk.workspaces.isVisible(id), let previous = desk.focused, previous != id else {
            handle(desk.focusChanged(to: id, previousIsGone: false, now: now), trigger: "focus")
            return
        }
        if mayWait && session.windows[previous] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                if let self, self.isCurrent(session) { self.focusMoved(to: id, in: session, mayWait: false) }
            }
            return
        }
        let owner = desk.records[previous]?.info.pid
        let isGone = owner == nil || Engine.windowOwners()[previous] == nil
            || desk.records[previous]?.info.isMinimized == true
            || owner.flatMap { sessions[$0] }.map { $0.app.isHidden || $0.app.isTerminated } ?? true
        handle(desk.focusChanged(to: id, previousIsGone: isGone, now: now), trigger: "focus")
    }

    private func handle(_ change: Outcome, trigger: String) {
        if desk.fullScreenWindows != checkedFullScreen { checkFullScreen() }
        let hasLeft = desk.leaveEmptyOthers()
        let outcome = Outcome(needsPlan: change.needsPlan || hasLeft, refocus: (change.refocus || hasLeft) && !isTypingInTabtop())
        onChange()
        if desk.journalChanged {
            _ = saveJournalIfNeeded()
            store.save(desk.saved)
        }
        if outcome.needsPlan || outcome.refocus { run(focusing: outcome.refocus, trigger: trigger) }
        if outcome.needsPlan { store.save(desk.saved) }
        let empty = desk.emptyFocusedTab
        if empty == nil || outcome.refocus { onEmptyTab(empty) }
    }

    enum Focusing { case whenViewChanges, whenOutOfView, always, never, onlyIfLost }

    @discardableResult
    func perform(_ action: Action, focusing: Focusing? = nil) throws -> ActionResult {
        var next = desk
        let result = try next.perform(action)
        adopt(next, after: [action], trigger: action.kind.rawValue, focusing: focusing ?? action.focusing)
        return result
    }

    func adopt(_ next: Desk, after actions: [Action], trigger: String, focusing: Focusing) {
        act(trigger, focusing) { $0 = next }
        let replacesRules = actions.contains { $0.kind == .applyConfig }
        Set(actions.compactMap(\.titleRuleApp) + (replacesRules ? desk.workspaces.titleRules.map(\.bundleID) : [])).forEach(sortByTitle)
    }

    func refocus() { act("focus", .always) { _ in } }

    private func act(_ trigger: String, _ focusing: Focusing = .whenViewChanges, _ change: (inout Desk) -> Void) {
        let started = DispatchTime.now().uptimeNanoseconds
        func view() -> (TabID?, Bool) {
            let strip = desk.workspaces.focusedStrip
            return (strip?.activeID, strip.map { desk.workspaces.desktops.contains($0.display) } ?? false)
        }
        let before = view()
        let watched = desk.focused.flatMap { desk.workspaces.isVisible($0) ? $0 : nil }
        change(&desk)
        desk.userActed()
        _ = desk.leaveEmptyOthers()
        let changed = view() != before
        onChange()
        retries = 0
        let lostFocus = watched.map { !desk.workspaces.isVisible($0) } ?? false
        let asksForFocus: Bool
        switch focusing {
        case .whenViewChanges: asksForFocus = changed || lostFocus
        case .whenOutOfView: asksForFocus = changed || lostFocus || frontmostPID.map { !desk.isInView(pid: $0) } ?? true
        case .always: asksForFocus = true
        case .never: asksForFocus = false
        case .onlyIfLost: asksForFocus = lostFocus
        }
        run(focusing: asksForFocus, trigger: trigger, started: started)
        store.save(desk.saved)
        for session in sessions.values where !session.watchesTitles && !desk.workspaces.slots(for: session.bundleID).isEmpty {
            refresh(session)
        }
        let empty = desk.emptyFocusedTab
        if empty == nil || [.whenViewChanges, .whenOutOfView, .always].contains(focusing) && (changed || lostFocus) { onEmptyTab(empty) }
    }

    func pick(bundleID: String, launch: () -> Void) {
        var pick = Desk.Pick.launch
        act("pick app", .always) { pick = $0.pick(bundleID, now: now) }
        switch pick {
        case .moved: break
        case .launch: launch()
        case .openWindow: openWindow(of: bundleID)
        }
    }

    private func openWindow(of bundleID: String) {
        guard let id = desk.lastUsed(bundleID), let pid = desk.records[id]?.info.pid, let session = sessions[pid] else { return }
        func fallBack() {
            guard desk.isExpecting(bundleID) else { return }
            act("pick app", .always) { _ = $0.bringLastUsed(bundleID) }
        }
        session.worker.submit { [weak self] in
            let opened = session.worker.openNewWindow()
            DispatchQueue.main.asyncAfter(deadline: .now() + (opened ? Self.newWindowPatience : 0)) {
                if self != nil { fallBack() }
            }
        }
    }

    func appNames(for tab: TabID) -> (bundleIDs: [String], isOpen: Bool) {
        let open = desk.apps(in: tab)
        return open.isEmpty ? (desk.workspaces.assignedApps(to: tab), false) : (open, true)
    }

    func runningApp(_ bundleID: String) -> (name: String, icon: NSImage?)? {
        sessions.values.first { $0.bundleID == bundleID }.map { ($0.app.localizedName ?? bundleID, $0.icon) }
    }

    func appIcon(for tab: TabID) -> NSImage? {
        guard let window = desk.workspaces.mostRecent(in: tab), let pid = desk.records[window]?.info.pid else { return nil }
        return sessions[pid]?.icon
    }

    private func targets(_ ids: [WindowID]) -> [(worker: AppWorker, window: ManagedWindow)] {
        ids.compactMap { id in
            guard let pid = desk.records[id]?.info.pid, let session = sessions[pid], let window = session.windows[id] else { return nil }
            return (session.worker, window)
        }
    }

    private func focusJob(for id: WindowID) -> (worker: AppWorker, perform: () -> Void)? {
        if let target = targets([id]).first { return (target.worker, { target.worker.focus(target.window) }) }
        guard let worker = desk.records[id].flatMap({ sessions[$0.info.pid] })?.worker else { return nil }
        return (worker, worker.bringToFront)
    }

    private func move(for order: MoveOrder) -> Move? {
        guard let pid = desk.records[order.window]?.info.pid, let session = sessions[pid],
              let window = session.windows[order.window] else { return nil }
        return Move(worker: session.worker, window: window, target: order.origin, size: order.size)
    }

    private func saveJournalIfNeeded() -> Bool {
        guard desk.journalChanged else { return true }
        do {
            try desk.journal().save(to: Journal.defaultURL)
            return true
        } catch {
            desk.journalFailed()
            log.error("Could not save window positions, so nothing was moved: \(error.localizedDescription, privacy: .public)")
            onSaveFailure(error)
            return false
        }
    }

    private func run(focusing: Bool, trigger: String, started: UInt64 = DispatchTime.now().uptimeNanoseconds) {
        guard isRunning, displaySettle == nil, saveJournalIfNeeded() else { return }
        let plan = desk.plan(focusing: focusing, now: now)
        onChange()
        guard !plan.isEmpty else { return }

        func batch(_ orders: [MoveOrder]) -> (moves: [Move], orders: [MoveOrder]) {
            let pairs = orders.compactMap { order in move(for: order).map { ($0, order) } }
            return (pairs.map(\.0), pairs.map(\.1))
        }
        let shows = batch(plan.shows)
        let parks = batch(plan.parks)
        let engine = engine
        let epoch = engine.supersedeMoves()
        let focus = plan.focus.flatMap(focusJob)
        let raised = plan.raises.filter { !appsThatStealFocus.contains(desk.records[$0]?.info.bundleID ?? "") }
        let raises = targets(raised)
        let focusesFloater = plan.focus.map { desk.records[$0]?.tile == nil } ?? false
        func raiseFloaters() { raises.forEach { target in target.worker.submit { target.worker.raise(target.window) } } }
        if plan.focusesDesktop, let finder = sessions.values.first(where: { $0.bundleID == Workspaces.finder })?.worker {
            _ = focusEpoch.advance()
            finder.submit { finder.bringToFront() }
        }
        let focusEpoch = focusEpoch
        let focusTurn = focus == nil ? focusEpoch.current : focusEpoch.advance()

        func confirming(_ orders: [MoveOrder], shown: Bool) -> (Int, Bool, CGRect?) -> Void {
            { index, succeeded, landed in
                guard succeeded else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.desk.confirm(orders[index], landed: landed, asShown: shown),
                          self.desk.draggedWindow == nil else { return }
                    self.run(focusing: false, trigger: "minimum size")
                }
            }
        }
        let onShown = confirming(shows.orders, shown: true)
        let onParked = confirming(parks.orders, shown: false)
        let highlighted = Engine.milliseconds(since: started)

        queue.async { [weak self] in
            let show = engine.perform(shows.moves, limit: 0.1, epoch: epoch, keepingAnimationsOff: true, onMoved: onShown)
            let shownAfter = Engine.milliseconds(since: started)
            if focus == nil || focusesFloater { raiseFloaters() }
            if let focus {
                focus.worker.submit {
                    guard focusEpoch.current == focusTurn else { return }
                    focus.perform()
                    if !focusesFloater { raiseFloaters() }
                }
            }
            if let front = plan.focus, !raised.isEmpty {
                DispatchQueue.main.async { self?.returnFocus(to: front, ifTakenBy: raised) }
            }
            guard engine.isCurrent(epoch) else { return }
            let park = engine.perform(parks.moves, limit: 0.1, epoch: epoch, keepingAnimationsOff: true, onMoved: onParked)
            if trigger == Self.dragTrigger { return }
            switchLog.info("""
                \(trigger, privacy: .public): highlight \(highlighted, format: .fixed(precision: 1)) ms, \
                shown \(shownAfter, format: .fixed(precision: 1)) ms, \
                done \(Engine.milliseconds(since: started), format: .fixed(precision: 1)) ms, \
                \(shows.moves.count) shown, \(parks.moves.count) parked, \(show.late.count + park.late.count) late
                """)
            DispatchQueue.main.async { self?.retryIfNeeded(epoch) }
        }
    }

    private func retryIfNeeded(_ epoch: Int) {
        guard engine.isCurrent(epoch) else { return }
        guard desk.hasUnfinishedMoves else { return retries = 0 }
        guard retries < 3 else { return }
        retries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 * Double(retries)) { [weak self] in
            if let self, self.engine.isCurrent(epoch) { self.run(focusing: false, trigger: "retry") }
        }
    }

    private func displaysMayHaveChanged() {
        guard isRunning else { return }
        displaySettle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.displaysSettled() }
        displaySettle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func displaysSettled() {
        displaySettle = nil
        let displays = knownDisplays()
        guard !displays.isEmpty else { return }
        desk.displaysChanged(to: displays)
        retries = 0
        onDisplaysChanged()
        onChange()
        run(focusing: false, trigger: "displays")
        store.save(desk.saved)
        sessions.values.forEach { refresh($0) }
    }
}

extension Action {
    var focusing: WindowManager.Focusing {
        switch kind {
        case .selectTab: return .whenOutOfView
        case .focusWindow, .focusSide, .floatWindow, .maximizeWindow, .fillScreen: return .always
        case .change, .setShortcut, .clearShortcut, .resetShortcuts, .applyDefaults, .moveRule, .removeRule, .applyConfig: return .never
        default: return .whenViewChanges
        }
    }
}

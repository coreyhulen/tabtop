// SPDX-License-Identifier: MIT

import AppKit
import ServiceManagement
import SwiftUI
import TabtopControl
import TileCore
import TileEngine
import UniformTypeIdentifiers

enum LoginStatus {
    case off, on, needsApproval

    static func current() -> LoginStatus {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }
}

struct AppLook: Equatable {
    let name: String
    let icon: NSImage?
}

struct SettingsState: Equatable {
    struct TabChoice: Equatable, Identifiable {
        let id: TabID
        let name: String
        var layout = LayoutKind.even
    }
    struct AIChange: Equatable, Identifiable {
        let id: Int
        let date: Date
        let client: String
        let summary: String
    }
    var settings = Preferences()
    var rules: [RuleRow] = []
    var tabs: [TabChoice] = []
    var looks: [String: AppLook] = [:]
    var aiChanges: [AIChange] = []
    var connections: [AIApp: AIConnections.Status] = [:]
    var command = ""
    var canUndoImport = false
    var update = UpdateStatus.unknown
}

enum NewRuleKind: String, CaseIterable, Identifiable {
    case all = "All windows"
    case window = "One window"
    case title = "Title contains"
    var id: Self { self }
}

enum RuleArrangement: Hashable {
    case tile, area(Int), float

    init(_ row: RuleRow, in layout: LayoutKind) { self = row.floats ? .float : layout.shownArea(row.area).map(Self.area) ?? .tile }

    func explanation(in layout: LayoutKind) -> String {
        switch self {
        case .tile: return "Tiled wherever there is room"
        case .area(let area): return layout == .free ? "This tab's layout is free, so it has no areas" : "Tiled in this area of the tab: \(layout.areaTitle(area))"
        case .float: return "Floats over the layout"
        }
    }
}

struct SetupPanels {
    let save: (_ name: String, _ done: @escaping (URL) -> Void) -> Void
    let open: (_ done: @escaping (URL) -> Void) -> Void

    static let none = SetupPanels(save: { _, _ in }, open: { _ in })

    static func attached(to window: @escaping () -> NSWindow?) -> SetupPanels {
        func show(_ panel: NSSavePanel, _ done: @escaping (URL) -> Void) {
            guard let window = window() else { return }
            panel.allowedContentTypes = [.json]
            panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            panel.beginSheetModal(for: window) { answer in
                panel.orderOut(nil)
                if answer == .OK, let url = panel.url { DispatchQueue.main.async { done(url) } }
            }
        }
        return SetupPanels(save: { name, done in
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name
            show(panel, done)
        }, open: { done in
            let panel = NSOpenPanel()
            panel.prompt = "Check"
            panel.message = "Choose a Tabtop setup file. You see what would change before anything does."
            show(panel, done)
        })
    }
}

final class SettingsModel: ObservableObject {
    @Published var state: SettingsState
    @Published var apps: [InstalledApp]
    @Published var login: LoginStatus
    @Published var loginProblem: String?
    @Published var command: CommandLink.Status
    @Published var commandProblem: String?
    @Published var undoProblem: String?
    @Published var updateProblem: String?
    @Published var aiApp = AIApp.claudeCode
    @Published var importing: WaitingImport?
    @Published var setupProblem: String?
    @Published private(set) var undoLosesChanges = false
    private(set) var stepsToForce = 0
    @Published var recording: ShortcutAction?
    @Published var shortcutProblem: String?
    @Published var hasAccess: Bool

    struct WaitingImport: Identifiable {
        let id = UUID()
        let name: String
        let config: Config
        let summary: SetupSummary
    }

    private let perform: (Action) throws -> ActionResult
    var readSetup: (String) throws -> SetupFile = { _ in throw ControlError.failed("Tabtop is not ready.") }
    var setupText: () throws -> String = { "" }
    var panels = SetupPanels.none
    var pauseShortcuts: (Bool) -> Void = { _ in }
    private let loginStatus: () -> LoginStatus
    private let commandStatus: () -> CommandLink.Status
    private let accepts: (Shortcut) -> Bool
    private let taken: () -> Set<Shortcut>
    private var keyMonitor: Any?

    init(state: SettingsState, apps: [InstalledApp] = [], loginStatus: @escaping () -> LoginStatus = LoginStatus.current,
         commandStatus: @escaping () -> CommandLink.Status, hasAccess: Bool = Engine.isTrusted,
         accepts: @escaping (Shortcut) -> Bool = HotKeys.accepts, taken: @escaping () -> Set<Shortcut> = HotKeys.usedByMacOS,
         perform: @escaping (Action) throws -> ActionResult) {
        self.state = state
        self.apps = apps
        self.loginStatus = loginStatus
        self.commandStatus = commandStatus
        self.hasAccess = hasAccess
        self.accepts = accepts
        self.taken = taken
        self.perform = perform
        login = loginStatus()
        command = commandStatus()
    }

    func act(_ action: Action) { _ = try? perform(action) }

    private func problem(with action: Action) -> String? {
        do { _ = try perform(action) } catch { return Self.explain(error) }
        return nil
    }

    private static func explain(_ error: Error) -> String { (error as? ControlError)?.message ?? (error as? ActionError)?.message ?? error.localizedDescription }

    func refreshStatus() {
        login = loginStatus()
        command = commandStatus()
        hasAccess = Engine.isTrusted
    }

    func setLogin(_ value: Bool) {
        loginProblem = problem(with: .openAtLogin(value))
        login = loginStatus()
    }

    func undoAIChange(_ id: Int) {
        guard let index = state.aiChanges.firstIndex(where: { $0.id == id }) else { return }
        undo(steps: index + 1, force: false)
    }

    func undoAnyway() { undo(steps: stepsToForce, force: true) }

    private func undo(steps: Int, force: Bool) {
        stepsToForce = steps
        undoProblem = problem(with: .undoAI(steps: steps, force: force))
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func checkForUpdates() { updateProblem = problem(with: .checkForUpdates) }
    func installUpdate() { updateProblem = problem(with: .installUpdate) }

    func installCommand() {
        commandProblem = problem(with: .installCommand)
        command = commandStatus()
    }

    func exportSetup() {
        setupProblem = nil
        panels.save(Self.exportName(Date())) { [weak self] url in
            guard let self else { return }
            do { try Data(self.setupText().utf8).write(to: url, options: .atomic) } catch { self.setupProblem = "Could not save the file: \(Self.explain(error))" }
        }
    }

    static func exportName(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return "Tabtop Setup \(format.string(from: date)).json"
    }

    func chooseSetup() {
        setupProblem = nil
        panels.open { [weak self] url in self?.check(url) }
    }

    func check(_ url: URL) {
        do {
            let file = try readSetup(try Runner.read(url.path))
            importing = WaitingImport(name: url.lastPathComponent, config: file.config, summary: file.summary)
        } catch { setupProblem = Self.explain(error) }
    }

    func cancelImport() { importing = nil }

    func finishImport() {
        guard let waiting = importing else { return }
        importing = nil
        undoLosesChanges = false
        setupProblem = problem(with: .applyConfig(waiting.config))
    }

    func undoImport() {
        setupProblem = problem(with: .undoImport(force: undoLosesChanges))
        undoLosesChanges = setupProblem != nil
    }

    func setting<Value>(_ path: KeyPath<Preferences, Value>, _ change: @escaping (Value) -> SettingChange) -> Binding<Value> {
        Binding(get: { self.state.settings[keyPath: path] }, set: { self.act(.change(change($0))) })
    }

    func look(_ bundleID: String) -> AppLook { state.looks[bundleID] ?? AppLook(name: bundleID, icon: nil) }

    func setTab(_ tab: TabID?, for rule: AppRule) {
        if let tab { act(.moveRule(rule, to: tab)) } else if case .all(let bundleID) = rule { act(.unassignApp(bundleID)) }
    }

    func arrange(_ row: RuleRow, _ choice: RuleArrangement) {
        if row.floats != (choice == .float) { act(.floatRule(row.rule, choice == .float)) }
        if case .all = row.rule { return }
        guard choice != .float else { return }
        if case .area(let area) = choice { act(.setRuleArea(row.rule, area)) } else if row.area != nil { act(.setRuleArea(row.rule, nil)) }
    }

    func add(_ kind: NewRuleKind, _ bundleID: String, title: String, tab: TabID) {
        switch kind {
        case .all: act(.assignApp(bundleID, to: tab))
        case .window: act(.addWindowRule(bundleID, to: tab))
        case .title: act(.addTitleRule(bundleID, contains: title, to: tab))
        }
    }

    func layout(of tab: TabID?) -> LayoutKind { state.tabs.first { $0.id == tab }?.layout ?? .free }

    func startRecording(_ action: ShortcutAction) {
        stopRecording()
        shortcutProblem = nil
        recording = action
        pauseShortcuts(true)
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording != nil else { return event }
            self.record(event)
            return nil
        }
    }

    func stopRecording() {
        guard recording != nil else { return }
        recording = nil
        keyMonitor.map(NSEvent.removeMonitor)
        keyMonitor = nil
        pauseShortcuts(false)
    }

    private func record(_ event: NSEvent) {
        guard let action = recording else { return }
        let flags = event.modifierFlags
        let held: [(NSEvent.ModifierFlags, Shortcut.Modifiers)] = [
            (.command, .command), (.control, .control), (.option, .option), (.shift, .shift),
        ]
        let modifiers = held.reduce(into: Shortcut.Modifiers()) { if flags.contains($1.0) { $0.insert($1.1) } }
        let isEscape = event.keyCode == 53 && modifiers.isEmpty
        if !isEscape { set(Shortcut(Int(event.keyCode), modifiers), for: action) }
        stopRecording()
    }

    func set(_ shortcut: Shortcut, for action: ShortcutAction) {
        shortcutProblem = nil
        var shortcuts = state.settings.shortcuts
        do {
            try shortcuts.set(shortcut, for: action)
            if taken().contains(shortcut) { throw Shortcuts.Problem.usedByMacOS }
            if !accepts(shortcut) { throw Shortcuts.Problem.refused }
            act(.setShortcut(action, shortcut))
        } catch {
            shortcutProblem = (error as? Shortcuts.Problem ?? .refused).explained(shortcut)
        }
    }

    func clear(_ action: ShortcutAction) {
        shortcutProblem = nil
        act(.clearShortcut(action))
    }

    func restoreShortcuts() {
        shortcutProblem = nil
        act(.resetShortcuts)
    }
}

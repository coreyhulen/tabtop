import AppKit
import ServiceManagement
import SwiftUI
import TileCore
import TileEngine

struct LoginItem {
    enum Status { case off, on, needsApproval }
    var status: () -> Status
    var set: (Bool) throws -> Void

    static let real = LoginItem(
        status: {
            switch SMAppService.mainApp.status {
            case .enabled: return .on
            case .requiresApproval: return .needsApproval
            default: return .off
            }
        },
        set: { if $0 { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } })
}

struct AppLook: Equatable {
    let name: String
    let icon: NSImage?
}

struct SettingsState: Equatable {
    struct TabChoice: Equatable, Identifiable {
        let id: TabID
        let name: String
    }
    var settings = Preferences()
    var rules: [RuleRow] = []
    var tabs: [TabChoice] = []
    var looks: [String: AppLook] = [:]
}

enum NewRuleKind: String, CaseIterable, Identifiable {
    case all = "All windows"
    case window = "One window"
    case title = "Title contains"
    var id: Self { self }
}

final class SettingsModel: ObservableObject {
    @Published var state: SettingsState
    @Published var apps: [InstalledApp]
    @Published var login: LoginItem.Status
    @Published var loginProblem: String?
    @Published var recording: ShortcutAction?
    @Published var shortcutProblem: String?
    @Published var hasAccess: Bool

    let change: (_ change: @escaping (inout Desk) -> Void) -> Void
    var sortTitles: (String) -> Void = { _ in }
    var pauseShortcuts: (Bool) -> Void = { _ in }
    private let loginItem: LoginItem
    private let accepts: (Shortcut) -> Bool
    private let taken: () -> Set<Shortcut>
    private var keyMonitor: Any?

    init(state: SettingsState, apps: [InstalledApp] = [], loginItem: LoginItem = .real, hasAccess: Bool = Engine.isTrusted,
         accepts: @escaping (Shortcut) -> Bool = HotKeys.accepts, taken: @escaping () -> Set<Shortcut> = HotKeys.usedByMacOS,
         change: @escaping (_ change: @escaping (inout Desk) -> Void) -> Void) {
        self.state = state
        self.apps = apps
        self.loginItem = loginItem
        self.hasAccess = hasAccess
        self.accepts = accepts
        self.taken = taken
        self.change = change
        login = loginItem.status()
    }

    func refreshStatus() {
        login = loginItem.status()
        hasAccess = Engine.isTrusted
    }

    func setLogin(_ value: Bool) {
        loginProblem = nil
        do { try loginItem.set(value) } catch { loginProblem = "macOS did not change this: \(error.localizedDescription)" }
        login = loginItem.status()
    }

    func setting<Value>(_ path: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(get: { self.state.settings[keyPath: path] },
                set: { value in self.change { $0.changeSettings { $0[keyPath: path] = value } } })
    }

    func look(_ bundleID: String) -> AppLook { state.looks[bundleID] ?? AppLook(name: bundleID, icon: nil) }

    func setTab(_ tab: TabID?, for rule: AppRule) {
        change { $0.setTab(tab, for: rule) }
        if case .title(let bundleID, _) = rule { sortTitles(bundleID) }
    }

    func add(_ kind: NewRuleKind, _ bundleID: String, title: String, tab: TabID) {
        switch kind {
        case .all: change { $0.assignApp(bundleID, to: tab) }
        case .window: change { $0.addWindowRule(bundleID, to: tab) }
        case .title:
            change { $0.workspaces.addTitleRule(bundleID: bundleID, contains: title, tab: tab) }
            sortTitles(bundleID)
        }
    }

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
            change { $0.changeSettings { $0.shortcuts = shortcuts } }
        } catch {
            shortcutProblem = Self.explain(error as? Shortcuts.Problem ?? .refused, shortcut)
        }
    }

    private static func explain(_ problem: Shortcuts.Problem, _ shortcut: Shortcut) -> String {
        switch problem {
        case .tooPlain: return "\(shortcut.label) would block normal typing. Use at least two of ⌃ ⌥ ⇧ ⌘, including ⌃ or ⌘."
        case .used(let action): return "\(shortcut.label) is already used for “\(action.title)”. Clear that one first."
        case .usedByMacOS: return "macOS already uses \(shortcut.label). Nothing was changed."
        case .refused: return "macOS did not accept \(shortcut.label). Nothing was changed."
        }
    }

    func clear(_ action: ShortcutAction) {
        shortcutProblem = nil
        change { $0.changeSettings { $0.shortcuts.clear(action) } }
    }

    func restoreShortcuts() {
        shortcutProblem = nil
        change { $0.changeSettings { $0.shortcuts = Shortcuts() } }
    }
}

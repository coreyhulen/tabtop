import AppKit
import ServiceManagement
import SwiftUI
import TabtopControl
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
    @Published var commandNote: String?
    @Published var undoProblem: String?
    private(set) var stepsToForce = 0
    @Published var recording: ShortcutAction?
    @Published var shortcutProblem: String?
    @Published var hasAccess: Bool

    let perform: (Action) -> Void
    var undoAIChanges: (_ steps: Int, _ force: Bool) throws -> Void = { _, _ in }
    var pauseShortcuts: (Bool) -> Void = { _ in }
    private let loginItem: LoginItem
    private let accepts: (Shortcut) -> Bool
    private let taken: () -> Set<Shortcut>
    private var keyMonitor: Any?

    init(state: SettingsState, apps: [InstalledApp] = [], loginItem: LoginItem = .real, hasAccess: Bool = Engine.isTrusted,
         accepts: @escaping (Shortcut) -> Bool = HotKeys.accepts, taken: @escaping () -> Set<Shortcut> = HotKeys.usedByMacOS,
         perform: @escaping (Action) -> Void) {
        self.state = state
        self.apps = apps
        self.loginItem = loginItem
        self.hasAccess = hasAccess
        self.accepts = accepts
        self.taken = taken
        self.perform = perform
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

    static var command: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(CommandLink.name)") }

    func undoAIChange(_ id: Int) {
        guard let index = state.aiChanges.firstIndex(where: { $0.id == id }) else { return }
        undo(steps: index + 1, force: false)
    }

    func undoAnyway() { undo(steps: stepsToForce, force: true) }

    private func undo(steps: Int, force: Bool) {
        undoProblem = nil
        do { try undoAIChanges(steps, force) } catch {
            stepsToForce = steps
            undoProblem = (error as? ControlError)?.message ?? error.localizedDescription
        }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func installCommand() {
        let command = Self.command
        do { commandNote = try CommandLink.install(command: command, path: CommandLink.pathsMacOSUses()) } catch let error as ControlError {
            commandNote = error.message
        } catch { commandNote = error.localizedDescription }
    }

    func setting<Value>(_ path: KeyPath<Preferences, Value>, _ change: @escaping (Value) -> SettingChange) -> Binding<Value> {
        Binding(get: { self.state.settings[keyPath: path] }, set: { self.perform(.change(change($0))) })
    }

    func look(_ bundleID: String) -> AppLook { state.looks[bundleID] ?? AppLook(name: bundleID, icon: nil) }

    func setTab(_ tab: TabID?, for rule: AppRule) {
        if let tab { perform(.moveRule(rule, to: tab)) } else if case .all(let bundleID) = rule { perform(.unassignApp(bundleID)) }
    }

    func add(_ kind: NewRuleKind, _ bundleID: String, title: String, tab: TabID) {
        switch kind {
        case .all: perform(.assignApp(bundleID, to: tab))
        case .window: perform(.addWindowRule(bundleID, to: tab))
        case .title: perform(.addTitleRule(bundleID, contains: title, to: tab))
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
            perform(.setShortcut(action, shortcut))
        } catch {
            shortcutProblem = (error as? Shortcuts.Problem ?? .refused).explained(shortcut)
        }
    }

    func clear(_ action: ShortcutAction) {
        shortcutProblem = nil
        perform(.clearShortcut(action))
    }

    func restoreShortcuts() {
        shortcutProblem = nil
        perform(.resetShortcuts)
    }
}

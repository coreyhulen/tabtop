// SPDX-License-Identifier: MIT

import XCTest
@testable import TabtopControl
@testable import TileCore

final class TestHost: ControlHost {
    var desk: Desk
    var performed: [Action] = []
    var focusAsked = 0
    var outside: [Action] = []
    var titles: [WindowID: String] = [:]
    var login = false
    let aiChanges = AIChanges()
    let aiConnections = AIConnections(file: nil)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tabtop-test-\(UUID().uuidString)")
    lazy var imports = Imports(backups: Backups(folder: folder))
    var command = "/Applications/Tabtop.app/Contents/Helpers/tabtop"
    var problems: [String] = []
    var isWaitingFor: String?
    var missing: Set<String> = []
    var adopted: [[Action]] = []
    var taken: Set<Shortcut> = []
    private var now: TimeInterval = 100

    static let area = DisplayArea(id: "A", bounds: CGRect(x: 0, y: 0, width: 1500, height: 900), usable: CGRect(x: 0, y: 25, width: 1500, height: 875))
    static let second = DisplayArea(id: "B", bounds: CGRect(x: 1500, y: 0, width: 1000, height: 800), usable: CGRect(x: 1500, y: 0, width: 1000, height: 800))

    init(displays: [DisplayArea] = [TestHost.area, TestHost.second], windows: Int = 3) {
        desk = Desk(displays: displays.map { $0.reservingStrip() })
        for number in 0..<windows { open(WindowID(number + 1), number < 2 ? "com.google.Chrome" : "com.apple.mail") }
    }

    func open(_ id: WindowID, _ app: String) {
        let info = WindowInfo(id: id, pid: app == "com.apple.mail" ? 7 : 8, bundleID: app, frame: CGRect(x: 100, y: 100, width: 400, height: 300))
        let tab = desk.workspaces.strips[0].tabs[0].id
        _ = desk.observe([info], arrival: .opened, versions: [:], now: now)
        desk.moveByHand(id, to: tab)
        desk.workspaces.select(tab)
        settle()
        _ = desk.focusChanged(to: id, previousIsGone: false, now: now)
        settle()
    }

    func focus(_ id: WindowID) {
        _ = desk.focusChanged(to: id, previousIsGone: false, now: now)
        settle()
    }

    func settle() {
        now += 20
        let plan = desk.plan(focusing: false, now: now)
        for (orders, shown) in [(plan.shows, true), (plan.parks, false)] {
            for order in orders {
                let size = order.size ?? desk.records[order.window]!.info.frame.size
                _ = desk.confirm(order, landed: CGRect(origin: order.origin, size: size), asShown: shown)
            }
        }
    }

    func perform(_ action: Action, asksForFocus: Bool) throws -> ActionResult {
        var result = ActionResult()
        switch action {
        case .openAtLogin(let value): login = value; outside.append(action)
        case .undoAI(let steps, let force): try aiChanges.undo(steps, on: self, force: force)
        case .undoImport(let force): try imports.undo(on: self, force: force)
        case .openApp, .openChosenApps, .openSettings, .closeSettings, .openLayoutEditor, .closeLayoutEditor, .undoLayoutEdit, .openLink, .checkForUpdates, .installUpdate, .quit: outside.append(action)
        case .installCommand:
            outside.append(action)
            result.note = "Made a link."
        case .applyConfig: result = try imports.watching([action], on: self) { try desk.perform(action) }
        default: result = try desk.perform(action)
        }
        performed.append(action)
        if asksForFocus { focusAsked += 1 }
        settle()
        return result
    }

    func adopt(_ desk: Desk, after actions: [Action], asksForFocus: Bool) throws {
        try imports.watching(actions, on: self) { self.desk = desk }
        adopted.append(actions)
        if asksForFocus { focusAsked += 1 }
        settle()
    }

    func appName(_ bundleID: String) -> String { ["com.google.Chrome": "Google Chrome", "com.apple.mail": "Mail", "com.apple.finder": "Finder"][bundleID] ?? bundleID }
    func findApps(named name: String) -> [String] {
        AppNames.find(name, known: [("com.google.Chrome", "Google Chrome"), ("com.apple.mail", "Mail"), ("a.twin", "Twin"), ("b.twin", "Twin")]) { [("com.apple.finder", "Finder")] }
    }
    func displayName(_ id: DisplayID) -> String { id == "A" ? "Studio Display" : "Built-in" }
    func iconExists(_ icon: String) -> Bool { (["star.fill", "envelope.fill", "🎉"] + GroupEmoji.all).contains(icon) }
    func titles(of windows: [WindowID]) -> [WindowID: String] { titles.filter { windows.contains($0.key) } }
    func problem(with shortcut: Shortcut) -> Shortcuts.Problem? { shortcut.isSafe ? taken.contains(shortcut) ? .usedByMacOS : nil : .tooPlain }
    func isInstalled(_ bundleID: String) -> Bool { !missing.contains(bundleID) }
    func installedApps() -> [AppNames.App] { [("com.apple.mail", "Mail"), ("com.apple.Music", "Music")] }
    func icons(matching text: String) -> [String] { ["star.fill", "envelope.fill", "🎉"].filter { $0.contains(text) } }
    deinit { try? FileManager.default.removeItem(at: folder) }
    var opensAtLogin: String { login ? "on" : "off" }
    var version: String { "0.3" }
    var commit: String { "abc" }
    var updateStatus = UpdateStatus.unknown
}

class ControlTestCase: XCTestCase {
    var host = TestHost()

    override func setUp() { host = TestHost() }

    @discardableResult
    func run(_ line: String..., file: StaticString = #filePath, at row: UInt = #line) -> Response {
        do {
            guard case .run(let invocation) = try CommandParser.parse(line) else { XCTFail("\(line) shows help", file: file, line: row); return Response() }
            return ControlService(host: host).respond(to: Request(invocation))
        } catch let error as ControlError { return .failure(error) } catch { return Response() }
    }

    @discardableResult
    func ok(_ line: String..., file: StaticString = #filePath, at row: UInt = #line) -> JSONValue {
        do {
            guard case .run(let invocation) = try CommandParser.parse(line) else { XCTFail("\(line) shows help", file: file, line: row); return .null }
            let response = ControlService(host: host).respond(to: Request(invocation))
            XCTAssertNil(response.error, "\(line)", file: file, line: row)
            return response.result ?? .null
        } catch { XCTFail("\(line): \(error)", file: file, line: row); return .null }
    }

    func code(_ response: Response) -> String? { response.error?.code }
    var tabNames: [String] { host.desk.workspaces.strips[0].tabs.map(\.name) }
    func id(_ number: Int) -> TabID { host.desk.workspaces.strips[0].tabs[number - 1].id }
}

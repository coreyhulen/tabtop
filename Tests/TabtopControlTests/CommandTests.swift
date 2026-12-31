// SPDX-License-Identifier: MIT

import XCTest
@testable import TabtopControl
@testable import TileCore

final class ParserTests: XCTestCase {
    private func parse(_ words: String...) throws -> Invocation {
        guard case .run(let invocation) = try CommandParser.parse(words) else { throw ControlError.failed("help") }
        return invocation
    }

    private func message(_ words: String...) -> String {
        do { _ = try CommandParser.parse(words); return "" } catch { return (error as? ControlError)?.message ?? "" }
    }

    func testOptionalTargetIsLeftOutFirst() throws {
        XCTAssertEqual(try parse("tab", "rename", "Mail").arguments, ["name": ["Mail"]])
        XCTAssertEqual(try parse("tab", "rename", "2", "Mail").arguments, ["tab": ["2"], "name": ["Mail"]])
        XCTAssertEqual(try parse("app", "title-rule", "Chrome", "Jira").arguments, ["app": ["Chrome"], "text": ["Jira"]])
    }

    func testOptionsAndRepeats() throws {
        XCTAssertEqual(try parse("layout", "widths", "50", "25", "25", "--tab=2", "--json"),
                       Invocation(command: ["layout", "widths"], arguments: ["widths": ["50", "25", "25"], "tab": ["2"]], isJSON: true))
        XCTAssertEqual(try parse("tab", "new", "--select", "--icon", "star").arguments, ["select": [], "icon": ["star"]])
        XCTAssertEqual(try parse("tab", "new", "--", "--json").arguments, ["name": ["--json"]])
    }

    func testMistakesExplainThemselves() {
        XCTAssertTrue(message("tab", "rename").contains("name is missing"))
        XCTAssertTrue(message("tab", "rename", "1", "two", "words").contains("quotes"))
        XCTAssertTrue(message("tab", "new", "--color", "red").contains("no option --color"))
        XCTAssertTrue(message("tab", "new", "--icon").contains("needs a value"))
        XCTAssertTrue(message("tab", "new", "--icon", "star", "--icon", "bolt").contains("twice"))
        XCTAssertTrue(message("tab", "fly").contains("There is no “tab fly” command"))
        XCTAssertTrue(message("fly").contains("There is no “fly” command"))
        XCTAssertTrue(message("layout", "set", "spiral").contains("wide-plus-two"))
        XCTAssertTrue(message("layout", "gap", "wide").contains("not a number"))
        XCTAssertTrue(message("layout", "gap", "nan").contains("not a number"))
        XCTAssertTrue(message("tab", "rename", "a\u{1b}[31m").contains("control characters"))
        XCTAssertTrue(message("tab", "rename", String(repeating: "a", count: 1001)).contains("longer"))
        XCTAssertTrue(message("layout", "heights", "50").contains("column is missing"))
    }

    func testHelpAtEachLevel() throws {
        XCTAssertEqual(try CommandParser.parse([]), .help([]))
        XCTAssertEqual(try CommandParser.parse(["tab"]), .help(["tab"]))
        XCTAssertEqual(try CommandParser.parse(["tab", "--help"]), .help(["tab"]))
        XCTAssertEqual(try CommandParser.parse(["tab", "new", "-h"]), .help(["tab", "new"]))
        XCTAssertEqual(try CommandParser.parse(["help", "tab", "new"]), .help(["tab", "new"]))
        for command in Commands.all { XCTAssertTrue(Help.text(command.path).contains(command.usage), command.name) }
        for topic in Help.topics() { XCTAssertTrue(Help.text([]).contains("  \(topic) "), topic) }
        XCTAssertTrue(Help.text(["tab"]).contains("rename"))
    }

    func testCommandsAreWellFormed() {
        XCTAssertEqual(Set(Commands.all.map(\.name)).count, Commands.all.count)
        for command in Commands.all {
            XCTAssertEqual(Set(command.parameters.map(\.name)).count, command.parameters.count, command.name)
            XCTAssertTrue(!command.changesThings || command.place == .app || command.name == "install-cli", command.name)
            XCTAssertLessThanOrEqual(command.parameters.filter { $0.style == .argument && !$0.isRequired }.count, 1, command.name)
        }
    }

    func testDocsHoldTheReference() throws {
        let readme = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/commands.md")
        XCTAssertTrue(try String(contentsOf: readme, encoding: .utf8).contains("<!-- commands -->\n\(Help.markdown)<!-- end of commands -->"),
                      "Put the output of “tabtop reference” in docs/commands.md.")
    }

    func testZshCompletionLoads() throws {
        let zsh = Process()
        zsh.executableURL = URL(fileURLWithPath: "/bin/zsh")
        zsh.arguments = ["-f", "-c", Help.zsh.replacingOccurrences(of: "compdef _tabtop tabtop", with: "whence -w _tabtop")]
        let output = Pipe()
        zsh.standardOutput = output
        zsh.standardError = output
        try zsh.run()
        zsh.waitUntilExit()
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "_tabtop: function\n")
    }
}

final class CoverageTests: ControlTestCase {
    private static let samples: [[String]] = [
        ["tab", "new", "Work", "--icon", "star.fill", "--group", "G", "--select"], ["tab", "next"], ["tab", "previous"], ["tab", "select", "2"],
        ["tab", "close", "3"], ["tab", "close-others", "2"], ["tab", "close-right", "1"], ["tab", "rename", "2", "X"], ["tab", "use-app-names", "2"],
        ["tab", "icon", "2", "🎉"], ["tab", "move", "2", "1"], ["tab", "move", "2", "right"],
        ["tab", "duplicate", "2", "--select"], ["tab", "send", "2", "2"],
        ["group", "new", "3", "--name", "N", "--icon", "star.fill"], ["group", "add", "3", "G"], ["group", "remove", "2"],
        ["group", "new-with-tab", "--name", "N", "--icon", "star.fill", "--display", "2", "--select"],
        ["group", "new-tab", "G", "--select"], ["group", "rename", "G", "H"], ["group", "icon", "G", "🎉"],
        ["group", "select", "G"], ["group", "select", "G", "--number", "1"], ["group", "move", "G", "1"], ["group", "send", "G", "2"], ["group", "ungroup", "G"], ["group", "close", "G"],
        ["window", "focus", "1"], ["window", "focus", "left"], ["window", "swap", "left"], ["window", "send", "1", "2"], ["window", "new-tab", "1", "--position", "1"],
        ["window", "float", "1"], ["window", "tile", "1"], ["window", "tile", "1", "--slot", "2"], ["window", "maximize", "1"], ["window", "unmaximize", "1"],
        ["window", "fill", "1"], ["window", "unfill", "1"],
        ["window", "always-float", "1", "on"], ["window", "frame", "4", "--at", "center"], ["layout", "order", "3", "1"],
        ["layout", "set", "grid"], ["layout", "edit", "2"], ["layout", "close-editor"], ["layout", "undo"], ["layout", "next"], ["layout", "even"], ["layout", "gap", "8"], ["layout", "widths", "50", "25", "25"],
        ["layout", "heights", "100", "--column", "1"], ["layout", "new-windows", "float"], ["layout", "apply-defaults"],
        ["app", "assign", "Mail", "2"], ["app", "assign", "Chrome", "2", "--number", "1"], ["app", "assign-window", "Chrome", "1"],
        ["app", "assign", "Chrome", "2", "--number", "2", "--area", "right"], ["app", "area", "Chrome", "right", "--number", "1"],
        ["app", "assign-window", "Mail", "2", "--area", "left"], ["app", "assign-window", "Mail", "2", "--window", "3"], ["app", "assign-window", "Mail", "2", "--window", "3", "--number", "2"],
        ["app", "title-rule", "Mail", "Inbox", "2", "--area", "left"], ["app", "unassign", "Chrome"],
        ["app", "unassign", "Chrome", "--number", "1"], ["app", "always-float", "Mail", "on"], ["app", "switch", "Mail", "off"], ["app", "open-after-restart", "Chrome", "on"], ["app", "pages", "Chrome", "1", "https://example.com", "example.org"], ["app", "open-chosen"], ["app", "open", "Mail"],
        ["desktop", "show"], ["desktop", "hide"], ["desktop", "toggle", "2"],
        ["settings", "set", "flash-shortcuts", "off"], ["settings", "set", "hide-names-from-viewers", "off"], ["settings", "set", "include-pre-releases", "on"], ["settings", "set", "open-at-login", "on"], ["settings", "open"],
        ["shortcuts", "set", "newTab", "ctrl+cmd+y"], ["shortcuts", "clear", "newTab"], ["shortcuts", "reset"], ["quit"], ["settings", "open", "layout"], ["settings", "close"],
        ["open-link", "accessibility"], ["update", "check"], ["update", "install"],
    ]

    private func prepare() {
        host = TestHost()
        ok("tab", "new", "Two")
        ok("tab", "new", "Three")
        ok("group", "new", "2", "--name", "G")
        ok("app", "assign", "Chrome", "1")
        ok("app", "assign-window", "Chrome", "1", "--window", "1")
        host.open(4, "com.apple.mail")
        ok("window", "float", "4")
        host.focus(3)
        host.performed = []
    }

    func testEveryCommandDoesTheActionsItLists() throws {
        var seen: [String: Set<Action.Kind>] = [:]
        for words in Self.samples {
            prepare()
            let response = try respond(words)
            XCTAssertNil(response.error, "\(words)")
            seen[words[0] == "open-link" ? words[0] : words.prefix(2).joined(separator: " "), default: []].formUnion(host.performed.map(\.kind))
        }
        prepare()
        ok("tab", "close", "3")
        ok("tab", "reopen")
        ok("config", "import", try host.desk.config.encoded())
        ok("app", "assign", "Mail", "1")
        ok("app", "always-float", "Mail", "on")
        ok("app", "unassign", "Mail")
        seen["app unassign", default: []].insert(host.performed.last!.kind)
        seen["tab reopen"] = Set(host.performed.map(\.kind))
        seen["config import"] = seen["tab reopen"]
        ok("config", "import", try host.desk.config.encoded())
        ok("config", "undo-import")
        seen["config undo-import"] = [host.performed.last!.kind]
        XCTAssertNil(ControlService(host: host).respond(to: Request(ToolCall(name: "edit_tabs", input: ["operation": "new"], client: "A"))).error)
        ok("ai", "undo")
        seen["ai undo"] = [host.performed.last!.kind]
        for command in Commands.all where command.changesThings && !["layout apply", "install-cli"].contains(command.name) {
            let missing = Set(command.actions).subtracting(seen[command.name] ?? [])
            XCTAssertEqual(missing, [], command.name)
            let hidden = (seen[command.name] ?? []).subtracting(command.actions)
            XCTAssertTrue(hidden.isEmpty || ["tab reopen", "config import"].contains(command.name), "\(command.name) also does \(hidden)")
        }
    }

    func testTheCommandSetsShowsAndClearsPages() {
        ok("app", "assign", "Chrome", "1", "--number", "2")
        func pages() -> JSONValue? { ok("app", "list").array?.first { $0["number"]?.number == 2 }?["pages"] }
        XCTAssertEqual(pages(), .null)
        ok("app", "pages", "Chrome", "2", "example.com/a?b=c", "http://localhost:3000")
        XCTAssertEqual(pages(), ["https://example.com/a?b=c", "http://localhost:3000"])
        XCTAssertEqual(code(run("app", "pages", "Chrome", "2")), "usage")
        XCTAssertEqual(code(run("app", "pages", "Chrome", "2", "example.com", "--clear")), "usage")
        for refused in [["Chrome", "3", "example.com"], ["Mail", "1", "example.com"], ["Chrome", "2", "file:///etc/hosts"]] {
            XCTAssertEqual(code(run("app", "pages", refused[0], refused[1], refused[2])), "refused", "\(refused)")
        }
        XCTAssertEqual(pages()?.array?.count, 2)
        ok("app", "pages", "Chrome", "2", "--clear")
        XCTAssertEqual(pages(), .null)
    }

    private func respond(_ words: [String]) throws -> Response {
        guard case .run(let invocation) = try CommandParser.parse(words) else { return Response() }
        return ControlService(host: host).respond(to: Request(invocation))
    }

    func testANumberChoosesTheTabInAGroup() throws {
        ok("group", "new", "1", "--name", "Pair")
        ok("group", "new-tab", "Pair")
        let members = host.desk.workspaces.members(of: try XCTUnwrap(host.desk.workspaces.groups(on: host.desk.workspaces.strips[0].display).first).id)
        ok("group", "select", "Pair", "--number", "2")
        XCTAssertEqual(host.desk.workspaces.strips[0].activeID, members[1])
        ok("group", "select", "Pair")
        XCTAssertEqual(host.desk.workspaces.strips[0].activeID, members[0])
        XCTAssertEqual(code(run("group", "select", "Pair", "--number", "3")), "refused")
        XCTAssertEqual(host.desk.workspaces.strips[0].activeID, members[0])
    }

    func testNewTabShortcutHasAnEqualCommand() throws {
        prepare()
        ok("tab", "select", "2")
        var shortcut = host.desk
        try shortcut.perform(XCTUnwrap(shortcut.action(for: .newTab)))
        ok("tab", "new", "--after", "current", "--select")
        func shape(_ desk: Desk) -> [[String]] { desk.workspaces.strips[0].tabs.map { [$0.name, $0.group?.uuidString ?? "", "\($0.id == desk.workspaces.strips[0].activeID)"] } }
        XCTAssertEqual(shape(shortcut), shape(host.desk))
    }

    func testGroupSelectGoesToTheFirstTabOfAGroupHoweverOftenItRuns() throws {
        prepare()
        let group = try XCTUnwrap(host.desk.workspaces.groups(on: host.desk.workspaces.strips[0].display).last).id
        for _ in 0..<2 {
            ok("group", "select", "G")
            XCTAssertEqual(host.desk.workspaces.strips[0].activeID, host.desk.workspaces.members(of: group).first)
            XCTAssertEqual(ok("group", "list").array?.last?["isShown"], true)
        }
    }

    func testOnlyListedCommandsAskForFocus() throws {
        let allowed: Set = ["tab new", "tab next", "tab previous", "tab select", "tab duplicate", "group new-with-tab", "group new-tab", "group select", "window focus", "app open", "settings open", "layout edit", "open-link"]
        for words in Self.samples {
            prepare()
            host.focusAsked = 0
            _ = try respond(words)
            let name = words[0] == "open-link" ? words[0] : words.prefix(2).joined(separator: " ")
            XCTAssertEqual(host.focusAsked > 0, allowed.contains(name), "\(words)")
        }
        prepare()
        host.focusAsked = 0
        ok("tab", "new", "Quiet")
        XCTAssertEqual(host.focusAsked, 0)
    }
}

final class CommandTests: ControlTestCase {
    func testNewTabStaysInTheBackground() {
        let active = host.desk.workspaces.strips[0].activeID
        let made = ok("tab", "new", "Work", "--icon", "🎉")
        XCTAssertEqual(made["name"], "Work")
        XCTAssertEqual(made["icon"], "🎉")
        XCTAssertEqual(made["number"], 2)
        XCTAssertEqual(host.desk.workspaces.strips[0].activeID, active)
    }

    func testABadOptionMakesNoTab() {
        let before = host.desk.workspaces
        XCTAssertEqual(code(run("tab", "new", "Work", "--icon", "no.such.icon")), "usage")
        XCTAssertEqual(code(run("tab", "new", "Work", "--group", "nope")), "not_found")
        XCTAssertEqual(host.desk.workspaces, before)
        XCTAssertEqual(host.performed, [])
    }

    func testNamingATab() {
        ok("tab", "new", "1")
        ok("tab", "new", "current")
        XCTAssertEqual(ok("tab", "icon", "1", "star.fill")["number"], 1)
        XCTAssertEqual(ok("tab", "icon", "name:1", "star.fill")["number"], 2)
        XCTAssertEqual(ok("tab", "icon", "current", "star.fill")["number"], 1)
        XCTAssertEqual(ok("tab", "icon", "last", "star.fill")["number"], 3)
        XCTAssertEqual(ok("tab", "icon", "id:" + id(3).uuidString, "none")["icon"], .null)
    }

    func testTheStartOfAnIDMayBeAllDigits() throws {
        var text = String(decoding: try JSONEncoder().encode(host.desk.config), as: UTF8.self)
        text = text.replacingOccurrences(of: id(1).uuidString, with: "67850594-0000-4000-8000-000000000000")
        try host.desk.perform(.applyConfig(try Config.decode(text)))
        ok("tab", "rename", "67850594", "Letters")
        XCTAssertEqual(tabNames, ["Letters"])
        XCTAssertEqual(code(run("tab", "rename", "6785059", "x", "--json")), nil)
        XCTAssertEqual(code(run("tab", "rename", "99", "x")), "not_found")
    }

    func testAmbiguousNamesChangeNothing() {
        ok("tab", "new", "Mail")
        ok("tab", "new", "mail")
        let before = host.desk.workspaces
        let answer = run("tab", "close", "Mail")
        XCTAssertEqual(code(answer), "ambiguous")
        XCTAssertTrue(answer.error!.message.contains("1:2 “Mail”") && answer.error!.message.contains("1:3 “mail”"), answer.error!.message)
        XCTAssertEqual(host.desk.workspaces, before)
        ok("tab", "rename", id(3).uuidString, "Post")
        ok("tab", "rename", String(id(2).uuidString.prefix(8)).lowercased(), "Letters")
        XCTAssertEqual(Array(tabNames.suffix(2)), ["Letters", "Post"])
        XCTAssertEqual(code(run("app", "assign", "Twin", "2")), "ambiguous")
        XCTAssertEqual(code(run("window", "float", "Chrome")), "ambiguous")
        ok("window", "float", "Mail")
    }

    func testTabsOnAnotherDisplay() {
        ok("tab", "new", "Away", "--display", "2")
        XCTAssertEqual(host.desk.workspaces.strips[1].tabs.map(\.name).last, "Away")
        ok("tab", "rename", "2:2", "Far")
        XCTAssertEqual(host.desk.workspaces.strips[1].tabs[1].name, "Far")
        XCTAssertEqual(code(run("tab", "select", "2:9")), "not_found")
        XCTAssertEqual(code(run("tab", "select", "9:1")), "not_found")
        XCTAssertEqual(code(run("tab", "select", "0")), "not_found")
    }

    func testAppNamesCanBeUsedForTabs() {
        let name = ok("tab", "list").array![0]["name"]!.string!
        XCTAssertTrue(name.contains("Mail") && name.contains("Chrome"), name)
        XCTAssertEqual(ok("tab", "icon", name, "star.fill")["number"], 1)
    }

    func testFinderTakesRulesLikeAnyApp() {
        XCTAssertNil(code(run("app", "assign", "Finder", "1")))
        XCTAssertTrue(host.desk.workspaces.isAssigned("com.apple.finder"))
    }

    func testRefusals() {
        XCTAssertEqual(code(run("tab", "close")), "refused")
        XCTAssertEqual(code(run("tab", "reopen")), "refused")
        XCTAssertEqual(code(run("tab", "select", "other")), "refused")
        XCTAssertEqual(code(run("tab", "rename", "other", "X")), "refused")
        XCTAssertEqual(code(run("app", "assign", "Nothing Like This", "1")), "not_found")
        XCTAssertEqual(code(run("app", "unassign", "Mail")), "refused")
        XCTAssertEqual(code(run("layout", "gap", "500")), "refused")
        XCTAssertEqual(code(run("layout", "gap", "-1")), "refused")
        XCTAssertEqual(code(run("layout", "widths", "0", "0", "0")), "refused")
        XCTAssertEqual(code(run("layout", "widths", "1", "1")), "refused")
        XCTAssertEqual(code(run("shortcuts", "set", "newTab", "t")), "refused")
        XCTAssertEqual(code(run("settings", "set", "new-tab-layout", "huge")), "usage")
        XCTAssertEqual(code(run("window", "focus", "99")), "not_found")
        XCTAssertEqual(code(run("group", "rename", "X")), "not_found")
        XCTAssertEqual(host.performed, [])
    }

    func testLayoutSizes() {
        let shown = ok("layout", "widths", "2", "1", "1")
        XCTAssertEqual(shown["widths"], .array([.number(50), .number(25), .number(25)]))
        XCTAssertEqual(ok("layout", "get")["widths"], shown["widths"])
    }

    func testSettingsRoundTrip() {
        for (name, value) in [("switch-to-opened-apps", "off"), ("flash-shortcuts", "off"), ("check-for-updates", "off"), ("include-pre-releases", "on"), ("hide-names-from-viewers", "off"), ("new-tab-layout", "grid"), ("new-tab-gap", "4"), ("open-at-login", "on"),
                              ("ai-access", "off"), ("ai-sees-titles", "on"), ("ai-changes-protected", "on")] {
            ok("settings", "set", name, value)
            XCTAssertEqual(ok("settings", "get", name), .string(value))
        }
        XCTAssertEqual(ok("settings", "list").array!.count, 11)
    }

    func testScriptsThatStillSetAutoCollapseAreToldThatOnlyOneGroupShows() {
        let before = host.desk.workspaces
        let answer = run("settings", "set", "auto-collapse-groups", "on")
        XCTAssertNil(answer.error)
        XCTAssertEqual(answer.message, "auto-collapse-groups is no longer a setting, because only the tabs of one group show at a time. Nothing was changed.")
        XCTAssertEqual(host.desk.workspaces, before)
    }

    func testMovingATabNeverChangesItsGroupUnlessOneIsNamed() throws {
        for name in ["X", "Y", "Z"] { ok("tab", "new", name) }
        ok("group", "new", "X", "--name", "Letters")
        ok("group", "add", "Y", "Letters")
        func names(_ group: String?) -> [String] { ok("tab", "list").array!.filter { $0["groupName"]?.string == group && $0["isOther"] != true }.compactMap { $0["name"]?.string } }
        ok("tab", "move", "X", "99")
        XCTAssertEqual(names("Letters"), ["Y", "X"])
        ok("tab", "move", "Z", "1")
        XCTAssertEqual(names(nil).first, "Z")
        ok("tab", "move", "Z", "1", "--group", "Letters")
        XCTAssertEqual(names("Letters"), ["Z", "Y", "X"])
        let others = tabNames.filter { !["Z", "Y", "X"].contains($0) }
        ok("group", "move", "Letters", "1")
        XCTAssertEqual(tabNames, ["Z", "Y", "X"] + others)
        ok("group", "move", "Letters", "2")
        XCTAssertEqual(tabNames, [others[0], "Z", "Y", "X"] + others.dropFirst())
    }

    func testScriptsThatStillSetTheStripHeightAreToldItIsAlwaysCompact() {
        let before = host.desk.workspaces
        for value in ["regular", "compact"] {
            let answer = run("settings", "set", "strip-height", value)
            XCTAssertNil(answer.error)
            XCTAssertEqual(answer.result, "compact")
            XCTAssertEqual(answer.message, "strip-height is no longer a setting, because the strip is always compact. Nothing was changed.")
        }
        XCTAssertEqual(ok("settings", "get", "strip-height"), "compact")
        XCTAssertFalse(ok("settings", "list").array!.contains { $0["name"] == "strip-height" })
        XCTAssertFalse(run("settings", "set", "no-such-setting", "on").error!.message.contains("strip-height"))
        XCTAssertEqual(host.performed, [])
        XCTAssertEqual(host.desk.workspaces, before)
    }

    func testPlacingAFloatingWindow() {
        let area = host.desk.tabArea(of: id(1))!
        XCTAssertEqual(code(run("window", "frame", "1", "--at", "center")), "refused")
        ok("window", "float", "1")
        let answer = ok("window", "frame", "1", "--x", "10%", "--y", "50", "--width", "50%", "--height", "400")
        XCTAssertEqual(host.desk.records[1]!.home, CGRect(x: area.minX + 150, y: area.minY + 50, width: 750, height: 400))
        XCTAssertEqual(answer["place"], ["x": 150, "y": 50, "width": 750, "height": 400])
        ok("window", "frame", "1", "--at", "bottom-right")
        XCTAssertEqual(host.desk.records[1]!.home, CGRect(x: area.maxX - 750, y: area.maxY - 400, width: 750, height: 400))
        ok("window", "frame", "1", "--x", "-600")
        XCTAssertEqual(host.desk.records[1]!.home.minX, area.minX - 600)
        for bad in [["--x", "-700"], ["--y", "-1"], ["--y", "99%"], ["--x", "3000"], ["--width", "101%"], ["--width", "20"]] {
            XCTAssertEqual(code(ControlService(host: host).respond(to: request(["window", "frame", "1"] + bad))), "refused", "\(bad)")
        }
        XCTAssertEqual(code(run("window", "frame", "1", "--x", "wide")), "usage")
        XCTAssertEqual(code(run("window", "frame", "1", "--x", "1", "--at", "center")), "usage")
        XCTAssertEqual(code(run("window", "frame", "1")), "usage")
        ok("window", "send", "1", "other")
        host.focus(1)
        XCTAssertEqual(code(run("window", "frame", "current", "--at", "center")), "refused")
        ok("window", "frame", "1", "--at", "top-left")
        XCTAssertEqual(host.desk.records[1]!.home.origin, area.origin)
    }

    private func request(_ words: [String]) -> Request {
        guard case .run(let invocation)? = try? CommandParser.parse(words) else { fatalError("\(words)") }
        return Request(invocation)
    }

    func testTitlesOnlyWhenAsked() {
        host.titles = [1: "Secret plans"]
        XCTAssertFalse(ok("window", "list").text().contains("title"))
        XCTAssertTrue(ok("window", "list", "--titles").text().contains("Secret plans"))
        XCTAssertFalse(ControlService(host: host).state.text().contains("Secret"))
    }

    func testNewGroupsGetAnEmojiUnlessAnIconIsGiven() {
        ["B", "C", "D"].forEach { ok("tab", "new", $0) }
        ok("group", "new", "B")
        ok("group", "new", "C", "--icon", "none")
        ok("group", "new", "D", "--icon", "star.fill")
        let looks = (2...4).map { host.desk.workspaces.group(of: id($0)) }
        XCTAssertTrue(GroupEmoji.all.contains(looks[0]?.icon ?? ""))
        XCTAssertNil(looks[1]?.icon)
        XCTAssertEqual(looks[2]?.icon, "star.fill")
    }

    func testAGroupMadeWithANewTabStaysInTheBackgroundUnlessSelected() throws {
        let before = host.desk.workspaces.strips[0]
        ok("group", "new-with-tab", "--name", "G")
        let strip = host.desk.workspaces.strips[0]
        XCTAssertEqual(strip.tabs.count, before.tabs.count + 1)
        XCTAssertEqual(strip.activeID, before.activeID)
        let group = try XCTUnwrap(host.desk.workspaces.group(of: strip.tabs.last!.id))
        XCTAssertEqual(group.name, "G")
        XCTAssertEqual(host.desk.workspaces.members(of: group.id), [strip.tabs.last!.id])
        ok("group", "new-with-tab", "--select")
        XCTAssertEqual(host.desk.workspaces.strips[0].activeID, host.desk.workspaces.strips[0].tabs.last!.id)
    }

    func testMovingInAndOutOfGroups() {
        ["B", "C", "D"].forEach { ok("tab", "new", $0) }
        ok("group", "new", "B", "--name", "G")
        ok("group", "add", "C", "G")
        ok("tab", "move", "D", "3", "--group", "G")
        XCTAssertEqual(tabNames.dropFirst(), ["B", "D", "C"])
        XCTAssertNotNil(host.desk.workspaces.tab(id(3))?.group)
        ok("tab", "move", "D", "99")
        XCTAssertEqual(tabNames.dropFirst(), ["B", "C", "D"])
        XCTAssertNotNil(host.desk.workspaces.tab(id(4))?.group)
        ok("group", "remove", "D")
        XCTAssertNil(host.desk.workspaces.tab(id(4))?.group)
        ok("tab", "move", "D", "3")
        XCTAssertEqual(tabNames.dropFirst(), ["B", "C", "D"])
        ok("tab", "move", "D", "1")
        XCTAssertEqual(tabNames.prefix(1), ["D"])
        XCTAssertNil(host.desk.workspaces.tab(id(1))?.group)
    }

    func testUnknownCommandsFromTheSocketAreRefused() {
        let service = ControlService(host: host)
        func respond(_ command: [String], _ arguments: [String: [String]] = [:], version: Int = 1) -> String? {
            var request = Request(Invocation(command: command, arguments: arguments))
            request.version = version
            return service.respond(to: request).error?.code
        }
        XCTAssertEqual(respond(["fly"]), "usage")
        XCTAssertEqual(respond(["bench"]), "usage")
        XCTAssertEqual(respond(["tab", "rename"]), "usage")
        XCTAssertEqual(respond(["tab", "list"], ["x": ["y"]]), "usage")
        XCTAssertEqual(respond(["tab", "rename"], ["name": []]), "usage")
        XCTAssertEqual(respond(["tab", "rename"], ["name": ["a", "b"]]), "usage")
        XCTAssertEqual(respond(["tab", "list"], version: 2), "failed")
        XCTAssertNil(respond(["tab", "list"]))
    }
}

final class WindowAreaCommandTests: ControlTestCase {
    private func rule(_ number: Int) -> JSONValue? { Call(host: host, arguments: [:]).rules.array?.first { $0["number"] == JSONValue(number) } }

    func testEachWindowOfAnAppGetsItsOwnTabAndArea() {
        ok("tab", "new", "Two")
        ok("layout", "set", "Two", "50-50")
        ok("app", "assign", "Mail", "1", "--number", "1", "--area", "left")
        ok("app", "assign", "Mail", "Two", "--number", "2", "--area", "right")
        XCTAssertEqual(rule(1)?["areaName"], "left")
        XCTAssertEqual(rule(2)?["areaName"], "right")
        XCTAssertEqual(rule(2)?["area"], 2)
        ok("app", "assign", "Mail", "Two", "--number", "2")
        XCTAssertEqual(rule(2)?["area"], 2)
        ok("app", "area", "Mail", "any", "--number", "2")
        XCTAssertEqual(rule(2)?["area"], .null)
        ok("app", "area", "Mail", "1", "--number", "2")
        XCTAssertEqual(rule(2)?["areaName"], "left")
    }

    func testATitleRuleTakesAnAreaAndAnOpenWindowTakesANumber() {
        func title() -> JSONValue? { Call(host: host, arguments: [:]).rules.array?.first { $0["titleContains"] == "Inbox" } }
        ok("layout", "set", "1", "50-50")
        ok("app", "title-rule", "Mail", "Inbox", "1", "--area", "right")
        XCTAssertEqual(title()?["areaName"], "right")
        ok("app", "area", "Mail", "left", "--title", "Inbox")
        XCTAssertEqual(title()?["areaName"], "left")
        ok("app", "assign", "Mail", "1", "--title", "Inbox", "--area", "right")
        XCTAssertEqual(title()?["areaName"], "right")
        ok("app", "unassign", "Mail", "--title", "Inbox")
        XCTAssertNil(title())
        ok("app", "assign-window", "Mail", "1", "--window", "3", "--number", "2", "--area", "left")
        XCTAssertEqual(rule(2)?["areaName"], "left")
        XCTAssertEqual(host.desk.workspaces.slot(of: 3)?.slot.number, 2)
        XCTAssertEqual(code(run("app", "assign-window", "Mail", "1", "--number", "2")), "usage")
        XCTAssertEqual(code(run("app", "area", "Mail", "left")), "usage")
    }

    func testWrongAreasChangeNothing() {
        ok("tab", "new", "Two")
        ok("layout", "set", "Two", "50-50")
        let before = host.desk.config
        XCTAssertEqual(code(run("app", "assign", "Mail", "Two", "--number", "1", "--area", "middle")), "usage")
        XCTAssertEqual(code(run("app", "assign", "Mail", "Two", "--number", "1", "--area", "3")), "usage")
        XCTAssertEqual(code(run("app", "assign", "Mail", "Two", "--area", "left")), "usage")
        XCTAssertEqual(code(run("app", "area", "Mail", "left", "--number", "4")), "not_found")
        ok("layout", "set", "Two", "free")
        XCTAssertEqual(code(run("app", "assign", "Mail", "Two", "--number", "1", "--area", "left")), "refused")
        ok("layout", "set", "Two", "50-50")
        XCTAssertEqual(host.desk.config, before)
    }
}

final class ConfigCommandTests: ControlTestCase {
    private func fill() {
        ok("layout", "widths", "60", "20", "20")
        ["B", "C", "D"].forEach { ok("tab", "new", $0) }
        ok("group", "new", "B", "--name", "G", "--icon", "🎉")
        ok("app", "assign", "Chrome", "B")
        ok("app", "assign-window", "Chrome", "C", "--area", "2")
        ok("app", "title-rule", "Mail", "Inbox", "D")
        ok("app", "switch", "Mail", "off")
        ok("layout", "set", "C", "grid")
        ok("settings", "set", "new-tab-gap", "12")
        ok("shortcuts", "clear", "newTab")
    }

    func testRoundTripOntoAFreshSetup() throws {
        fill()
        let text = try host.desk.config.encoded()
        host = TestHost()
        ok("config", "import", text)
        XCTAssertEqual(try host.desk.config.encoded(), text)
        ok("config", "import", text)
        XCTAssertEqual(try host.desk.config.encoded(), text)
        XCTAssertEqual(host.desk.workspaces.windows.count, 3)
    }

    func testBadConfigsChangeNothing() throws {
        fill()
        let good = try host.desk.config.encoded()
        let bad = [
            "", "{", "[]", "{\"version\":2}", "{\"version\":1,\"displays\":[]}", "{\"version\":1,\"displays\":[{\"id\":\"A\",\"tabs\":[]}]}",
            good.replacingOccurrences(of: "\"grid\"", with: "\"spiral\""), good.replacingOccurrences(of: "🎉", with: "no.such.icon"),
            good.replacingOccurrences(of: "\"titleContains\" : \"Inbox\"", with: "\"titleContains\" : \" \""),
            good.replacingOccurrences(of: "\"newTabGap\" : 12", with: "\"newTabGap\" : 1200"),
            good.replacingOccurrences(of: "\"app\" : \"com.apple.mail\"", with: "\"app\" : \"\""),
        ]
        let before = host.desk.workspaces
        for text in bad {
            XCTAssertNotEqual(text, good)
            XCTAssertEqual(code(run("config", "import", text)), "refused", String(text.prefix(40)))
            XCTAssertEqual(host.desk.workspaces, before)
        }
        XCTAssertFalse(host.performed.contains { $0.kind == .applyConfig })
    }

    func testAShortcutMacOSUsesIsRefused() {
        host.taken = [Shortcut(text: "ctrl+cmd+y")!]
        let before = host.desk.workspaces
        XCTAssertEqual(code(run("shortcuts", "set", "newTab", "ctrl+cmd+y")), "refused")
        XCTAssertEqual(code(run("config", "import", "{\"version\":1,\"shortcuts\":{\"newTab\":\"ctrl+cmd+y\"}}")), "refused")
        XCTAssertEqual(host.desk.workspaces, before)
    }

    func testDryRunChangesNothing() throws {
        let before = host.desk.workspaces
        let answer = ok("config", "import", "{\"version\":1,\"settings\":{\"switchToOpenedApps\":false,\"newTabLayout\":\"grid\",\"newTabGap\":4}}", "--dry-run")
        XCTAssertEqual(answer["changes"]?.array?.first?["what"], "Settings")
        XCTAssertEqual(host.desk.workspaces, before)
    }
}

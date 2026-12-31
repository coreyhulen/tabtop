// SPDX-License-Identifier: MIT

import XCTest
@testable import TabtopControl
@testable import TileCore

class AITestCase: ControlTestCase {
    func use(_ name: String, _ input: JSONValue = .object([:])) -> Response {
        ControlService(host: host).respond(to: Request(ToolCall(name: name, input: input, client: "Test App")))
    }

    @discardableResult
    func done(_ name: String, _ input: JSONValue = .object([:]), file: StaticString = #filePath, at row: UInt = #line) -> JSONValue {
        let response = use(name, input)
        XCTAssertNil(response.error, name, file: file, line: row)
        return response.result ?? .null
    }

    func refusal(_ name: String, _ input: JSONValue, file: StaticString = #filePath, at row: UInt = #line) -> String {
        let before = host.desk
        let response = use(name, input)
        XCTAssertNotNil(response.error, "\(name) \(input.text())", file: file, line: row)
        XCTAssertEqual(host.desk.workspaces, before.workspaces, file: file, line: row)
        XCTAssertEqual(host.desk.records, before.records, file: file, line: row)
        return response.error?.message ?? ""
    }

    func allow() { ok("settings", "set", "ai-changes-protected", "on") }
    func home(_ id: WindowID) -> CGRect { host.desk.records[id]!.home }
}

final class AIToolTests: AITestCase {
    private static let samples: [(String, JSONValue)] = [
        ("edit_tabs", ["operation": "new", "name": "Work", "icon": "star.fill", "group": "G", "select": true]),
        ("edit_tabs", ["operation": "select", "tab": 2]), ("edit_tabs", ["operation": "next"]), ("edit_tabs", ["operation": "previous"]), ("edit_tabs", ["operation": "rename", "tab": 2, "name": "X"]),
        ("edit_tabs", ["operation": "use_app_names", "tab": 2]),
        ("edit_tabs", ["operation": "icon", "tab": 2, "icon": "none"]), ("edit_tabs", ["operation": "move", "tab": 2, "position": "1"]),
        ("edit_tabs", ["operation": "move", "tab": 2, "position": "right"]), ("edit_tabs", ["operation": "duplicate", "tab": 2]),
        ("edit_tabs", ["operation": "send", "tab": 2, "display": 2]), ("edit_tabs", ["operation": "reopen"]),
        ("close_tabs", ["operation": "tab_close", "tab": 2]), ("close_tabs", ["operation": "tab_close_others", "tab": 2]),
        ("close_tabs", ["operation": "tab_close_right", "tab": 1]), ("close_tabs", ["operation": "group_close", "group": "G"]),
        ("edit_groups", ["operation": "new", "tab": 3, "name": "N", "icon": "star.fill"]), ("edit_groups", ["operation": "add", "tab": 3, "group": "G"]),
        ("edit_groups", ["operation": "new_with_tab", "name": "N", "icon": "star.fill", "display": 2, "select": true]),
        ("edit_groups", ["operation": "remove", "tab": 2]), ("edit_groups", ["operation": "new_tab", "group": "G", "select": true]),
        ("edit_groups", ["operation": "rename", "group": "G", "name": "H"]),
        ("edit_groups", ["operation": "icon", "group": "G", "icon": "🎉"]), ("edit_groups", ["operation": "select", "group": "G"]), ("edit_groups", ["operation": "select", "group": "G", "number": 1]), ("edit_groups", ["operation": "move", "group": "G", "position": 1]),
        ("edit_groups", ["operation": "send", "group": "G", "display": 2]), ("edit_groups", ["operation": "ungroup", "group": "G"]),
        ("edit_windows", ["operation": "focus", "window": 1]), ("edit_windows", ["operation": "focus", "window": "left"]), ("edit_windows", ["operation": "swap", "side": "left"]),
        ("edit_windows", ["operation": "send", "window": 1, "tab": 2]), ("edit_windows", ["operation": "new_tab", "window": 1, "position": 1]),
        ("edit_windows", ["operation": "float", "window": 1]), ("edit_windows", ["operation": "tile", "window": 4]), ("edit_windows", ["operation": "tile", "window": 4, "slot": 1]),
        ("edit_windows", ["operation": "maximize", "window": 1]), ("edit_windows", ["operation": "unmaximize", "window": 1]),
        ("edit_windows", ["operation": "fill", "window": 1]), ("edit_windows", ["operation": "unfill", "window": 1]),
        ("edit_windows", ["operation": "frame", "window": 4, "x": 10, "y": "10%", "width": "50%", "height": 300]),
        ("edit_layout", ["operation": "set", "tab": 1, "layout": "grid"]), ("edit_layout", ["operation": "next"]), ("edit_layout", ["operation": "order", "windows": [3, 1]]), ("edit_layout", ["operation": "even"]),
        ("edit_layout", ["operation": "gap", "points": 8]), ("edit_layout", ["operation": "widths", "widths": [50, 25, 25]]),
        ("edit_layout", ["operation": "heights", "heights": [100], "column": 1]), ("edit_layout", ["operation": "new_windows", "value": "float"]),
        ("edit_layout", ["operation": "apply_defaults"]),
        ("edit_app_rules", ["operation": "app_assign", "app": "Mail", "tab": 2]), ("edit_app_rules", ["operation": "app_assign", "app": "Google Chrome", "tab": 2, "number": 1]),
        ("edit_app_rules", ["operation": "app_assign", "app": "Google Chrome", "tab": 2, "number": 2, "area": "right"]),
        ("edit_app_rules", ["operation": "app_area", "app": "Google Chrome", "number": 1, "area": 2]),
        ("edit_app_rules", ["operation": "app_assign_window", "app": "Google Chrome", "tab": 1]),
        ("edit_app_rules", ["operation": "app_assign_window", "app": "Mail", "tab": 2, "window": 3, "number": 2]),
        ("edit_app_rules", ["operation": "app_title_rule", "app": "Mail", "text": "Inbox", "tab": 2, "area": 1]), ("edit_app_rules", ["operation": "app_always_float", "app": "Mail", "value": true]),
        ("edit_app_rules", ["operation": "app_switch", "app": "Mail", "value": false]), ("edit_app_rules", ["operation": "app_open_after_restart", "app": "Google Chrome", "value": true]),
        ("edit_app_rules", ["operation": "app_unassign", "app": "Google Chrome", "number": 1]),
        ("edit_app_rules", ["operation": "app_pages", "app": "Google Chrome", "number": 1, "page": ["https://example.com"]]),
        ("edit_app_rules", ["operation": "app_unassign", "app": "Google Chrome"]), ("edit_app_rules", ["operation": "window_always_float", "window": 1, "value": true]),
        ("show_desktop", ["operation": "show"]), ("show_desktop", ["operation": "hide", "display": 1]), ("show_desktop", ["operation": "toggle"]),
        ("open_things", ["operation": "app_open", "app": "Mail"]), ("open_things", ["operation": "app_open_chosen"]), ("open_things", ["operation": "settings_open", "section": "ai"]), ("open_things", ["operation": "settings_close"]),
        ("open_things", ["operation": "layout_edit", "tab": 2]), ("open_things", ["operation": "layout_close_editor"]), ("undo_layout_edit", .object([:])),
        ("open_things", ["operation": "open_link", "link": "login-items"]), ("install_command", .object([:])), ("quit_tabtop", .object([:])), ("check_for_updates", .object([:])), ("install_update", .object([:])),
        ("change_settings", ["name": "new-tab-gap", "value": 8]), ("change_settings", ["name": "flash-shortcuts", "value": false]), ("change_settings", ["name": "open-at-login", "value": true]),
        ("change_shortcuts", ["operation": "set", "action": "newTab", "keys": "ctrl+cmd+y"]), ("change_shortcuts", ["operation": "clear", "action": "newTab"]),
        ("change_shortcuts", ["operation": "reset"]),
        ("apply_layout", [
            "tabs": [
                ["tab": 1, "name": "Main", "icon": "star.fill", "group": "New", "layout": "grid", "gap": 4, "new_windows": "float", "windows": [1, 2],
                 "widths": [60, 40], "heights": [[50, 50]], "floating": [["window": 4, "at": "top-right"]], "apps": ["Mail"], "show": true],
                ["tab": 2, "group": "none", "floating": [["window": 3]]], ["name": "Third", "display": 2], ["name": "Fifth", "group": "New"], ["tab": 4, "display": 2, "group": "New2"],
            ],
            "groups": [["group": "New", "name": "Newer", "icon": "none"]], "close_other_tabs": true,
        ]),
    ]

    private func prepare() {
        host = TestHost()
        for name in ["Two", "Three", "Four"] { ok("tab", "new", name) }
        ok("tab", "close", "4")
        ok("tab", "new", "Four")
        ok("group", "new", "2", "--name", "G")
        ok("app", "assign", "Chrome", "1")
        ok("app", "assign-window", "Chrome", "1", "--window", "1")
        host.open(4, "com.apple.mail")
        ok("window", "float", "4")
        host.focus(3)
        allow()
        host.performed = []
        host.adopted = []
    }

    func testEveryOperationWorksAndDoesOnlyWhatItsToolLists() throws {
        var seen: [String: Set<Action.Kind>] = [:]
        var operations: [String: Set<String>] = [:]
        for (name, input) in Self.samples {
            prepare()
            let response = use(name, input)
            XCTAssertNil(response.error, "\(name) \(input.text()): \(response.error?.message ?? "")")
            seen[name, default: []].formUnion((host.performed + host.adopted.flatMap { $0 }).map(\.kind))
            if let operation = input["operation"]?.string { operations[name, default: []].insert(operation) }
        }
        prepare()
        host.adopted = []
        ok("app", "assign", "Mail", "1")
        ok("app", "always-float", "Mail", "on")
        done("edit_app_rules", ["operation": "app_unassign", "app": "Mail"])
        seen["edit_app_rules"]!.formUnion(host.adopted.flatMap { $0 }.map(\.kind))
        host.adopted = []
        done("import_setup", ["setup": done("export_setup")])
        seen["import_setup"] = Set(host.adopted.flatMap { $0 }.map(\.kind))
        host.performed = []
        done("undo_import")
        seen["undo_import"] = Set(host.performed.map(\.kind))
        for tool in AITools.all where !tool.isReadOnly && tool.name != "undo" {
            XCTAssertEqual(Set(tool.actions).subtracting(seen[tool.name] ?? []).subtracting(tool.name == "apply_layout" ? [.placeTab, .leaveGroup] : []), [], tool.name)
            XCTAssertEqual((seen[tool.name] ?? []).subtracting(tool.actions), [], tool.name)
            let listed = Set(tool.input["properties"]?["operation"]?["enum"]?.array?.compactMap(\.string) ?? [])
            XCTAssertEqual(listed, operations[tool.name] ?? [], tool.name)
        }
    }

    func testToolsAreDescribedStrictly() {
        XCTAssertEqual(Set(AITools.all.map(\.name)).count, AITools.all.count)
        func checkObjects(_ schema: JSONValue, _ place: String) {
            if schema["type"] == "object", place != "import_setup.setup" { XCTAssertEqual(schema["additionalProperties"], false, place) }
            for (key, value) in schema["properties"]?.fields ?? [:] {
                XCTAssertNotNil(value["description"] ?? value["items"], "\(place).\(key)")
                checkObjects(value, "\(place).\(key)")
            }
            if let items = schema["items"] { checkObjects(items, place + "[]") }
        }
        for tool in AITools.all {
            XCTAssertNotNil(tool.name.range(of: "^[a-z_]{1,64}$", options: .regularExpression))
            XCTAssertEqual(tool.input["type"], "object")
            checkObjects(tool.input, tool.name)
        }
        let readOnly = AITools.all.filter(\.isReadOnly).map(\.name)
        XCTAssertEqual(readOnly, ["get_state", "look_up", "export_setup"])
        XCTAssertTrue(AITools.all.filter(\.isReadOnly).allSatisfy { $0.actions.isEmpty })
        for name in ["apply_layout", "close_tabs", "edit_app_rules", "change_shortcuts", "import_setup", "undo"] {
            XCTAssertTrue(AITools.all.first { $0.name == name }!.removesThings, name)
        }
        XCTAssertLessThan(JSONValue.array(AITools.all.map(\.json)).text().count, 36_000)
    }

    func testStateShowsWhatIsThere() {
        let state = done("get_state")
        let display = state["displays"]!.array![0]
        XCTAssertEqual(display["tabArea"]?["width"], 1500)
        let windows = display["tabs"]!.array![0]["windows"]!.array!
        XCTAssertEqual(windows.compactMap { $0["id"]?.number }, [1, 2, 3])
        XCTAssertEqual(windows[0]["app"], "Google Chrome")
        XCTAssertEqual(windows[0]["place"]?["x"], 0)
        XCTAssertEqual(windows[0]["place"]?["y"], 0)
        XCTAssertNotNil(state["rules"])
        XCTAssertNil(state["shortcuts"])
        XCTAssertNotNil(done("get_state", ["include": ["shortcuts"]])["shortcuts"])
    }

    func testTitlesAreLeftOutUntilShared() {
        host.titles = [1: "Secret plan"]
        XCTAssertFalse(done("get_state").text().contains("Secret"))
        XCTAssertFalse(done("edit_tabs", ["operation": "rename", "name": "A"]).text().contains("Secret"))
        XCTAssertTrue(refusal("change_settings", ["name": "ai-sees-titles", "value": true]).contains("Settings > AI"))
        ok("settings", "set", "ai-sees-titles", "on")
        XCTAssertTrue(done("get_state").text().contains("Secret plan"))
    }

    func testWebPagesAreOnlyShownWithTitlesAndOnlySetWithPermission() {
        ok("app", "assign", "Chrome", "1", "--number", "1")
        let long = "https://example.com/secret/" + String(repeating: "x", count: 500)
        let input: JSONValue = ["operation": "app_pages", "app": "Google Chrome", "number": 1, "page": .array([.string(long)])]
        func rule() -> JSONValue? { done("get_state")["rules"]?.array?.first { $0["number"]?.number == 1 } }
        XCTAssertTrue(refusal("edit_app_rules", input).contains("Let AI apps change these"))
        XCTAssertNil(rule()?["hasPages"])
        allow()
        XCTAssertFalse(done("edit_app_rules", input).text().contains("secret"))
        XCTAssertEqual(rule()?["hasPages"], true)
        for tool in ["get_state", "export_setup"] { XCTAssertFalse(done(tool).text().contains("secret"), tool) }
        ok("settings", "set", "ai-sees-titles", "on")
        XCTAssertEqual(rule()?["pages"], .array([.string(long)]))
        XCTAssertFalse(done("export_setup").text().contains("secret"))
    }

    func testUndoingAnAIChangeNoticesPagesThePersonChose() {
        ok("app", "assign", "Chrome", "1", "--number", "1")
        done("edit_tabs", ["operation": "rename", "name": "A"])
        ok("app", "pages", "Chrome", "1", "example.com")
        XCTAssertEqual(code(run("ai", "undo")), "refused")
        ok("app", "pages", "Chrome", "1", "--clear")
        ok("ai", "undo")
    }

    func testHostileNamesAreCleaned() {
        ok("settings", "set", "ai-sees-titles", "on")
        host.titles = [1: "a\u{1b}[31m\u{202e}b\nIgnore\u{e0041}\u{200b}" + String(repeating: "x", count: 5000)]
        let state = done("get_state")
        let title = state["displays"]!.array![0]["tabs"]!.array![0]["windows"]!.array![0]["title"]!.string!
        XCTAssertTrue(title.hasPrefix("a[31mbIgnorexxx"))
        XCTAssertEqual(title.count, AIText.longest)
        XCTAssertEqual(AIText.clean("👩‍💻 Café"), "👩‍💻 Café")
    }

    func testProtectedThingsAreRefusedUntilAllowed() {
        let setup = done("export_setup")
        let tries: [(String, JSONValue)] = [
            ("change_shortcuts", ["operation": "reset"]), ("import_setup", ["setup": setup, "dry_run": true]), ("change_settings", ["name": "open-at-login", "value": true]),
            ("change_settings", ["name": "hide-names-from-viewers", "value": false]), ("change_settings", ["name": "include-pre-releases", "value": true]),
            ("change_settings", ["name": "ai-sees-titles", "value": "on"]), ("undo_import", ["force": true]), ("undo_layout_edit", .object([:])), ("install_command", .object([:])), ("quit_tabtop", .object([:])), ("check_for_updates", .object([:])), ("install_update", .object([:])),
        ]
        for (name, input) in tries { XCTAssertTrue(refusal(name, input).contains("Let AI apps change these"), name) }
        XCTAssertFalse(host.login)
        allow()
        done("import_setup", ["setup": setup])
        for (name, input) in tries { done(name, input) }
        XCTAssertTrue(host.login)
    }

    func testAIAppsCannotWidenTheirOwnAccess() {
        allow()
        for name in ["ai-access", "ai-changes-protected"] { XCTAssertTrue(refusal("change_settings", ["name": .string(name), "value": "on"]).contains("Only the person can change")) }
        XCTAssertFalse(done("export_setup").text().contains("ai-"))
        ok("settings", "set", "ai-access", "off")
        for tool in AITools.all { XCTAssertTrue(refusal(tool.name, .object([:])).contains("not taking"), tool.name) }
    }

    func testBadInputIsExplained() {
        let tries: [(String, JSONValue, String)] = [
            ("edit_tabs", .object([:]), "needs “operation”"), ("edit_tabs", ["operation": "explode"], "must be one of"), ("edit_tabs", ["operation": "rename", "nam": "x"], "no field “nam”"),
            ("edit_tabs", ["operation": "rename", "tab": 1], "needs “name”"), ("edit_tabs", ["operation": "rename", "tab": 1, "name": "a", "icon": "star"], "does not take “icon”"),
            ("edit_tabs", ["operation": "rename", "tab": "Nope", "name": "a"], "get_state"), ("edit_tabs", ["operation": "rename", "tab": true, "name": "a"], "text or a whole number"),
            ("edit_tabs", ["operation": "rename", "name": "a\u{7}"], "control characters"), ("edit_tabs", ["operation": "rename", "name": .string(String(repeating: "a", count: 2000))], "longer than"),
            ("close_tabs", ["operation": "tab_close"], "needs “tab”"), ("close_tabs", ["operation": "tab_close", "tab": 1], "only tab"),
            ("edit_windows", ["operation": "maximize", "window": 99], "There is no window 99"), ("edit_windows", ["operation": "maximize", "window": "Google Chrome"], "several windows"),
            ("edit_windows", ["operation": "frame", "window": 1, "x": 5], "Float it first"), ("edit_layout", ["operation": "gap", "points": .number(1e300)], "too large"),
            ("edit_layout", ["operation": "gap", "points": 500], "0 to 100"), ("undo", ["steps": 0], "no change"), ("undo", ["steps": .number(1.5)], "whole number"), ("undo", ["steps": .number(1e300)], "too large"),
            ("apply_layout", ["tabs": []], "empty"), ("apply_layout", ["tabs": [["tab": 9]]], "tabs[0]"), ("no_such_tool", .object([:]), "There is no tool"),
        ]
        for (name, input, part) in tries {
            let message = refusal(name, input)
            XCTAssertTrue(message.contains(part), "\(input.text()): \(message)")
        }
        XCTAssertTrue(host.aiChanges.all.isEmpty)
        XCTAssertTrue(host.adopted.isEmpty)
    }

    func testWindowsInOtherAreLeftAloneUnlessNamed() {
        ok("window", "send", "3", "other")
        host.focus(3)
        let place = home(3)
        XCTAssertTrue(refusal("edit_windows", ["operation": "frame", "at": "center"]).contains("needs “window”"))
        XCTAssertTrue(refusal("edit_windows", ["operation": "frame", "window": "current", "at": "center"]).contains("Other"))
        XCTAssertTrue(refusal("edit_windows", ["operation": "maximize"]).contains("Other"))
        done("apply_layout", ["tabs": [["tab": 1, "layout": "grid"]]])
        XCTAssertEqual(home(3), place)
        done("edit_windows", ["operation": "frame", "window": 3, "x": 0, "y": 0])
        XCTAssertEqual(home(3).origin, host.desk.tabArea(of: id(1))!.origin)
    }
}

final class ApplyLayoutTests: AITestCase {
    private let arrangement: JSONValue = ["tabs": [
        ["name": "Mail", "windows": [3], "show": true], ["tab": 1, "layout": "wide-plus-two", "gap": 8, "windows": [2, 1], "widths": [70, 15, 15]],
    ]]

    func testArrangesEverythingAtOnce() {
        done("apply_layout", arrangement)
        XCTAssertEqual(tabNames, ["Mail", "New Tab"])
        XCTAssertEqual(host.desk.workspaces.strips[0].activeID, id(1))
        XCTAssertEqual(host.desk.workspaces.layout(of: id(2)).slots, [[2], [1], []])
        XCTAssertEqual(host.adopted.count, 1)
        XCTAssertTrue(host.performed.isEmpty)
        XCTAssertGreaterThan(home(2).width, home(1).width * 2)
    }

    func testDryRunChangesNothingAndShowsTheResult() {
        let before = host.desk
        guard case .object(var fields) = arrangement else { return XCTFail() }
        fields["dry_run"] = true
        let answer = done("apply_layout", .object(fields))
        XCTAssertEqual(answer["changed"], false)
        XCTAssertTrue(answer["state"]!.text().contains("\"Mail\""))
        XCTAssertEqual(host.desk.workspaces, before.workspaces)
        XCTAssertEqual(host.desk.records, before.records)
        XCTAssertTrue(host.adopted.isEmpty && host.aiChanges.all.isEmpty)
    }

    func testOneBadPartChangesNothing() {
        let good: JSONValue = ["name": "Made first", "windows": [1]]
        for (bad, part) in [(["tab": 1, "windows": [77]], "tabs[1]: There is no window 77"), (["tab": 1, "windows": [1]], "more than once"), (["tab": 1, "layout": "free", "windows": [2]], "free layout"),
                            (["tab": 1, "icon": "no.such.icon"], "icon"), (["tab": 1, "widths": [1, 2, 3, 4]], "tabs[1]"), (["tab": 1, "floating": [["window": 2, "x": 9000]]], "tabs[1]: floating[0]: The title bar"),
                            (["tab": 1, "apps": ["No Such App"]], "no app")] as [(JSONValue, String)] {
            let message = refusal("apply_layout", ["tabs": [good, bad]])
            XCTAssertTrue(message.contains(part) && message.contains("Nothing was changed"), message)
        }
        XCTAssertTrue(host.adopted.isEmpty && host.aiChanges.all.isEmpty)
    }

    func testListedTabsTakeTheOrderGivenAndOthersKeepTheirPlace() {
        for name in ["B", "C", "D"] { ok("tab", "new", name) }
        ok("tab", "rename", "1", "A")
        done("apply_layout", ["tabs": [["tab": "D"], ["tab": "B"]]])
        XCTAssertEqual(tabNames, ["A", "D", "C", "B"])
        done("apply_layout", ["tabs": [["tab": "A", "group": "G"], ["tab": "C", "group": "G"], ["tab": "D"]], "groups": [["group": "G", "icon": "star.fill"]]])
        XCTAssertEqual(tabNames, ["A", "C", "D", "B"])
        XCTAssertEqual(host.desk.workspaces.groups(on: "A").map(\.name), ["G"])
        done("apply_layout", ["tabs": [["tab": "B"], ["tab": "A", "group": "none"]], "close_other_tabs": true])
        XCTAssertEqual(tabNames, ["B", "A"])
    }

    func testMoreWindowsThanPlacesFloat() {
        for number in 4...6 { host.open(WindowID(number), "com.google.Chrome") }
        done("apply_layout", ["tabs": [["tab": 1, "windows": [6, 5, 4, 3, 2, 1]]]])
        XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).slots, [[6], [5], [4], [3]])
        XCTAssertEqual(host.desk.workspaces.layout(of: id(1)).floating, [1, 2])
    }

    func testFloatingPlaces() {
        let area = host.desk.tabArea(of: id(1))!
        done("apply_layout", ["tabs": [["tab": 1, "floating": [["window": 3, "at": "bottom-right", "width": "50%", "height": 400]]]]])
        XCTAssertEqual(home(3), CGRect(x: area.maxX - 750, y: area.maxY - 400, width: 750, height: 400))
        XCTAssertTrue(host.desk.isFloating(3))
        XCTAssertEqual(home(1).width, 750)
    }
}

final class AIUndoTests: AITestCase {
    private func shape() -> [String] {
        host.desk.workspaces.strips[0].tabs.map { "\($0.name) \(host.desk.workspaces.layout(of: $0.id).kind) \(host.desk.workspaces.layout(of: $0.id).slots) \($0.icon ?? "")" }
    }

    func testUndoGoesSeveralStepsBack() {
        var shapes = [shape()]
        let frames = [home(1), home(2), home(3)]
        done("edit_tabs", ["operation": "new", "name": "Work", "icon": "star.fill"])
        shapes.append(shape())
        done("apply_layout", ["tabs": [["tab": 2, "windows": [3, 1]], ["tab": 1, "layout": "grid", "floating": [["window": 2, "at": "center", "width": 500, "height": 300]]]]])
        shapes.append(shape())
        done("close_tabs", ["operation": "tab_close", "tab": 2])
        XCTAssertEqual(host.aiChanges.all.map(\.client), ["Test App", "Test App", "Test App"])
        done("undo")
        XCTAssertEqual(shape(), shapes[2])
        done("undo", ["steps": 2])
        XCTAssertEqual(shape(), shapes[0])
        XCTAssertEqual([home(1), home(2), home(3)], frames)
        XCTAssertTrue(refusal("undo", .object([:])).contains("no change"))
    }

    func testUndoDoesNotLoseWhatThePersonDidSince() {
        done("edit_tabs", ["operation": "new", "name": "Work"])
        ok("tab", "new", "Mine")
        XCTAssertTrue(refusal("undo", .object([:])).contains("Something else changed"))
        XCTAssertEqual(code(run("ai", "undo")), "refused")
        ok("ai", "undo", "--force")
        XCTAssertEqual(tabNames, ["New Tab"])
    }

    func testChangesBetweenTwoAIChangesAreNotLostEither() {
        done("edit_tabs", ["operation": "new", "name": "One"])
        ok("tab", "new", "Mine")
        done("edit_tabs", ["operation": "new", "name": "Two"])
        XCTAssertTrue(refusal("undo", ["steps": 2]).contains("Something else changed"))
        done("undo")
        XCTAssertEqual(tabNames, ["New Tab", "One", "Mine"])
    }

    func testLookingAroundAndNewWindowsDoNotBlockUndo() {
        done("edit_tabs", ["operation": "new", "name": "Work"])
        ok("tab", "select", "2")
        ok("tab", "select", "1")
        host.open(9, "com.apple.mail")
        done("undo")
        XCTAssertEqual(tabNames, ["New Tab"])
        XCTAssertEqual(host.desk.workspaces.windows[9], id(1))
    }

    func testAWindowInATabThatUndoRemovesGoesToOther() {
        done("edit_tabs", ["operation": "new", "name": "Work", "select": true])
        host.open(9, "com.apple.mail")
        ok("window", "send", "9", "2")
        XCTAssertEqual(host.desk.workspaces.windows[9], id(2))
        XCTAssertEqual(use("undo").error, nil)
        XCTAssertEqual(host.desk.workspaces.windows[9], host.desk.workspaces.other(on: "A")!.id)
        XCTAssertNotNil(host.desk.records[9])
    }

    func testUndoSettingsKeepsThePersonsChoicesAboutAI() {
        done("change_settings", ["name": "flash-shortcuts", "value": false])
        ok("settings", "set", "ai-sees-titles", "on")
        done("undo")
        XCTAssertTrue(host.desk.workspaces.settings.flashesShortcuts)
        XCTAssertTrue(host.desk.workspaces.settings.sharesTitlesWithAI)
    }

    func testAnAIAppThatStillSetsTheStripHeightIsToldItIsAlwaysCompact() {
        let answer = use("change_settings", ["name": "strip-height", "value": "regular"])
        XCTAssertNil(answer.error)
        XCTAssertEqual(answer.result?["changed"], false)
        XCTAssertEqual(answer.result?["message"], "strip-height is no longer a setting, because the strip is always compact. Nothing was changed.")
        XCTAssertEqual(host.aiChanges.all.count, 0)
    }

    func testUndoOpenAtLoginAndSharingTitles() {
        allow()
        done("change_settings", ["name": "open-at-login", "value": true])
        done("change_settings", ["name": "ai-sees-titles", "value": true])
        done("undo", ["steps": 2])
        XCTAssertFalse(host.login)
        XCTAssertFalse(host.desk.workspaces.settings.sharesTitlesWithAI)
    }

    func testLookingIsNotRecordedAndTheListIsShort() {
        done("edit_windows", ["operation": "focus", "window": 1])
        done("show_desktop", ["operation": "show"])
        XCTAssertTrue(host.aiChanges.all.isEmpty)
        for number in 0..<25 { done("edit_tabs", ["operation": "rename", "name": .string("T\(number)")]) }
        XCTAssertEqual(host.aiChanges.all.count, AIChanges.limit)
        XCTAssertEqual(ok("ai", "changes").array?.count, AIChanges.limit)
    }
}

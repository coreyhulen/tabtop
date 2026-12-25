// SPDX-License-Identifier: MIT

import Foundation
import TileCore

enum ApplyLayout {
    private static let reference = ["string", "integer"]

    static let tool = AITool(name: "apply_layout", title: "Arrange tabs and windows", summary: """
        Arrange tabs and windows in one step. Either all of it happens or none of it. Use dry_run to see the result first. \
        Only what you name changes: tabs you leave out stay, and windows you leave out stay in their tab, after the ones you name. \
        The tabs you list end up in the order you list them, among the places they have now or, for new tabs, at the end. Tabs in no group always come after the groups. \
        Windows cannot be opened or closed, and windows in “other” stay there unless you name them.
        """, removesThings: true, isRepeatable: false,
        input: Schema.object([
            "tabs": Schema.list(tab, most: 50, "The tabs to make or change."),
            "groups": Schema.list(group, most: 50, "How groups look. A tab joins a group through its own “group” field."),
            "close_other_tabs": Schema.value(["boolean"], "Close every tab you did not list. Their windows move to the nearest listed tab, and their app rules are removed."),
            "dry_run": AITools.dryRun,
        ], required: ["tabs"]),
        actions: [.newTab, .renameTab, .colorTab, .iconTab, .sendTab, .placeTab, .newGroup, .joinGroup, .leaveGroup, .moveGroup, .renameGroup, .colorGroup, .iconGroup,
                  .closeTab, .setLayout, .setGap, .tileNewWindows, .setColumns, .setRows, .assignApp, .orderWindows, .dropWindow, .floatWindow, .placeWindow, .selectTab, .rememberColor],
        commands: ["layout apply"], shows: [.rules], run: run)

    private static let tab = Schema.object([
        "tab": Schema.value(reference, "An existing tab: its id, number or name. Leave it out to make a new tab."),
        "name": Schema.value(["string"], "Its name. Empty text names it after its apps."),
        "color": Schema.value(["string"], "\(TabColor.allCases.map(\.name).joined(separator: ", ")), #RRGGBB or none."), "icon": Schema.value(["string"], "One emoji, a symbol name such as star.fill, or none."),
        "group": Schema.value(["string"], "The name or id of its group, which is made if needed, or none."),
        "display": Schema.value(reference, "The display it belongs on: its number, name or id."),
        "layout": Schema.choice(LayoutKind.allCases.map(\.word), LayoutKind.explained),
        "gap": Schema.value(["number"], "Points between windows, 0 to \(Int(Config.gaps.upperBound))."), "new_windows": Schema.choice(["tile", "float"], "What new windows do."),
        "windows": Schema.list(place, most: 50, """
            Window ids to tile, first place first: left to right, then the second row. A list of ids is a stack in one place, such as [12, [34, 56]]. An empty list leaves that area empty, such as [[], 12]. Not for the free layout.
            """),
        "widths": Schema.list(Schema.value(["number"]), most: 4, "One share per column, such as [60, 40]."),
        "heights": Schema.list(Schema.list(Schema.value(["number"]), most: 4, "One share per row."), most: 4, "For each column, one share per row."),
        "floating": Schema.list(Schema.object([
            "window": Schema.value(["integer"], "The window's id."), "at": Schema.choice(Call.spots.map(\.name), "A named spot, instead of x and y."),
            "x": Schema.value(["number", "string"], "Points from the left of the tab area, or percent such as “25%”."),
            "y": Schema.value(["number", "string"], "Points from the top of the tab area, or percent."),
            "width": Schema.value(["number", "string"], "Points or percent."), "height": Schema.value(["number", "string"], "Points or percent."),
        ], required: ["window"]), most: 50, "Windows that float above the layout. Without a place, they keep their own."),
        "apps": Schema.list(Schema.value(["string"]), most: 50, "Apps whose windows open here from now on. Their open windows without a rule of their own move here too."),
        "show": Schema.value(["boolean"], "Switch to this tab at the end."),
    ])

    private static let place: JSONValue = ["type": ["integer", "array"], "items": ["type": "integer"], "minItems": 0, "maxItems": 50]

    private static let group = Schema.object([
        "group": Schema.value(["string"], "Its name or id."), "name": Schema.value(["string"], "A new name."), "color": Schema.value(["string"], "\(TabColor.allCases.map(\.name).joined(separator: ", ")) or #RRGGBB."),
        "icon": Schema.value(["string"], "One emoji, a symbol name or none."),
    ], required: ["group"])

    private static func at<Result>(_ place: String, _ body: () throws -> Result) throws -> Result {
        do { return try body() } catch let error as ControlError { throw ControlError.from(code: error.code, message: "\(place): \(error.message)") }
    }

    private static func run(_ run: ToolRun) throws -> String {
        let wanted = run.input["tabs"]!.array!
        func call(_ fields: JSONValue, _ names: [String]) -> Call {
            run.call(Dictionary(uniqueKeysWithValues: names.compactMap { name in fields[name].map { (name, [$0.plain]) } }))
        }

        let windows = wanted.flatMap { tab in (tab["windows"]?.array ?? []).flatMap { $0.array ?? [$0] } + (tab["floating"]?.array ?? []).compactMap { $0["window"] } }.map(\.plain)
        let repeated = Dictionary(grouping: windows, by: { $0 })
        if let twice = repeated.first(where: { $0.value.count > 1 }).map(\.key) { throw ControlError.usage("Window \(twice) is listed more than once.") }

        var known: [Int: TabID] = [:]
        for (index, fields) in wanted.enumerated() where fields["tab"] != nil {
            let id = try at("tabs[\(index)]") { try call(fields, ["tab"]).normalTab() }
            guard !known.values.contains(id) else { throw ControlError.usage("tabs[\(index)]: That tab is listed twice.") }
            known[index] = id
        }
        let tabs = try wanted.enumerated().map { index, fields in
            try at("tabs[\(index)]") { try known[index] ?? make(fields, call(fields, ["display"])) }
        }
        for (index, fields) in wanted.enumerated() { try at("tabs[\(index)]") { try style(tabs[index], call(fields, ["name", "color", "icon", "group", "display"])) } }
        if run.input["close_other_tabs"]?.bool == true { try closeOthers(than: Set(tabs), run.call()) }
        try sort(tabs, run.call())
        for (index, fields) in wanted.enumerated() { try at("tabs[\(index)]") { try arrange(tabs[index], fields, run) } }
        for (index, fields) in wanted.enumerated() { try at("tabs[\(index)]") { try float(fields["floating"]?.array ?? [], in: tabs[index], run) } }
        for (index, fields) in (run.input["groups"]?.array ?? []).enumerated() {
            try at("groups[\(index)]") { try restyle(call(fields, ["group", "name", "color", "icon"])) }
        }
        for (index, fields) in wanted.enumerated() where fields["show"]?.bool == true { try run.call().act(.selectTab(tabs[index]), asksForFocus: true) }
        return "Arranged \(tabs.count) \(tabs.count == 1 ? "tab" : "tabs") and \(windows.count) \(windows.count == 1 ? "window" : "windows")."
    }

    private static func make(_ fields: JSONValue, _ call: Call) throws -> TabID {
        guard let tab = try call.act(.newTab(on: try call.display(), selects: false)).tab else { throw ControlError.refused("The tab could not be made.") }
        return tab
    }

    private static func style(_ tab: TabID, _ call: Call) throws {
        if call.has("display"), case let display = try call.display(), call.workspaces.strip(holding: tab)?.display != display { try call.act(.sendTab(tab, to: display)) }
        if let name = call.text("name") { try call.act(.renameTab(tab, name)) }
        if call.has("color") {
            let color = try call.color(allowsNone: true)
            try call.act(.colorTab(tab, color))
            if let color, color.custom != nil { try call.act(.rememberColor(color)) }
        }
        if call.has("icon") { try call.act(.iconTab(tab, try call.icon())) }
        guard let name = call.text("group") else { return }
        if name == "none" {
            if call.workspaces.group(of: tab) != nil { try call.act(.leaveGroup(tab)) }
            return
        }
        let own = call.workspaces.group(of: tab)
        do {
            let group = try call.group()
            if own?.id != group { try call.act(.joinGroup(tab, group)) }
        } catch ControlError.notFound {
            guard let group = try call.act(.newGroup(tab)).group else { throw ControlError.refused("The group could not be made.") }
            try call.act(.renameGroup(group, name))
        }
    }

    private static func closeOthers(than kept: Set<TabID>, _ call: Call) throws {
        for strip in call.workspaces.strips {
            for tab in strip.tabs where !kept.contains(tab.id) && call.workspaces.canClose(tab.id) { try call.act(.closeTab(tab.id)) }
        }
    }

    private static func sort(_ wanted: [TabID], _ call: Call) throws {
        for strip in call.workspaces.strips {
            var listed = wanted.filter { strip.index(of: $0) != nil }[...]
            let mixed = strip.tabs.map { listed.isEmpty || !wanted.contains($0.id) ? $0.id : listed.removeFirst() }
            func group(_ tab: TabID) -> GroupID? { call.workspaces.group(of: tab)?.id }
            let groups = mixed.compactMap(group).reduce(into: [GroupID]()) { if !$0.contains($1) { $0.append($1) } }
            for (place, id) in groups.enumerated() where groups != call.workspaces.groups(on: strip.display).map(\.id) { try call.act(.moveGroup(id, to: place)) }
            let target = groups.flatMap { id in mixed.filter { group($0) == id } } + mixed.filter { group($0) == nil }
            for (index, tab) in target.enumerated() where call.workspaces.strip(on: strip.display)?.index(of: tab) != index {
                try call.act(.placeTab(tab, TabSpot(index: index, group: group(tab))))
            }
        }
    }

    private static func arrange(_ tab: TabID, _ fields: JSONValue, _ run: ToolRun) throws {
        let call = run.call()
        if let layout = fields["layout"]?.string { try call.act(.setLayout(tab, LayoutKind(word: layout)!)) }
        if let gap = fields["gap"]?.number { try call.act(.setGap(tab, gap)) }
        if let word = fields["new_windows"]?.string { try call.act(.tileNewWindows(tab, word == "tile")) }
        for app in fields["apps"]?.array ?? [] { try call.act(.assignApp(try run.call(["app": [app.plain]]).app(), to: tab)) }
        if let windows = fields["windows"]?.array {
            try call.act(.orderWindows(tab, try windows.map { place in
                try (place.array ?? [place]).map { try run.call(["window": [$0.plain]]).window() }
            }))
        }
        if let widths = fields["widths"]?.array { try call.act(.setColumns(tab, widths.compactMap(\.number).map { CGFloat($0) })) }
        for (column, heights) in (fields["heights"]?.array ?? []).enumerated() {
            try call.act(.setRows(tab, column: column, (heights.array ?? []).compactMap(\.number).map { CGFloat($0) }))
        }
    }

    private static func float(_ floating: [JSONValue], in tab: TabID, _ run: ToolRun) throws {
        for (index, fields) in floating.enumerated() {
            try at("floating[\(index)]") {
                let names = ["window", "at", "x", "y", "width", "height"]
                let arguments = Dictionary(uniqueKeysWithValues: names.compactMap { name in fields[name].map { (name, [$0.plain]) } })
                let call = run.call(arguments)
                let window = try call.window()
                if call.workspaces.windows[window] != tab { try call.act(.dropWindow(window, .tab(tab))) }
                if call.workspaces.layout(of: tab).kind != .free, !call.desk.isFloating(window) { try call.act(.floatWindow(window, true)) }
                guard arguments.count > 1 else { return }
                for name in names.dropFirst(2) {
                    if let text = call.text(name), Length(text) == nil { throw ControlError.usage("“\(text)” is neither a number of points nor a percentage such as “25%”.") }
                }
                try call.act(.placeWindow(window, try call.frame(of: window)))
            }
        }
    }

    private static func restyle(_ call: Call) throws {
        let group = try call.group()
        if let name = call.text("name") { try call.act(.renameGroup(group, name)) }
        if let color = try call.color() {
            try call.act(.colorGroup(group, color))
            if color.custom != nil { try call.act(.rememberColor(color)) }
        }
        if call.has("icon") { try call.act(.iconGroup(group, try call.icon())) }
    }
}

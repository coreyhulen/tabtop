// SPDX-License-Identifier: MIT

import CoreGraphics
import Foundation
import TileCore

public enum Commands {
    private static let tab = Parameter.argument("tab", .tab, "A tab: its number, name or id, or current, last or other. Current if left out.", isRequired: false)
    private static let group = Parameter.argument("group", .group, "A group: its name or id, or current. Current if left out.", isRequired: false)
    private static let window = Parameter.argument("window", .window, "A window: its id, its app if that has one window, or current. Current if left out.", isRequired: false)
    private static let app = Parameter.argument("app", .app, "An app: its name or bundle id.")
    private static let display = Parameter.argument("display", .display, "A display: its number, name or id, or current.")
    private static let select = Parameter.flag("select", "Also switch to the tab.")
    private static let icon = Parameter.argument("icon", .icon, "One emoji, a symbol name such as star.fill, or none.")
    private static let layouts = LayoutKind.allCases.map(\.word)
    private static let tabColumns = ["number", "name", "windows", "layout", "groupName", "icon", "isCurrent"]
    private static let windowColumns = ["id", "appName", "tabName", "state", "isVisible", "hasFocus", "title"]
    private static let layoutColumns = ["layout", "gap", "newWindows", "widths", "heights"]

    private static func command(_ path: String, _ summary: String, _ parameters: [Parameter] = [], actions: [Action.Kind] = [],
                                place: Command.Place = .app, columns: [String] = [], printsJSON: Bool = true, _ run: @escaping (Call) throws -> Answer) -> Command {
        Command(path: path.split(separator: " ").map(String.init), summary: summary, parameters: parameters, place: place, actions: actions,
                columns: columns, printsJSON: printsJSON, run: run)
    }

    private static func here(_ path: String, _ summary: String, _ parameters: [Parameter] = [], actions: [Action.Kind] = [], printsJSON: Bool = false) -> Command {
        command(path, summary, parameters, actions: actions, place: .here, printsJSON: printsJSON) { _ in throw ControlError.failed("This command does not run in the app.") }
    }

    private static func changedTab(_ call: Call, _ tab: TabID, _ message: String) -> Answer { Answer(result: call.json(tab), message: "\(message) tab \(call.label(tab)).") }

    private static func onTab(_ call: Call, _ action: (TabID) throws -> Action, _ message: String, asksForFocus: Bool = false) throws -> Answer {
        let tab = try call.normalTab()
        try call.act(try action(tab), asksForFocus: asksForFocus)
        return changedTab(call, tab, message)
    }

    private static func onGroup(_ call: Call, _ message: String, _ action: (GroupID) throws -> Action) throws -> Answer {
        let group = try call.group()
        try call.act(try action(group))
        return Answer(result: call.json(group: group), message: message)
    }

    private static func onLayout(_ call: Call, _ action: (TabID) throws -> Action) throws -> Answer {
        let tab = try call.normalTab()
        try call.act(try action(tab))
        return Answer(result: call.json(layoutOf: tab), message: "Changed the layout of tab \(call.label(tab)).")
    }

    private static func onWindow(_ call: Call, _ message: String, asksForFocus: Bool = false, _ action: (WindowID) throws -> Action) throws -> Answer {
        let window = try call.window()
        try call.act(try action(window), asksForFocus: asksForFocus)
        return Answer(result: call.json(window: window), message: "\(message) window \(window).")
    }

    private static func onRules(_ call: Call, _ action: Action, _ message: String) throws -> Answer {
        try call.act(action)
        return Answer(result: call.rules, message: message)
    }

    private static func style(_ group: GroupID, _ icon: String?, _ call: Call) throws {
        if let name = call.text("name") { try call.act(.renameGroup(group, name)) }
        if call.has("icon") { try call.act(.iconGroup(group, icon)) }
    }

    private static func goTo(_ tab: TabID?, _ call: Call) throws -> Answer {
        guard let tab else { throw ControlError.refused("There is no such tab.") }
        try call.act(.selectTab(tab), asksForFocus: true)
        return changedTab(call, tab, "Switched to")
    }

    public static let all: [Command] = tabs + groups + windows + layoutCommands + apps + icons + desktop + settings + shortcuts + config + ai + update + general

    private static let tabs: [Command] = [
        command("tab list", "List the tabs on every display.", place: .appOrSaved, columns: tabColumns) { Answer(result: $0.tabs, message: "") },
        command("tab new", "Make a tab. It stays in the background unless you add --select.", [
            .argument("name", .text, "Its name. Without one, it is named after its apps.", isRequired: false),
            .option("display", .display, "Where to put it."), .option("after", .tab, "The tab to put it after."),
            .option("group", .group, "The group to add it to."), .option("icon", .icon, "Its icon."), select,
        ], actions: [.newTab, .renameTab, .iconTab, .joinGroup, .selectTab]) { call in
            let display = call.has("display") ? try call.display() : nil
            let after = call.has("after") ? try call.normalTab("after") : nil
            let group = call.has("group") ? try call.group() : nil
            let icon = try call.icon()
            guard let tab = try call.act(.newTab(on: display, after: after, selects: false)).tab else { throw ControlError.refused("The tab could not be made.") }
            if let name = call.text("name") { try call.act(.renameTab(tab, name)) }
            if let icon { try call.act(.iconTab(tab, icon)) }
            if let group, call.workspaces.group(of: tab)?.id != group { try call.act(.joinGroup(tab, group)) }
            if call.has("select") { try call.act(.selectTab(tab), asksForFocus: true) }
            return changedTab(call, tab, "Made")
        },
        command("tab select", "Switch to a tab.", [.argument("tab", .tab, "A tab: its number, name or id, or last or other.")], actions: [.selectTab]) {
            try goTo(try $0.tab(), $0)
        },
        command("tab next", "Switch to the next tab, through the tabs of every group.", actions: [.selectTab]) { try goTo($0.workspaces.tab(offsetFromActive: 1), $0) },
        command("tab previous", "Switch to the previous tab, through the tabs of every group.", actions: [.selectTab]) { try goTo($0.workspaces.tab(offsetFromActive: -1), $0) },
        command("tab close", "Close a tab. Its windows move to the nearest tab, and no app quits.", [tab], actions: [.closeTab]) { call in
            let tab = try call.normalTab()
            let label = call.label(tab)
            try call.act(.closeTab(tab))
            return Answer(result: call.tabs, message: "Closed tab \(label).")
        },
        command("tab close-others", "Close every other tab on the display.", [tab], actions: [.closeOtherTabs]) {
            try onTab($0, { .closeOtherTabs($0) }, "Closed the tabs around")
        },
        command("tab close-right", "Close the tabs to the right in the same group, or the ones in no group.", [tab], actions: [.closeTabsToRight]) {
            try onTab($0, { .closeTabsToRight($0) }, "Closed the tabs to the right of")
        },
        command("tab reopen", "Reopen the tab closed last, and switch to it.", actions: [.reopenTab]) { call in
            guard let tab = try call.act(.reopenTab, asksForFocus: true).tab else { throw ControlError.refused("There is no closed tab to reopen.") }
            return changedTab(call, tab, "Reopened")
        },
        command("tab rename", "Rename a tab.", [tab, .argument("name", .text, "The new name.")], actions: [.renameTab]) { call in
            try onTab(call, { .renameTab($0, call.text("name")!) }, "Renamed")
        },
        command("tab use-app-names", "Name a tab after its apps again.", [tab], actions: [.renameTab]) { try onTab($0, { .renameTab($0, "") }, "Renamed") },
        command("tab icon", "Set a tab's icon.", [tab, icon], actions: [.iconTab]) { call in try onTab(call, { .iconTab($0, try call.icon()) }, "Changed the icon of") },
        command("tab move", "Move a tab along its row, or into a group.", [
            tab, .argument("position", .text, "A position counted from 1, as in tab list, or left or right. It never joins or leaves a group unless you use --group."), .option("group", .group, "Put it inside this group."),
        ], actions: [.placeTab, .nudgeTab]) { call in
            try onTab(call, { tab in
                switch call.text("position")! {
                case "left": return .nudgeTab(tab, by: -1)
                case "right": return .nudgeTab(tab, by: 1)
                default: return .placeTab(tab, try call.spot(at: try call.whole("position")!, on: call.workspaces.strip(holding: tab)!.display, moving: tab))
                }
            }, "Moved")
        },
        command("tab duplicate", "Make another tab with the same name and icon.", [tab, select], actions: [.newTab, .selectTab]) { call in
            let source = try call.normalTab()
            guard let copy = try call.act(.newTab(after: source, copying: source, selects: false)).tab else { throw ControlError.refused("The tab could not be made.") }
            if call.has("select") { try call.act(.selectTab(copy), asksForFocus: true) }
            return changedTab(call, copy, "Made")
        },
        command("tab send", "Send a tab to another display.", [tab, display], actions: [.sendTab]) { call in
            try onTab(call, { .sendTab($0, to: try call.display()) }, "Sent")
        },
    ]

    private static let groups: [Command] = [
        command("group list", "List the tab groups.", place: .appOrSaved, columns: ["name", "count", "icon", "isShown", "id"]) { call in
            Answer(result: .array(call.groups.map { call.json(group: $0.id) }), message: "")
        },
        command("group new", "Put a tab in a new group. It gets a random emoji unless you add --icon.", [
            tab, .option("name", .text, "The group's name."), .option("icon", .icon, "Its icon."),
        ], actions: [.newGroup, .renameGroup, .iconGroup]) { call in
            let (tab, icon) = (try call.normalTab(), try call.icon())
            guard let group = try call.act(.newGroup(tab)).group else { throw ControlError.refused("The group could not be made.") }
            try style(group, icon, call)
            return Answer(result: call.json(group: group), message: "Made a group with tab \(call.label(tab)).")
        },
        command("group new-with-tab", "Make a tab in a new group. The group gets a random emoji unless you add --icon.", [
            .option("name", .text, "The group's name."), .option("icon", .icon, "Its icon."),
            .option("display", .display, "Where to put it."), select,
        ], actions: [.newTabInNewGroup, .renameGroup, .iconGroup, .selectTab]) { call in
            let (display, icon) = (call.has("display") ? try call.display() : nil, try call.icon())
            let made = try call.act(.newTabInNewGroup(on: display, selects: false))
            guard let tab = made.tab, let group = made.group else { throw ControlError.refused("The group could not be made.") }
            try style(group, icon, call)
            if call.has("select") { try call.act(.selectTab(tab), asksForFocus: true) }
            return Answer(result: call.json(group: group), message: "Made a group with tab \(call.label(tab)).")
        },
        command("group add", "Add a tab to a group.", [tab, .argument("group", .group, "A group: its name or id, or current.")], actions: [.joinGroup]) { call in
            let group = try call.group()
            return try onTab(call, { .joinGroup($0, group) }, "Added")
        },
        command("group remove", "Take a tab out of its group.", [tab], actions: [.leaveGroup]) { try onTab($0, { .leaveGroup($0) }, "Took out") },
        command("group new-tab", "Make a tab in a group.", [group, select], actions: [.newTabInGroup, .selectTab]) { call in
            guard let tab = try call.act(.newTabInGroup(try call.group(), selects: false)).tab else { throw ControlError.refused("The tab could not be made.") }
            if call.has("select") { try call.act(.selectTab(tab), asksForFocus: true) }
            return changedTab(call, tab, "Made")
        },
        command("group rename", "Rename a group. An empty name removes it.", [group, .argument("name", .text, "The new name.")], actions: [.renameGroup]) { call in
            try onGroup(call, "Renamed the group.") { .renameGroup($0, call.text("name")!) }
        },
        command("group icon", "Set a group's icon.", [group, icon], actions: [.iconGroup]) { call in
            try onGroup(call, "Changed the group's icon.") { .iconGroup($0, try call.icon()) }
        },
        command("group select", "Switch to the first tab in a group, or to the one you number.", [
            group, .option("number", .number, "Which of the group's tabs, counted from 1. The first if left out."),
        ], actions: [.selectTab]) {
            try goTo($0.workspaces.tab(try $0.whole("number") ?? 1, in: try $0.group()), $0)
        },
        command("group move", "Move a group along the top row.", [group, .argument("position", .number, "Where it goes among the groups and tabs of the top row, counted from 1.")],
                actions: [.moveGroup]) { call in
            let position = try call.whole("position")!
            return try onGroup(call, "Moved the group.") { .moveGroup($0, to: position - 1) }
        },
        command("group send", "Send a group to another display.", [group, display], actions: [.sendGroup]) { call in
            try onGroup(call, "Sent the group.") { .sendGroup($0, to: try call.display()) }
        },
        command("group ungroup", "Remove a group and keep its tabs.", [group], actions: [.ungroup]) { try onGroup($0, "Removed the group.") { .ungroup($0) } },
        command("group close", "Close a group and its tabs. Windows move to the nearest tab, and no app quits.", [group], actions: [.closeGroup]) {
            try onGroup($0, "Closed the group.") { .closeGroup($0) }
        },
    ]

    private static let windows: [Command] = [
        command("window list", "List the windows Tabtop manages.", [
            .option("tab", .tab, "Only windows in this tab."), .flag("titles", "Also show window titles."),
        ], columns: windowColumns) { call in
            Answer(result: call.windows(in: call.has("tab") ? try call.tab() : nil, titles: call.has("titles")), message: "")
        },
        command("window focus", "Focus a window, or the one on that side of the current window.", [
            .argument("window", .window, "A window: its id or app, or left, right, up or down."),
        ], actions: [.focusWindow, .focusSide]) { call in
            if let side = Side(rawValue: call.text("window")!) {
                try call.act(.focusSide(side), asksForFocus: true)
                return Answer(result: .null, message: "Focused the window on that side.")
            }
            return try onWindow(call, "Focused", asksForFocus: true) { .focusWindow($0) }
        },
        command("window swap", "Swap the current window with the one on that side.", [.argument("side", .side, "left, right, up or down.")], actions: [.swapSide]) { call in
            try call.act(.swapSide(Side(rawValue: call.text("side")!)!))
            return Answer(result: .null, message: "Swapped the windows.")
        },
        command("window send", "Send a window to a tab. You stay where you are.", [window, .argument("tab", .tab, "A tab: its number, name or id, or current, last or other.")],
                actions: [.dropWindow]) { call in
            let tab = try call.tab()
            return try onWindow(call, "Sent") { .dropWindow($0, .tab(tab)) }
        },
        command("window new-tab", "Send a window to a new tab.", [
            window, .option("position", .number, "The new tab's position, counted from 1, as in tab list. A tab placed between two tabs of a group joins it. The end if left out."),
            .option("group", .group, "Put the tab inside this group."), .option("display", .display, "Where to put the tab."),
        ], actions: [.dropWindow]) { call in
            let display = try call.display()
            let end = call.workspaces.strip(on: display)!.tabs.count + 1
            let position = try call.whole("position")
            let spot = position != nil || call.has("group") ? try call.spot(at: position ?? end, on: display) : nil
            return try onWindow(call, "Sent") { .dropWindow($0, .newTab(display, at: spot)) }
        },
        command("window float", "Float a window above the layout.", [window], actions: [.floatWindow]) { try onWindow($0, "Floated") { .floatWindow($0, true) } },
        command("window tile", "Put a window in the layout.", [window, .option("slot", .number, "Which place, counted from 1.")],
                actions: [.floatWindow, .dropWindow]) { call in
            let slot = try call.whole("slot")
            return try onWindow(call, "Tiled") { window in
                slot.map { .dropWindow(window, .dock(call.workspaces.windows[window]!, slot: $0 - 1)) } ?? .floatWindow(window, false)
            }
        },
        command("window frame", "Set a floating window's position and size, in points from the tab area's top left corner or in percent.", [
            .argument("window", .window, "A window: its id, its app if that has one window, or current."),
            .option("x", .length, "Its left edge, such as 100 or 25%."), .option("y", .length, "Its top edge, below the strip."),
            .option("width", .length, "Its width."), .option("height", .length, "Its height."),
            .option("at", .choice(Call.spots.map(\.name)), Call.spots.map(\.name).joined(separator: ", ") + "."),
        ], actions: [.placeWindow]) { call in
            let window = try call.window()
            if call.text("window") == "current", call.workspaces.windows[window].map(call.workspaces.isOther) == true {
                throw ControlError.refused("The current window is in Other. Use its id if you want to place it.")
            }
            return try onWindow(call, "Placed") { .placeWindow($0, try call.frame(of: $0)) }
        },
        command("window maximize", "Fill the tab with a window.", [window], actions: [.maximizeWindow]) { try onWindow($0, "Maximized") { .maximizeWindow($0, true) } },
        command("window unmaximize", "Put a maximized window back.", [window], actions: [.maximizeWindow]) { try onWindow($0, "Put back") { .maximizeWindow($0, false) } },
        command("window fill", "Fill the screen with a window and hide the strip, without macOS full screen.", [window], actions: [.fillScreen]) {
            try onWindow($0, "Filled the screen with") { .fillScreen($0, true) }
        },
        command("window unfill", "Put a window that fills the screen back.", [window], actions: [.fillScreen]) {
            try onWindow($0, "Put back") { .fillScreen($0, false) }
        },
        command("window always-float", "Make a rule that floats this window.", [window, .argument("value", .switchedOn, "on or off.")],
                actions: [.alwaysFloatWindow]) { call in
            try onWindow(call, "Changed the rule of") { .alwaysFloatWindow($0, call.isOn("value")) }
        },
    ]

    private static let layoutCommands: [Command] = [
        command("layout get", "Show a tab's layout.", [tab], place: .appOrSaved, columns: layoutColumns) { Answer(result: $0.json(layoutOf: try $0.tab()), message: "") },
        command("layout set", "Set a tab's layout.", [tab, .argument("layout", .choice(layouts), layouts.joined(separator: ", ") + ".")], actions: [.setLayout]) { call in
            try onLayout(call) { .setLayout($0, LayoutKind(word: call.text("layout")!)!) }
        },
        command("layout edit", "Open the layout editor for a tab.", [tab], actions: [.openLayoutEditor]) { call in
            let tab = try call.normalTab()
            try call.act(.openLayoutEditor(tab), asksForFocus: true)
            return Answer(result: .null, message: "Opened the layout editor for tab \(call.label(tab)).")
        },
        command("layout close-editor", "Close the layout editor.", actions: [.closeLayoutEditor]) { call in
            try call.act(.closeLayoutEditor)
            return Answer(result: .null, message: "Closed the layout editor.")
        },
        command("layout undo", "Undo the last change made in the open layout editor.", actions: [.undoLayoutEdit]) { call in
            try call.act(.undoLayoutEdit)
            return Answer(result: .null, message: "Undid the last change in the layout editor.")
        },
        command("layout next", "Switch a tab to the next layout.", [tab], actions: [.setLayout]) { call in
            try onLayout(call) { .setLayout($0, call.workspaces.layout(of: $0).kind.next) }
        },
        command("layout even", "Even out a tab's sizes.", [tab], actions: [.evenOut]) { try onLayout($0) { .evenOut($0) } },
        command("layout gap", "Set the gap around a tab's windows.", [tab, .argument("points", .number, "0 to \(Int(Config.gaps.upperBound)) points.")], actions: [.setGap]) { call in
            try onLayout(call) { .setGap($0, call.numbers("points")[0]) }
        },
        command("layout widths", "Set the column widths, for example 50 25 25. Give one for each column, also when some areas are empty.", [
            .argument("widths", .number, "One number per column. Only their proportions matter.", repeats: true), .option("tab", .tab, "The tab. Current if left out."),
        ], actions: [.setColumns]) { call in try onLayout(call) { .setColumns($0, call.numbers("widths")) } },
        command("layout heights", "Set the row heights in one column, for example 60 40. Give one for each row now, or for each row of the full layout.", [
            .argument("heights", .number, "One number per row. Only their proportions matter.", repeats: true),
            .option("column", .number, "The column, counted from 1.", isRequired: true), .option("tab", .tab, "The tab. Current if left out."),
        ], actions: [.setRows]) { call in
            let column = try call.whole("column")! - 1
            return try onLayout(call) { .setRows($0, column: column, call.numbers("heights")) }
        },
        command("layout order", "Tile windows in this order, and bring them to the tab if needed.", [
            .argument("windows", .window, "Window ids, first place first. Join ids with + to stack them in one place, such as 12 34+56. Write empty to leave an area of a layout empty, such as empty 12.", repeats: true), .option("tab", .tab, "The tab. Current if left out."),
        ], actions: [.orderWindows]) { call in
            let places = try call.arguments["windows"]!.map { word -> [WindowID] in
                if word == "empty" { return [] }
                let ids = word.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
                return try (ids.allSatisfy { WindowID($0) != nil } ? ids : [word]).map { try Call(host: call.host, arguments: ["window": [$0]]).window() }
            }
            return try onLayout(call) { .orderWindows($0, places) }
        },
        command("layout apply", "Arrange several tabs and windows in one step from JSON, or change nothing. docs/command-line.md shows an example.", [
            .argument("arrangement", .document, "A file, or - for standard input."), .flag("dry-run", "Only check it."),
        ], actions: ApplyLayout.tool.actions) { call in
            guard let input = try? JSONDecoder().decode(JSONValue.self, from: Data(call.text("arrangement")!.utf8)), input.fields != nil else { throw ControlError.usage("The arrangement is not a JSON object.") }
            try Schema.check(input, against: ApplyLayout.tool.input)
            let draft = DraftHost(call.host)
            let message = try ApplyLayout.tool.run(ToolRun(input: input, draft: draft))
            if call.has("dry-run") || input["dry_run"]?.bool == true { return Answer(result: Call(host: draft, arguments: [:]).tabs, message: "This would work. Nothing was changed. \(message)") }
            do { _ = try draft.finish() } catch let error as ActionError { throw ControlError.refused(error.message) }
            return Answer(result: call.tabs, message: message)
        },
        command("layout new-windows", "Choose what happens to new windows in a tab.", [tab, .argument("value", .choice(["tile", "float"]), "tile or float.")],
                actions: [.tileNewWindows]) { call in
            try onLayout(call) { .tileNewWindows($0, call.text("value") == "tile") }
        },
        command("layout apply-defaults", "Use the new-tab layout and gap for every tab.", actions: [.applyDefaults]) { call in
            try call.act(.applyDefaults)
            return Answer(result: call.tabs, message: "Changed every tab.")
        },
    ]

    private static let ruleColumns = ["appName", "kind", "number", "titleContains", "tabName", "areaName", "alwaysFloats", "switches", "opensAfterRestart", "pages"]
    private static let number = Parameter.option("number", .number, "Only the rule for this window number.")
    private static let title = Parameter.option("title", .text, "Only the rule for this title text.")
    private static let areaHelp = "An area of the tab's layout: its name, such as left, right or top-left, its number, or any."
    private static let area = Parameter.option("area", .area, areaHelp)

    private static func onWindowRule(_ call: Call, _ app: String, in tab: TabID, _ action: Action) throws -> Answer {
        let area = try call.area(in: tab)
        let old = call.workspaces.slots(for: app).map(\.number)
        try call.act(action)
        let slots = call.workspaces.slots(for: app)
        var number: Int?
        switch action {
        case .assignWindow(let window, _, _): number = slots.first { $0.window == window }?.number
        case .moveRule(.window(_, let moved), _): number = moved
        default: number = slots.map(\.number).first { !old.contains($0) }
        }
        guard let number else { throw ControlError.refused("The rule could not be made.") }
        if call.has("area") { try call.act(.setRuleArea(.window(app, number: number), area)) }
        return Answer(result: call.rules, message: "\(call.host.appName(app)), window \(number), opens in tab \(call.label(tab))\(area.map { ", in area \($0)" } ?? "").")
    }

    private static func onTitleRule(_ call: Call, _ rule: AppRule, in tab: TabID, _ action: Action, _ message: String) throws -> Answer {
        let area = try call.area(in: tab)
        try call.act(action)
        if call.has("area") { try call.act(.setRuleArea(rule, area)) }
        return Answer(result: call.rules, message: message + (area.map { ", in area \($0)" } ?? "") + ".")
    }

    private static let apps: [Command] = [
        command("app list", "List the rules that decide where apps open.", place: .appOrSaved, columns: ruleColumns) { Answer(result: $0.rules, message: "") },
        command("app assign", "Open all of an app's windows in a tab. With --number, only the first, second or later window it opens. With --title, move that rule.", [
            app, tab, .option("number", .number, "Which window, counted in the order they open."), title, area,
        ], actions: [.assignApp, .moveRule, .addWindowRule, .setRuleArea]) { call in
            let tab = try call.normalTab()
            let rule = try call.rule()
            if case .window(let app, let number) = rule {
                let isKnown = call.workspaces.slots(for: app).contains { $0.number == number }
                return try onWindowRule(call, app, in: tab, isKnown ? .moveRule(rule, to: tab) : .addWindowRule(app, to: tab, number: number))
            }
            if case .all(let app) = rule {
                if call.has("area") { throw ControlError.usage("--area needs --number or --title, because each window has its own area.") }
                return try onRules(call, .assignApp(app, to: tab), "\(call.host.appName(app)) opens in tab \(call.label(tab)).")
            }
            return try onTitleRule(call, rule, in: tab, .moveRule(rule, to: tab), "Moved the rule to tab \(call.label(tab))")
        },
        command("app assign-window", "Open one window of an app in a tab.", [
            app, tab, .option("window", .window, "Which open window. Without it, the next one without a rule."),
            .option("number", .number, "The number it gets, counted in the order the app opens windows. Without it, the lowest free one. Needs --window."), area,
        ], actions: [.assignWindow, .addWindowRule, .setRuleArea]) { call in
            let (app, tab) = (try call.app(), try call.normalTab())
            let number = try call.whole("number")
            if number != nil && !call.has("window") { throw ControlError.usage("--number needs --window. To give a number to a window that is not open yet, use app assign.") }
            guard call.has("window") else { return try onWindowRule(call, app, in: tab, .addWindowRule(app, to: tab)) }
            let window = try call.window()
            guard call.desk.records[window]?.info.bundleID == app else { throw ControlError.refused("Window \(window) does not belong to \(call.host.appName(app)).") }
            return try onWindowRule(call, app, in: tab, .assignWindow(window, to: tab, number: number))
        },
        command("app area", "Choose the area where one window of an app, or windows with a title, open in their tab.", [
            app, .argument("area", .area, areaHelp), .option("number", .number, "Which window, counted in the order they open."), title,
        ], actions: [.setRuleArea]) { call in
            let rule = try call.rule()
            if case .all = rule { throw ControlError.usage("app area needs --number or --title.") }
            guard let tab = call.workspaces.rules.first(where: { $0.rule == rule })?.tab else { throw ControlError.notFound("There is no such rule. Make it with app assign.") }
            let area = try call.area(in: tab)
            return try onRules(call, .setRuleArea(rule, area), area.map { "It opens in area \($0) of tab \(call.label(tab))." } ?? "It opens wherever there is room in tab \(call.label(tab)).")
        },
        command("app title-rule", "Open an app's windows in a tab when their title contains some text.", [
            app, .argument("text", .text, "Text in the title. Upper and lower case do not matter."), tab, area,
        ], actions: [.addTitleRule, .setRuleArea]) { call in
            let tab = try call.normalTab()
            let (app, text) = (try call.app(), call.text("text")!.trimmingCharacters(in: .whitespacesAndNewlines))
            return try onTitleRule(call, .title(app, contains: text), in: tab, .addTitleRule(app, contains: text, to: tab), "Matching windows open in tab \(call.label(tab))")
        },
        command("app unassign", "Remove an app's rule for all windows, or one rule with --number or --title.", [app, number, title],
                actions: [.unassignApp, .removeRule]) { call in
            let rule = try call.rule()
            if case .all(let app) = rule, call.workspaces.appRules[app] != nil, call.workspaces.floats(rule) {
                return try onRules(call, .unassignApp(app), "\(call.host.appName(app)) has no tab now. It still always floats.")
            }
            return try onRules(call, .removeRule(rule), "Removed the rule.")
        },
        command("app always-float", "Always float an app's windows.", [app, .argument("value", .switchedOn, "on or off."), number, title], actions: [.floatRule]) { call in
            try onRules(call, .floatRule(try call.rule(), call.isOn("value")), "Changed the rule.")
        },
        command("app switch", "Switch to an app's tab when it opens. Off makes it stay put.", [app, .argument("value", .switchedOn, "on or off.")], actions: [.switchToApp]) { call in
            try onRules(call, .switchToApp(try call.app(), call.isOn("value")), "Changed the rule.")
        },
        command("app open-after-restart", "Offer to open an app in its tab after the Mac restarts. The app needs a tab first.", [app, .argument("value", .switchedOn, "on or off.")],
                actions: [.openAfterRestart]) { call in
            let app = try call.app()
            try call.act(.openAfterRestart(app, call.isOn("value")))
            return Answer(result: call.rules, message: "\(call.host.appName(app)) \(call.isOn("value") ? "opens" : "does not open") after a restart.")
        },
        command("app pages", "Choose the web pages that one numbered window of Google Chrome opens with after a restart. They replace those chosen before.", [
            app, .argument("number", .number, "Which window, counted in the order they open. It needs a tab first."),
            .argument("page", .text, "Web addresses, up to 20.", isRequired: false, repeats: true), .flag("clear", "Open an empty window again."),
        ], actions: [.setPages]) { call in
            let (app, number, pages) = (try call.app(), try call.whole("number")!, call.arguments["page"] ?? [])
            guard call.has("clear") != call.has("page") else { throw ControlError.usage("Give the web addresses, or --clear.") }
            return try onRules(call, .setPages(app, number: number, pages),
                               pages.isEmpty ? "\(call.host.appName(app)), window \(number), opens without pages." : "\(call.host.appName(app)), window \(number), opens with \(pages.count == 1 ? "1 web page" : "\(pages.count) web pages") after a restart.")
        },
        command("app open-chosen", "Open the apps that are set to open after a restart, each in its tab, with a new window for each numbered window that does not come back. Apps that are open already stay as they are.", actions: [.openChosenApps]) { call in
            try call.act(.openChosenApps())
            return Answer(result: .null, message: "Opening the apps you chose.")
        },
        command("app open", "Open an app in the current tab, as the picker in an empty tab does.", [app], actions: [.openApp]) { call in
            let app = try call.app()
            try call.act(.openApp(app), asksForFocus: true)
            return Answer(result: .null, message: "Opening \(call.host.appName(app)).")
        },
        command("app installed", "List the apps on this Mac that can be opened or assigned.", [.argument("search", .text, "Only apps whose name contains this.", isRequired: false)],
                columns: ["name", "app"]) { call in
            let wanted = call.text("search") ?? ""
            let found = call.host.installedApps().filter { wanted.isEmpty || $0.name.localizedCaseInsensitiveContains(wanted) }
            return Answer(result: .array(found.map { ["name": .string($0.name), "app": .string($0.bundleID)] }), message: "")
        },
    ]

    static let mostIcons = 50

    private static let icons: [Command] = [
        command("icon search", "Find an icon for a tab or a group. Shows at most \(mostIcons).", [.argument("text", .text, "What it shows, such as music.")]) { call in
            let found = call.host.icons(matching: call.text("text")!).prefix(mostIcons)
            return Answer(result: .array(found.map(JSONValue.string)), message: found.isEmpty ? "None." : found.joined(separator: "\n"))
        },
    ]

    private static func desktopCommand(_ name: String, _ summary: String, _ value: @escaping (Bool) -> Bool) -> Command {
        command("desktop \(name)", summary, [.argument("display", .display, "A display: its number, name or id. Current if left out.", isRequired: false)],
                actions: [.showDesktop]) { call in
            let display = try call.display()
            let shows = value(call.workspaces.desktops.contains(display))
            try call.act(.showDesktop(display, shows))
            return Answer(result: call.displays, message: shows ? "Showing the desktop." : "Showing the tab again.")
        }
    }

    private static let desktop: [Command] = [
        desktopCommand("show", "Show the desktop.") { _ in true }, desktopCommand("hide", "Go back to the tab.") { _ in false },
        desktopCommand("toggle", "Show the desktop, or go back to the tab.") { !$0 },
    ]

    private static let settingName: Parameter = {
        var name = Parameter.argument("name", .choice(Call.settingNames), "The setting.")
        name.retiredChoices = Array(Call.retiredSettings.keys)
        return name
    }()

    private static let settings: [Command] = [
        command("settings list", "List every setting.", place: .appOrSaved, columns: ["name", "value", "choices"]) { Answer(result: $0.settings, message: "") },
        command("settings get", "Show one setting.", [settingName], place: .appOrSaved) { call in
            let name = call.text("name")!
            let value = Call.retiredSettings[name]?.value ?? call.setting(name).value
            return Answer(result: .string(value), message: value)
        },
        command("settings set", "Change a setting.", [settingName, .argument("value", .text, "The new value.")], actions: [.change, .openAtLogin]) { call in
            let name = call.text("name")!
            if let retired = Call.retiredSettings[name] { return Answer(result: .string(retired.value), message: retired.note) }
            try call.act(try call.change(setting: name, to: call.text("value")!))
            let value = call.setting(name).value
            return Answer(result: .string(value), message: "\(name) is \(value).")
        },
        command("settings open", "Open the Settings window.", [
            .argument("section", .choice(SettingsSection.allCases.map(\.rawValue)), "Which section: \(SettingsSection.allCases.map(\.rawValue).joined(separator: ", ")).", isRequired: false),
        ], actions: [.openSettings]) { call in
            let section = call.text("section").flatMap(SettingsSection.init)
            try call.act(.openSettings(section), asksForFocus: true)
            return Answer(result: .null, message: "Opened Settings\(section.map { " > \($0.title)" } ?? "").")
        },
        command("settings close", "Close the Settings window.", actions: [.closeSettings]) { call in
            try call.act(.closeSettings)
            return Answer(result: .null, message: "Closed Settings.")
        },
    ]

    private static func shortcutAction(_ call: Call) throws -> ShortcutAction {
        guard let action = ShortcutAction(id: call.text("action")!) else {
            throw ControlError.notFound("There is no shortcut action “\(call.text("action")!)”. “tabtop shortcuts list” shows them.")
        }
        return action
    }

    private static let actionName = Parameter.argument("action", .choice(ShortcutAction.allCases.map(\.id)), "The action, as “tabtop shortcuts list” shows it.")

    private static let shortcuts: [Command] = [
        command("shortcuts list", "List every shortcut.", place: .appOrSaved, columns: ["action", "keys", "title"]) { Answer(result: $0.shortcuts, message: "") },
        command("shortcuts set", "Change a shortcut.", [actionName, .argument("keys", .text, "Keys such as ctrl+cmd+t.")], actions: [.setShortcut]) { call in
            let action = try shortcutAction(call)
            guard let shortcut = Shortcut(text: call.text("keys")!) else { throw ControlError.usage("“\(call.text("keys")!)” is not a shortcut. Write it like ctrl+cmd+t.") }
            if let problem = call.host.problem(with: shortcut) { throw ControlError.refused(problem.explained(shortcut)) }
            try call.act(.setShortcut(action, shortcut))
            return Answer(result: call.shortcuts, message: "“\(action.title)” is \(shortcut.text).")
        },
        command("shortcuts clear", "Remove a shortcut.", [actionName], actions: [.clearShortcut]) { call in
            let action = try shortcutAction(call)
            try call.act(.clearShortcut(action))
            return Answer(result: call.shortcuts, message: "“\(action.title)” has no shortcut.")
        },
        command("shortcuts reset", "Put every shortcut back to its default.", actions: [.resetShortcuts]) { call in
            try call.act(.resetShortcuts)
            return Answer(result: call.shortcuts, message: "Every shortcut is back to its default.")
        },
    ]

    private static let config: [Command] = [
        command("config export", "Print tabs, groups, rules and settings as JSON. Add “> file” to save it.", place: .appOrSaved) { call in
            let text = try call.desk.config.encoded()
            return Answer(result: try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)), message: text)
        },
        command("config import", "Replace tabs, groups, rules and settings with a config. It is checked first, and a bad one changes nothing.", [
            .argument("config", .document, "A file that “config export” made, or - for standard input."), .flag("dry-run", "Only check it and show what would change."),
        ], actions: [.applyConfig]) { call in
            let file = try SetupFile(call.text("config")!, for: call.host)
            if call.has("dry-run") { return Answer(result: file.summary.json, message: file.summary.text + "\nNothing was changed.") }
            try call.act(.applyConfig(file.config))
            return Answer(result: call.tabs, message: "Imported the setup. The one you had is in Backups in Tabtop's folder. “tabtop config undo-import” goes back to it.\n" + file.summary.text)
        },
        command("config undo-import", "Go back to the setup from before the last import. Works until Tabtop restarts.", [
            .flag("force", "Undo even if that also loses changes made since."),
        ], actions: [.undoImport]) { call in
            try call.act(.undoImport(force: call.has("force")))
            return Answer(result: call.tabs, message: "Undid the import.")
        },
    ]

    private static let ai: [Command] = [
        here("ai setup", "Print how to connect an AI app. It changes nothing.", [
            .argument("app", .choice(AIApp.allCases.map(\.rawValue)), AIApp.allCases.map(\.rawValue).joined(separator: ", ") + ".", isRequired: false),
        ]),
        command("ai connections", "List when each AI app last connected.", columns: ["app", "lastConnected", "calledItself", "problem"]) { call in
            Answer(result: call.host.aiConnections.json(command: call.host.command), message: "")
        },
        command("ai changes", "List the last changes AI apps made, newest first.", columns: ["steps", "app", "change", "minutesAgo"]) { call in
            Answer(result: call.host.aiChanges.json, message: "")
        },
        command("ai undo", "Undo the last changes AI apps made.", [
            .option("steps", .number, "How many changes. 1 if left out."), .flag("force", "Undo even if that also loses changes you made since."),
        ], actions: [.undoAI]) { call in
            let undone = try call.whole("steps") ?? 1
            try call.act(.undoAI(steps: undone, force: call.has("force")))
            return Answer(result: call.host.aiChanges.json, message: undone == 1 ? "Undid the last change." : "Undid the last \(undone) changes.")
        },
    ]

    private static let update: [Command] = [
        command("update status", "Show whether a newer Tabtop is known. It does not go online.", columns: ["status", "version", "newVersion", "message"]) { call in
            Answer(result: call.host.updateStatus.json(current: call.host.version), message: "")
        },
        command("update check", "Ask GitHub for the latest version. “tabtop update status” shows the answer.", actions: [.checkForUpdates]) { call in
            try call.act(.checkForUpdates)
            return Answer(result: call.host.updateStatus.json(current: call.host.version), message: "Asking GitHub. “tabtop update status” shows the answer.")
        },
        command("update install", "Install the version that “update check” found. Tabtop puts every window back and restarts.", actions: [.installUpdate]) { call in
            try call.act(.installUpdate)
            return Answer(result: call.host.updateStatus.json(current: call.host.version), message: "Downloading the update. Tabtop restarts when it is ready. “tabtop update status” shows any problem.")
        },
    ]

    private static let general: [Command] = [
        here("mcp", "Answer an AI app over MCP. The AI app starts this itself."),
        command("status", "Show whether Tabtop runs, and what it manages.", columns: ["version", "commit", "currentTab", "tabs", "windows", "opensAtLogin", "author", "license", "problems"]) { call in
            Answer(result: .object([
                "isRunning": true, "version": .string(call.host.version), "commit": .string(call.host.commit), "displays": call.displays,
                "tabs": JSONValue(call.workspaces.strips.map(\.tabs.count).reduce(0, +)), "windows": JSONValue(call.desk.records.count),
                "currentTab": .string(call.name(of: call.workspaces.focusedStrip?.activeID ?? UUID())), "opensAtLogin": .string(call.host.opensAtLogin), "author": .string(About.author), "license": .string(About.license),
                "problems": .array(call.host.problems.map(JSONValue.string)),
            ]), message: "")
        },
        command("open-link", "Open a macOS settings pane or a help page that Tabtop links to.", [
            .argument("link", .choice(AppLink.allCases.map(\.rawValue)), AppLink.allCases.map(\.rawValue).joined(separator: ", ") + "."),
        ], actions: [.openLink], columns: []) { call in
            let link = AppLink(rawValue: call.text("link")!)!
            try call.act(.openLink(link), asksForFocus: true)
            return Answer(result: .string(link.address), message: "Opened \(link.title).")
        },
        command("quit", "Quit Tabtop and put every window back.", actions: [.quit]) { call in
            try call.act(.quit)
            return Answer(result: .null, message: "Tabtop is quitting and putting your windows back.")
        },
        command("watch", "Print one line of JSON after every change, until you press Ctrl-C.") { Answer(result: $0.state, message: "") },
        here("doctor", "Check permission, displays and conflicts. Moves nothing.", printsJSON: true),
        here("list", "Count the windows Tabtop can manage, per app. Needs Accessibility permission. Moves nothing.", printsJSON: true),
        here("restore", "Bring windows back after a crash."),
        here("bench", "Time tab switches with your open windows, then put every window back. Quit Tabtop first.", [.option("rounds", .number, "1 to 1000. 20 if left out.")]),
        here("parktest", "Park every window in three places, report what still shows, then put every window back. Quit Tabtop first."),
        here("install-cli", "Make a link to this command in a folder on your PATH. It never replaces a file.", [.option("folder", .file, "Which folder to use.")], actions: [.installCommand]),
        here("completions", "Print a completion script.", [.argument("shell", .choice(["zsh"]), "zsh.")]),
        here("reference", "Print this command reference as Markdown."),
    ]
}

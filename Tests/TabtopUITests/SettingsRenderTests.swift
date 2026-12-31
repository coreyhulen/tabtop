// SPDX-License-Identifier: MIT

import AppKit
import SwiftUI
@testable import TabtopControl
@testable import TileCore
import XCTest
@testable import TabtopUI

final class SettingsTests: XCTestCase {
    private final class Box { var desk: Desk; init(_ desk: Desk) { self.desk = desk } }
    private final class FakeLogin { var isOn = false; var calls: [Bool] = [] }

    private func model(_ box: Box, login: FakeLogin = FakeLogin(), accepts: @escaping (Shortcut) -> Bool = { _ in true },
                       taken: Set<Shortcut> = []) -> SettingsModel {
        var model: SettingsModel!
        func state() -> SettingsState {
            let apps = ["com.google.Chrome": "Google Chrome", "vm": "Parallels Desktop", "iterm": "iTerm2"]
            let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Notes.app")
            return SettingsState(settings: box.desk.workspaces.settings, rules: box.desk.workspaces.rules,
                                 displays: Self.trees(box.desk.workspaces),
                                 looks: apps.mapValues { AppLook(name: $0, icon: icon) })
        }
        model = SettingsModel(state: state(),
                              loginStatus: { login.isOn ? .on : .off }, commandStatus: { .missing },
                              hasAccess: true, accepts: accepts, taken: { taken }) { action in
            if case .openAtLogin(let value) = action {
                login.calls.append(value)
                login.isOn = value
                return ActionResult()
            }
            defer { model?.state = state() }
            return try box.desk.perform(action)
        }
        return model
    }

    private func box() -> Box {
        let area = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let box = Box(Desk(displays: [DisplayArea(id: "A", bounds: area, usable: area).reservingStrip()]))
        let work = box.desk.workspaces.strips[0].tabs[0].id
        box.desk.workspaces.rename(work, to: "Work")
        let vm = box.desk.workspaces.addTab()!
        box.desk.workspaces.rename(vm, to: "Parallels")
        box.desk.assignApp("com.google.Chrome", to: work)
        box.desk.addWindowRule("iterm", to: work)
        box.desk.addWindowRule("iterm", to: vm)
        try! box.desk.perform(.setRuleArea(.window("iterm", number: 2), 4))
        box.desk.workspaces.addTitleRule(bundleID: "vm", contains: "Control Center", tab: vm)
        box.desk.setFloats(.title("vm", contains: "Control Center"), true)
        return box
    }

    private func crowdedModel(rules: Int = 14, command: @autoclosure @escaping () -> CommandLink.Status = .missing, perform: @escaping (Action) throws -> ActionResult = { _ in ActionResult() }) -> SettingsModel {
        let area = CGRect(x: 0, y: 0, width: 1512, height: 982)
        var desk = Desk(displays: [DisplayArea(id: "A", bounds: area, usable: area).reservingStrip()])
        while desk.workspaces.strips[0].tabs.count < 9 { desk.workspaces.addTab() }
        let tabs = desk.workspaces.strips[0].tabs.map(\.id)
        let names = ["Visual Studio Code", "Parallels Desktop", "macOS VM", "Slack", "Adobe Creative Cloud Uninstaller Helper"]
        for index in 0..<rules { desk.assignApp("app\(index)", to: tabs[index % 9]) }
        desk.workspaces.addTitleRule(bundleID: "app1", contains: "Control Center of the main machine", tab: tabs[1])
        for (first, name, members) in [(1, "Work", [2, 3]), (6, "A tab group with a long name that goes on and on", [7])] {
            try! desk.perform(.newGroup(tabs[first]))
            let group = desk.workspaces.group(of: tabs[first])!.id
            for member in members { try! desk.perform(.joinGroup(tabs[member], group)) }
            try! desk.perform(.renameGroup(group, name))
        }
        try! desk.perform(.setLayout(tabs[1], .grid))
        try! desk.perform(.floatRule(.all("app13"), true))
        try! desk.perform(.unassignApp("app13"))
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Notes.app")
        let state = SettingsState(
            settings: desk.workspaces.settings, rules: desk.workspaces.rules,
            displays: LayoutTree.all(in: desk.workspaces, displayName: { _ in "Built-in Retina Display" }, look: { tab in
                let index = tabs.firstIndex(of: tab.id)!
                return (index % 3 == 2 ? "Chrome / iTerm2 / Obsidian / Visual Studio Code / Adobe Creative Cloud Uninstaller Helper / Parallels Desktop" : ["Mail", "Planning", "Terminal"][index % 3], icon)
            }),
            looks: Dictionary(uniqueKeysWithValues: (0..<rules).map { ("app\($0)", AppLook(name: names[$0 % 5], icon: icon)) }))
        let model = SettingsModel(state: state, loginStatus: { .needsApproval }, commandStatus: command, hasAccess: false,
                                  accepts: { _ in true }, taken: { [] }, perform: perform)
        model.state.aiChanges = [
            .init(id: 2, date: Date(), client: "Claude Code", summary: "Arranged 6 tabs and 14 windows."),
            .init(id: 1, date: Date(), client: "An AI app with a very long name that goes on", summary: "Renamed tab 12 “\(String(repeating: "Very long name ", count: 12))”."),
        ]
        model.state.command = "/Users/someone/Applications (Work)/Tabtop.app/Contents/Helpers/tabtop"
        model.state.connections = [.codex: .connected(name: "Codex (codex-mcp-client) with a long name", date: Date(), hasMoved: true)]
        model.state.canUndoImport = true
        model.state.update = .available("0.4")
        model.setupProblem = "Nothing was changed. This file is from a newer Tabtop: it has version 2, and this Tabtop reads version 1."
        model.undoProblem = "Something else changed since then, so undoing would lose that too. Nothing was undone."
        model.shortcutProblem = "⌃⌘T is already used for “New tab”. Clear that one first."
        return model
    }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }

    private func problems(in view: NSView, of root: NSView) -> [String] {
        guard !view.isHidden else { return [] }
        let frame = view.convert(view.bounds, to: root)
        var found: [String] = []
        if let scroll = view as? NSScrollView, let document = scroll.documentView, document.frame.width > scroll.contentView.bounds.width + 1 {
            found.append("scrolls sideways: \(type(of: document)) \(document.frame.width) in \(scroll.contentView.bounds.width)")
        }
        if view is NSControl, !(view is NSScroller), !(view is NSTableView), frame.width > 0 {
            if frame.minX < -1 || frame.maxX > root.bounds.maxX + 1 { found.append("cut off: \(type(of: view)) \(frame)") }
            let isBelow = frame.minY < -1 || frame.maxY > root.bounds.maxY + 1
            if isBelow, view.enclosingScrollView == nil { found.append("cannot be reached: \(type(of: view)) \(frame)") }
        }
        return found + view.subviews.flatMap { problems(in: $0, of: root) }
    }

    func testAreaChoicesFollowTheLayout() {
        XCTAssertEqual(LayoutKind.even.areaChoices(keeping: nil).map(\.title), ["Left", "Second", "Third", "Right"])
        XCTAssertEqual(LayoutKind.halves.areaChoices(keeping: 4).map(\.area), [1, 2])
        XCTAssertEqual(LayoutKind.halves.shownArea(4), 2)
        XCTAssertEqual(LayoutKind.free.areaChoices(keeping: 4).map(\.title), ["Area 4"])
    }

    private static func trees(_ workspaces: Workspaces) -> [LayoutTree] {
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Notes.app")
        return LayoutTree.all(in: workspaces, displayName: { "Display \($0)" }, look: { ($0.name, icon) })
    }

    func testTheTreeKeepsGroupsWithTheirTabsInTheOrderOfTheStrip() throws {
        let area = CGRect(x: 0, y: 0, width: 1512, height: 982)
        var desk = Desk(displays: ["A", "B"].enumerated().map { DisplayArea(id: $1, bounds: area.offsetBy(dx: CGFloat($0) * 1512, dy: 0), usable: area.offsetBy(dx: CGFloat($0) * 1512, dy: 0)).reservingStrip() })
        while desk.workspaces.strips[0].tabs.count < 4 { desk.workspaces.addTab(on: "A", selecting: false) }
        let tabs = desk.workspaces.strips[0].tabs.map(\.id)
        try desk.perform(.newGroup(tabs[1]))
        let group = try XCTUnwrap(desk.workspaces.group(of: tabs[1]))
        try desk.perform(.joinGroup(tabs[2], group.id))
        try desk.perform(.renameGroup(group.id, "Work"))
        try desk.perform(.setLayout(tabs[2], .grid))
        let trees = Self.trees(desk.workspaces)
        XCTAssertEqual(trees.map(\.name), ["Display A", "Display B"])
        XCTAssertEqual(trees[0].entries.map(\.id), [tabs[0], group.id, tabs[3]])
        guard case .group(let shown) = trees[0].entries[1] else { return XCTFail("The second entry is not a group") }
        XCTAssertEqual(shown.name, "Work")
        XCTAssertEqual(shown.tabs.map(\.id), [tabs[1], tabs[2]])
    }

    func testEveryRuleShowsUnderItsTabOrAsFloatingInAnyTab() throws {
        let box = box()
        try box.desk.perform(.floatRule(.all("com.google.Chrome"), true))
        let model = model(box)
        let tabs = box.desk.workspaces.strips[0].tabs.map(\.id)
        XCTAssertEqual(model.opens(in: tabs[0]), ["Google Chrome", "iTerm2 (window 1)"])
        XCTAssertEqual(model.opens(in: tabs[1]), ["iTerm2 (window 2)", "Parallels Desktop (title contains “Control Center”)"])
        XCTAssertEqual(model.floatingEverywhere, [])
        try box.desk.perform(.unassignApp("com.google.Chrome"))
        let after = self.model(box)
        XCTAssertEqual(after.floatingEverywhere.map(\.rule), [.all("com.google.Chrome")])
        after.act(.removeRule(.all("com.google.Chrome")))
        XCTAssertEqual(after.floatingEverywhere, [])
    }

    func testUndoingAIChangesFromSettings() {
        var asked: [String] = []
        var refuses = true
        let model = crowdedModel { action in
            guard case .undoAI(let steps, let force) = action else { return ActionResult() }
            asked.append("\(steps) \(force)")
            if refuses && !force { throw ControlError.refused("Changed since.") }
            return ActionResult()
        }
        model.undoAIChange(1)
        XCTAssertEqual(model.undoProblem, "Changed since.")
        model.undoAnyway()
        XCTAssertNil(model.undoProblem)
        refuses = false
        model.undoAIChange(2)
        XCTAssertEqual(asked, ["2 false", "2 true", "1 false"])
    }

    func testAISwitches() {
        let box = box()
        let model = model(box)
        XCTAssertTrue(model.state.settings.allowsAI)
        XCTAssertFalse(model.state.settings.sharesTitlesWithAI || model.state.settings.letsAIChangeProtected)
        model.setting(\.sharesTitlesWithAI, SettingChange.sharesTitlesWithAI).wrappedValue = true
        model.setting(\.allowsAI, SettingChange.allowsAI).wrappedValue = false
        XCTAssertTrue(box.desk.workspaces.settings.sharesTitlesWithAI)
        XCTAssertFalse(box.desk.workspaces.settings.allowsAI)
        XCTAssertFalse(box.desk.workspaces.settings.letsAIChangeProtected)
    }

    func testEverySectionFitsTheRealWindow() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../.build/strip-previews").standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982 - 38 - 32)
        let cases: [(name: String, size: NSSize?, area: CGRect, dark: Bool)] = [
            ("smallest", SettingsWindow.smallest, laptop, true), ("laptop", nil, laptop, false),
            ("large", NSSize(width: 4000, height: 3000), laptop, true),
        ]
        for test in cases {
            let settings = SettingsWindow(model: crowdedModel(), sizes: SizeMemory(load: { test.size }, save: { _ in })) {}
            settings.window.appearance = NSAppearance(named: test.dark ? .darkAqua : .aqua)
            settings.place(in: test.area)
            let frame = settings.window.frame
            XCTAssertTrue(test.area.contains(frame), "\(frame)")
            let tabs = try XCTUnwrap(settings.window.contentViewController as? NSTabViewController)
            for (index, item) in tabs.tabViewItems.enumerated() {
                tabs.selectedTabViewItemIndex = index
                settle()
                let view = try XCTUnwrap(item.viewController?.view)
                XCTAssertEqual(settings.window.frame, frame, "\(item.label) changed the window")
                XCTAssertEqual(view.bounds.width, settings.window.contentView!.bounds.width, accuracy: 1)
                XCTAssertGreaterThan(view.subviews.count, 0)
                XCTAssertEqual(problems(in: view, of: view), [], "\(item.label) \(test.name)")
                let whole = settings.window.contentView!.superview!
                let bitmap = try XCTUnwrap(whole.bitmapImageRepForCachingDisplay(in: whole.bounds))
                whole.cacheDisplay(in: whole.bounds, to: bitmap)
                try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                    .write(to: folder.appendingPathComponent("window-\(test.name)-\(index)-\(item.label).png"))
            }
            XCTAssertFalse(settings.window.isVisible)
        }
    }

    func testDrawsATypicalSetup() throws {
        let area = CGRect(x: 0, y: 0, width: 1512, height: 982)
        var desk = Desk(displays: [DisplayArea(id: "A", bounds: area, usable: area).reservingStrip()])
        let setup: [(name: String, app: String, layout: LayoutKind)] = [
            ("Mail", "Mail", .halves), ("Garden", "Notes", .thirds), ("Seeds", "Safari", .grid), ("Trip", "Maps", .even), ("Music", "Music", .free),
        ]
        while desk.workspaces.strips[0].tabs.count < setup.count { desk.workspaces.addTab(on: "A", selecting: false) }
        let tabs = desk.workspaces.strips[0].tabs.map(\.id)
        for (tab, item) in zip(tabs, setup) {
            try desk.perform(.renameTab(tab, item.name))
            try desk.perform(.setLayout(tab, item.layout))
            try desk.perform(.addWindowRule(item.app, to: tab))
        }
        try desk.perform(.assignApp("Calendar", to: tabs[0]))
        try desk.perform(.newGroup(tabs[1]))
        let group = try XCTUnwrap(desk.workspaces.group(of: tabs[1])).id
        try desk.perform(.joinGroup(tabs[2], group))
        try desk.perform(.renameGroup(group, "Spring"))
        try desk.perform(.iconGroup(group, "🌱"))
        func icon(_ app: String) -> NSImage { NSWorkspace.shared.icon(forFile: app == "Safari" ? "/Applications/Safari.app" : "/System/Applications/\(app).app") }
        let looks = Dictionary(uniqueKeysWithValues: (setup.map(\.app) + ["Calendar"]).map { ($0, AppLook(name: $0, icon: icon($0))) })
        let displays = LayoutTree.all(in: desk.workspaces, displayName: { _ in "Display" }, look: { tab in (tab.name, icon(setup[tabs.firstIndex(of: tab.id)!].app)) })
        let model = SettingsModel(state: SettingsState(settings: desk.workspaces.settings, rules: desk.rulesFromLeftToRight, displays: displays, looks: looks),
                                  loginStatus: { .on }, commandStatus: { .missing }, hasAccess: true, accepts: { _ in true }, taken: { [] }) { _ in ActionResult() }
        for dark in [false, true] {
            let settings = SettingsWindow(model: model, sizes: SizeMemory(load: { nil }, save: { _ in })) {}
            settings.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            settings.place(in: area)
            for section in [SettingsSection.general, .layout] {
                settings.select(section)
                settle()
                let view = try XCTUnwrap(settings.window.contentView)
                XCTAssertEqual(problems(in: view, of: view), [])
                try picture(view.superview!, "settings-\(section.rawValue)-\(dark ? "dark" : "light")")
            }
        }
    }

    func testWebPagesAreSavedWhenTheyAreFineAndKeptWithAReasonWhenNot() throws {
        let box = box()
        let model = model(box)
        XCTAssertTrue(model.showsPages)
        XCTAssertEqual(model.windowsWithPages, [])
        try box.desk.perform(.addWindowRule(WebPages.app, to: box.desk.workspaces.strips[0].tabs[0].id, number: 1))
        let after = self.model(box)
        XCTAssertEqual(after.windowsWithPages, [.init(id: 1, tabName: "Work", pages: [])])
        func field() -> Binding<String> { after.pagesText(after.windowsWithPages[0]) }
        after.savePages(1)
        XCTAssertNil(after.pagesProblems[1])
        field().wrappedValue = "example.com   https://b.example/x"
        after.savePages(1)
        XCTAssertEqual(field().wrappedValue, "https://example.com https://b.example/x")
        field().wrappedValue = "ftp://a.example"
        after.saveTypedPages()
        XCTAssertTrue(after.pagesProblems[1]?.contains("not a web address") == true)
        XCTAssertEqual(field().wrappedValue, "ftp://a.example")
        XCTAssertEqual(after.windowsWithPages[0].pages.count, 2)
        field().wrappedValue = " "
        after.savePages(1)
        XCTAssertNil(after.pagesProblems[1])
        XCTAssertEqual(after.windowsWithPages[0].pages, [])
    }

    func testTheWebPagesFit() throws {
        for state in ["none", "empty", "filled", "refused"] {
            let box = box()
            if state != "none" { for (index, tab) in box.desk.workspaces.strips[0].tabs.enumerated() { try box.desk.perform(.addWindowRule(WebPages.app, to: tab.id, number: index + 1)) } }
            if state == "filled" || state == "refused" {
                try box.desk.perform(.setPages(WebPages.app, number: 1, ["mail.example.com", "calendar.example.com/week?view=" + String(repeating: "long", count: 40)]))
                try box.desk.perform(.setPages(WebPages.app, number: 2, ["https://news.example.com"]))
            }
            let model = model(box)
            if state == "refused" {
                model.pagesText(model.windowsWithPages[1]).wrappedValue = "ftp://" + String(repeating: "files.", count: 30)
                model.savePages(2)
            }
            for dark in [false, true] {
                let settings = SettingsWindow(model: model, sizes: SizeMemory(load: { SettingsWindow.smallest }, save: { _ in })) {}
                settings.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                settings.place(in: CGRect(x: 0, y: 0, width: 1512, height: 912))
                settings.select(.layout)
                settle()
                let view = try XCTUnwrap(settings.window.contentView)
                let scroll = try XCTUnwrap(scrollView(in: view))
                let document = try XCTUnwrap(scroll.documentView)
                document.scroll(CGPoint(x: 0, y: max(0, document.frame.height - scroll.contentView.bounds.height)))
                settle()
                XCTAssertEqual(problems(in: view, of: view), [])
                try picture(view.superview!, "pages-\(state)-\(dark ? "dark" : "light")")
            }
        }
    }

    func testEveryAIGuideFitsTheSmallestWindow() throws { try checkEveryAIGuide(SettingsWindow.smallest) }

    func testEveryAIGuideFitsTheUsualWindow() throws { try checkEveryAIGuide(SettingsWindow.size) }

    func testEveryAIGuideFitsALargeWindow() throws { try checkEveryAIGuide(NSSize(width: 1400, height: 850)) }

    private func picture(_ view: NSView, _ name: String) throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../.build/strip-previews").standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: folder.appendingPathComponent(name + ".png"))
    }

    private func checkEveryAIGuide(_ size: NSSize) throws {
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 912)
        for dark in [false, true] {
            let model = crowdedModel()
            let settings = SettingsWindow(model: model, sizes: SizeMemory(load: { size }, save: { _ in })) {}
            settings.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            settings.place(in: laptop)
            settings.select(.ai)
            let tabs = try XCTUnwrap(settings.window.contentViewController as? NSTabViewController)
            XCTAssertEqual(tabs.tabViewItems[tabs.selectedTabViewItemIndex].label, "AI")
            for app in AIApp.allCases {
                model.aiApp = app
                settle()
                let view = try XCTUnwrap(tabs.tabViewItems[tabs.selectedTabViewItemIndex].viewController?.view)
                XCTAssertEqual(problems(in: view, of: view), [], "\(app.name) \(size) dark \(dark)")
                let kind = "\(Int(size.width))-\(dark ? "dark" : "light")"
                try picture(settings.window.contentView!.superview!, "ai-\(app.rawValue)-\(kind)")
                if let scroll = scrollView(in: view), let document = scroll.documentView {
                    for part in 1...3 {
                        document.scroll(CGPoint(x: 0, y: min(CGFloat(part) * scroll.contentView.bounds.height, max(0, document.frame.height - scroll.contentView.bounds.height))))
                        settle()
                        if app == .chatGPT || app == .grokBot { try picture(settings.window.contentView!.superview!, "ai-\(app.rawValue)-\(kind)-\(part)") }
                    }
                    document.scroll(.zero)
                }
            }
        }
    }

    func testTheCommandRowFitsInEveryState() throws {
        let link = "/opt/homebrew/bin/tabtop"
        let states: [(name: String, status: CommandLink.Status, problem: String?)] = [
            ("missing", .missing, nil), ("failed", .missing, "No usual folder on your PATH can be written to, so nothing was made."),
            ("installed", .installed(at: link), nil), ("other-copy", .otherCopy(at: link, app: "/Applications/Tabtop.app"), nil), ("taken", .taken(at: link), nil),
        ]
        for state in states {
            for dark in [false, true] {
                let model = crowdedModel(command: state.status)
                model.commandProblem = state.problem
                model.setupProblem = nil
                model.login = .off
                let settings = SettingsWindow(model: model, sizes: SizeMemory(load: { SettingsWindow.smallest }, save: { _ in })) {}
                settings.window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                settings.window.setContentSize(NSSize(width: SettingsWindow.smallest.width, height: 1000))
                settle()
                let view = try XCTUnwrap((settings.window.contentViewController as? NSTabViewController)?.tabViewItems[0].viewController?.view)
                XCTAssertEqual(problems(in: view, of: view), [], state.name)
                try picture(settings.window.contentView!.superview!, "command-\(state.name)-\(dark ? "dark" : "light")")
            }
        }
    }

    func testInstallingTheCommandShowsThatItIsInstalledOrWhyNot() {
        var status = CommandLink.Status.missing
        var refuses = true
        let model = crowdedModel(command: status) { action in
            XCTAssertEqual(action.kind, .installCommand)
            if refuses { throw ControlError.refused("No folder.") }
            status = .installed(at: "/bin/tabtop")
            return ActionResult()
        }
        model.installCommand()
        XCTAssertEqual(model.commandProblem, "No folder.")
        XCTAssertEqual(model.command, .missing)
        refuses = false
        model.installCommand()
        XCTAssertNil(model.commandProblem)
        XCTAssertEqual(model.command, .installed(at: "/bin/tabtop"))
        status = .missing
        model.refreshStatus()
        XCTAssertEqual(model.command, .missing)
    }

    func testTheImportSummaryFits() throws {
        let long = (1...20).map { "A tab with quite a long name \($0)" }
        let summary = SetupSummary(changes: [.init(what: "Tabs", added: long, changed: long, removed: long), .init(what: "Shortcuts", added: [], changed: ["New tab"], removed: [])],
                                   warnings: ["Not installed on this Mac: \(SetupSummary.listed(long)). Their rules wait until you install them.", "The file turns on access for AI apps. That part is ignored."])
        for dark in [false, true] {
            let view = NSHostingView(rootView: ImportView(waiting: .init(name: String(repeating: "Tabtop Setup ", count: 12) + ".json", config: Desk(displays: []).config, summary: summary), cancel: {}, accept: {})
                .background(Color(nsColor: .windowBackgroundColor)))
            view.frame = CGRect(origin: .zero, size: view.fittingSize)
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: true)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = view
            settle()
            XCTAssertLessThanOrEqual(view.fittingSize.width, SettingsWindow.smallest.width)
            XCTAssertLessThanOrEqual(view.fittingSize.height, SettingsWindow.smallest.height)
            XCTAssertEqual(problems(in: view, of: view), [])
            try picture(view, "import-\(dark ? "dark" : "light")")
        }
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap { self.scrollView(in: $0) }.first
    }

    func testImportingAsksFirstAndExportingWritesTheFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var performed: [Action.Kind] = []
        let model = crowdedModel { performed.append($0.kind); return ActionResult() }
        let host = SavedHost(desk: Desk(displays: []))
        model.setupText = { "{\"version\":1}" }
        model.readSetup = { try SetupFile($0, for: host) }
        let file = folder.appendingPathComponent("setup.json")
        var suggested = ""
        model.panels = SetupPanels(save: { name, done in suggested = name; done(file) }, open: { $0(file) })
        model.exportSetup()
        XCTAssertNotNil(suggested.range(of: "^Tabtop Setup \\d{4}-\\d\\d-\\d\\d\\.json$", options: .regularExpression))
        XCTAssertNil(model.setupProblem)
        model.chooseSetup()
        XCTAssertNotNil(model.importing)
        model.cancelImport()
        XCTAssertEqual(performed, [])
        model.chooseSetup()
        model.finishImport()
        XCTAssertEqual(performed, [.applyConfig])
        try Data("{".utf8).write(to: file)
        model.chooseSetup()
        XCTAssertNil(model.importing)
        XCTAssertTrue(model.setupProblem?.contains("damaged") == true)
        model.undoImport()
        XCTAssertEqual(performed, [.applyConfig, .undoImport])
    }

    func testEveryAppWithATabCanOpenAfterARestart() {
        let box = box()
        let model = model(box)
        XCTAssertEqual(model.appsWithATab.map(\.rule.bundleID), ["com.google.Chrome", "iterm", "vm"])
        model.act(.openAfterRestart("iterm", true))
        XCTAssertEqual(model.appsWithATab.map(\.opensAfterRestart), [false, true, false])
        XCTAssertEqual(box.desk.workspaces.appsToOpenAfterRestart, ["iterm"])
    }

    func testTheFitCheckNoticesContentWiderThanItsWindow() {
        let root = NSView(frame: CGRect(x: 0, y: 0, width: 500, height: 400))
        root.addSubview(NSButton(frame: CGRect(x: 450, y: 10, width: 100, height: 20)))
        root.addSubview(NSButton(frame: CGRect(x: 10, y: 390, width: 100, height: 20)))
        XCTAssertEqual(problems(in: root, of: root).count, 2)
    }

    func testTheWindowStaysInsideTheAreaBelowTheStripAndRemembersItsSize() {
        var saved: NSSize?
        let settings = SettingsWindow(model: crowdedModel(), sizes: SizeMemory(load: { saved }, save: { saved = $0 })) {}
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 912)
        settings.place(in: laptop)
        XCTAssertEqual(settings.window.contentRect(forFrameRect: settings.window.frame).size, SettingsWindow.size)
        settings.window.setContentSize(NSSize(width: 900, height: 700))
        settings.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification))
        settings.place(in: laptop)
        XCTAssertEqual(settings.window.contentRect(forFrameRect: settings.window.frame).size, NSSize(width: 900, height: 700))
        settings.window.setFrameOrigin(CGPoint(x: 1400, y: 500))
        settings.keep(in: laptop)
        XCTAssertTrue(laptop.contains(settings.window.frame))
        XCTAssertEqual(settings.windowWillUseStandardFrame(settings.window, defaultFrame: .zero), laptop)
        let second = CGRect(x: -1280, y: 200, width: 1280, height: 640)
        settings.keep(in: second)
        XCTAssertTrue(second.contains(settings.window.frame))
        settings.place(in: second)
        XCTAssertTrue(second.contains(settings.window.frame))
    }

    func testLongNamesAreShortenedInTheMiddle() {
        XCTAssertEqual("Notes".shortened(to: 10), "Notes")
        XCTAssertEqual("1. Chrome / iTerm2".shortened(to: 11), "1. Ch…Term2")
    }

    func testLoginItemIsOnlyTouchedWhenAsked() {
        let login = FakeLogin()
        let model = model(box(), login: login)
        XCTAssertEqual(login.calls, [])
        XCTAssertEqual(model.login, .off)
        model.setLogin(true)
        XCTAssertEqual(login.calls, [true])
        XCTAssertEqual(model.login, .on)
    }

    func testShortcutsThatCannotBeUsedAreExplainedAndNotSaved() {
        let box = box()
        let free = Shortcut(0, [.control, .command])
        for (model, shortcut, word) in [
            (model(box), Shortcut(0, .command), "typing"), (model(box), Shortcuts()[.newTab]!, "New tab"),
            (model(box, accepts: { _ in false }), free, "did not accept"), (model(box, taken: [free]), free, "macOS already uses"),
        ] {
            model.set(shortcut, for: .closeTab)
            XCTAssertTrue(model.shortcutProblem?.contains(word) ?? false, word)
            XCTAssertTrue(box.desk.workspaces.settings.shortcuts.areStandard)
        }
        let good = model(box)
        good.set(free, for: .closeTab)
        XCTAssertNil(good.shortcutProblem)
        XCTAssertEqual(box.desk.workspaces.settings.shortcuts[.closeTab], free)
        good.restoreShortcuts()
        XCTAssertTrue(box.desk.workspaces.settings.shortcuts.areStandard)
    }
}

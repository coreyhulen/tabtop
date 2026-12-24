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
                                 tabs: box.desk.workspaces.strips[0].tabs.enumerated().map { .init(id: $1.id, name: "\($0 + 1). \($1.name)") },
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
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Notes.app")
        let state = SettingsState(
            settings: desk.workspaces.settings, rules: desk.workspaces.rules,
            tabs: tabs.enumerated().map { .init(id: $1, name: "\($0 + 1). Chrome / iTerm2 / Obsidian / Visual Studio Code (Built-in Retina Display)") },
            looks: Dictionary(uniqueKeysWithValues: (0..<rules).map { ("app\($0)", AppLook(name: names[$0 % 5], icon: icon)) }))
        let model = SettingsModel(state: state, loginStatus: { .needsApproval }, commandStatus: command, hasAccess: false,
                                  accepts: { _ in true }, taken: { [] }, perform: perform)
        model.apps = names.map { InstalledApp(url: URL(fileURLWithPath: "/a"), name: $0 + " Application", bundleID: $0) }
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

    func testARuleForOneWindowTilesFloatsOrTakesAnArea() throws {
        let box = box()
        let model = model(box)
        func row(_ rule: AppRule) throws -> RuleRow { try XCTUnwrap(model.state.rules.first { $0.rule == rule }) }
        let first = AppRule.window("iterm", number: 1)
        XCTAssertEqual(RuleArrangement(try row(first), in: .even), .tile)
        for choice in [RuleArrangement.area(4), .float, .area(1), .tile] {
            model.arrange(try row(first), choice)
            XCTAssertEqual(RuleArrangement(try row(first), in: .even), choice)
        }
        model.arrange(try row(.all("com.google.Chrome")), .float)
        XCTAssertEqual(RuleArrangement(try row(.all("com.google.Chrome")), in: .even), .float)
        XCTAssertEqual(LayoutKind.even.areaChoices(keeping: nil).map(\.title), ["Left", "Second", "Third", "Right"])
        XCTAssertEqual(LayoutKind.halves.areaChoices(keeping: 4).map(\.area), [1, 2])
        XCTAssertEqual(LayoutKind.halves.shownArea(4), 2)
        XCTAssertEqual(LayoutKind.free.areaChoices(keeping: 4).map(\.title), ["Area 4"])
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
                settings.window.setContentSize(NSSize(width: SettingsWindow.smallest.width, height: 800))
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

    func testRulesChangeThroughTheSameCodeAsTheMenus() {
        let box = box()
        let model = model(box)
        let tabs = box.desk.workspaces.strips[0].tabs.map(\.id)
        model.setTab(tabs[1], for: .all("com.google.Chrome"))
        XCTAssertEqual(box.desk.workspaces.appRules["com.google.Chrome"], tabs[1])
        model.setTab(tabs[0], for: .title("vm", contains: "Control Center"))
        XCTAssertEqual(box.desk.workspaces.titleRules[0].tab, tabs[0])
        XCTAssertTrue(box.desk.workspaces.floats(.title("vm", contains: "Control Center")))
        model.add(.window, "iterm", title: "", tab: tabs[0])
        XCTAssertEqual(box.desk.workspaces.slots(for: "iterm").map(\.number), [1, 2, 3])
        XCTAssertFalse(model.state.tabs.contains { box.desk.workspaces.isOther($0.id) })
    }
}

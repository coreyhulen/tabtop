// SPDX-License-Identifier: MIT

import XCTest
@testable import TabtopControl
@testable import TileCore

final class SetupFileTests: AITestCase {
    private func fill() {
        ok("tab", "rename", "1", "Web")
        ok("tab", "new", "Email")
        ok("group", "new", "Email", "--name", "Talk")
        ok("app", "assign", "Mail", "Email")
        ok("app", "title-rule", "Chrome", "Docs", "Web")
        ok("tab", "send", "Web", "2")
        ok("layout", "set", "Email", "grid")
        ok("shortcuts", "clear", "newTab")
        ok("settings", "set", "new-tab-gap", "12")
    }

    private func text() throws -> String { try host.desk.config.encoded() }
    private var windows: Set<WindowID> { Set(host.desk.workspaces.windows.keys) }

    func testAFileWithColorsFromAnOlderVersionLoads() throws {
        fill()
        let file = try text()
        let older = file.replacingOccurrences(of: "\"name\" : \"Talk\"", with: "\"color\" : \"steel\", \"name\" : \"Talk\"")
            .replacingOccurrences(of: "\"name\" : \"Email\"", with: "\"color\" : \"#FF8000\", \"name\" : \"Email\"")
        XCTAssertTrue(older.contains("steel") && older.contains("#FF8000"))
        let before = host.desk.config
        ok("tab", "rename", "Email", "Changed")
        ok("config", "import", older)
        XCTAssertEqual(host.desk.config, before)
    }

    func testOneMacToAnotherWithOtherDisplaysAndApps() throws {
        host.titles = [1: "Secret plan"]
        fill()
        ok("settings", "set", "ai-changes-protected", "on")
        let file = try text()
        XCTAssertFalse(file.contains("Secret") || file.contains("ai-") || file.contains("AI"))
        host = TestHost(displays: [DisplayArea(id: "Laptop", bounds: TestHost.area.bounds, usable: TestHost.area.usable)])
        host.missing = ["com.apple.mail"]
        let homes = host.desk.records.mapValues(\.info.frame)
        let summary = try SetupFile(file, for: host).summary
        XCTAssertEqual(summary.changes.first { $0.what == "Tabs" }?.added.sorted(), ["Email", "New Tab", "Web"].filter { summary.changes[0].added.contains($0) })
        XCTAssertEqual(summary.changes.first { $0.what == "Groups" }?.added, ["Talk"])
        XCTAssertEqual(summary.changes.first { $0.what == "App rules" }?.added.count, 2)
        XCTAssertEqual(summary.changes.first { $0.what == "Shortcuts" }?.removed, ["New tab"])
        XCTAssertEqual(summary.changes.first { $0.what == "Settings" }?.changed, ["Gaps of new tabs"])
        XCTAssertTrue(summary.warnings.contains { $0.contains("Not installed on this Mac: Mail") })
        XCTAssertTrue(summary.warnings.contains { $0.contains("not connected") })
        ok("config", "import", file)
        XCTAssertEqual(windows, [1, 2, 3])
        XCTAssertEqual(host.desk.records.mapValues(\.info.frame).keys, homes.keys)
        XCTAssertTrue(Set(["Web", "Email"]).isSubset(of: host.desk.workspaces.strips.flatMap(\.tabs).map(\.name)))
        XCTAssertFalse(host.desk.workspaces.settings.letsAIChangeProtected)
        XCTAssertEqual(try SetupFile(try text(), for: host).summary.changes, [])
    }

    func testNoWindowIsLostAndUndoBringsEverythingBack() throws {
        let empty = try text()
        fill()
        ok("window", "send", "3", "Email")
        let (before, tabs) = (try text(), host.desk.workspaces.windows)
        let originals = host.desk.journal()
        ok("config", "import", empty)
        XCTAssertEqual(windows, [1, 2, 3])
        XCTAssertEqual(host.desk.journal(), originals)
        let shown = Set(host.desk.workspaces.strips.flatMap(\.tabs).map(\.id))
        XCTAssertTrue(host.desk.workspaces.windows.values.allSatisfy { shown.contains($0) || host.desk.workspaces.isOther($0) })
        ok("config", "undo-import")
        XCTAssertEqual(try text(), before)
        XCTAssertEqual(host.desk.workspaces.windows, tabs)
        XCTAssertEqual(code(run("config", "undo-import")), "refused")
    }

    func testUndoStopsWhenSomethingElseChanged() throws {
        let start = try text()
        fill()
        ok("config", "import", start)
        ok("tab", "new", "Later")
        XCTAssertEqual(code(run("config", "undo-import")), "refused")
        XCTAssertTrue(host.imports.canUndo)
        ok("config", "undo-import", "--force")
        XCTAssertTrue(host.desk.workspaces.strips.flatMap(\.tabs).contains { $0.name == "Email" })
    }

    func testBackupsKeepTheLastFiveAndLeaveOtherFilesAlone() throws {
        let backups = Backups(folder: host.folder)
        let folder = host.folder.appendingPathComponent("Backups")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folder.appendingPathComponent("mine.json"))
        for number in 0..<7 {
            ok("tab", "new", "\(number)")
            try backups.save(host.desk.config, at: Date(timeIntervalSince1970: Double(number) * 100))
        }
        XCTAssertEqual(backups.files.count, 5)
        XCTAssertTrue(try String(contentsOf: backups.files.last!, encoding: .utf8).contains("\"6\""))
        XCTAssertFalse(try String(contentsOf: backups.files.first!, encoding: .utf8).contains("\"3\""))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mine.json").path))
    }

    func testEveryWayToImportMakesABackup() throws {
        let file = try text()
        allow()
        ok("config", "import", file, "--dry-run")
        done("import_setup", ["setup": done("export_setup"), "dry_run": true])
        XCTAssertEqual(Backups(folder: host.folder).files.count, 0)
        ok("config", "import", file)
        XCTAssertEqual(Backups(folder: host.folder).files.count, 1)
        done("import_setup", ["setup": done("export_setup")])
        XCTAssertEqual(Backups(folder: host.folder).files.count, 2)
        done("undo_import")
    }

    func testNothingChangesWhenTheBackupCannotBeSaved() throws {
        fill()
        let before = host.desk.workspaces
        try Data().write(to: host.folder)
        XCTAssertEqual(code(run("config", "import", "{\"version\":1}")), "refused")
        XCTAssertEqual(host.desk.workspaces, before)
    }

    func testAppsThatOpenAfterARestartAreInTheFileAndOlderFilesKeepThem() throws {
        fill()
        let without = try text()
        XCTAssertEqual(code(run("app", "open-after-restart", "Finder", "on")), "refused")
        ok("app", "open-after-restart", "Mail", "on")
        XCTAssertEqual(ok("app", "list").array?.filter { $0["opensAfterRestart"] == true }.compactMap { $0["appName"]?.string }, ["Mail"])
        let with = try text()
        XCTAssertEqual(try SetupFile(without, for: host).summary.changes, [.init(what: "Apps that open after a restart", added: [], changed: [], removed: ["Mail"])])
        ok("config", "import", without)
        XCTAssertEqual(host.desk.workspaces.appsToOpenAfterRestart, [])
        ok("config", "import", with)
        XCTAssertEqual(host.desk.workspaces.appsToOpenAfterRestart, ["com.apple.mail"])
        var older = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(with.utf8)) as? [String: Any])
        older["openAfterRestart"] = nil
        ok("config", "import", String(decoding: try JSONSerialization.data(withJSONObject: older), as: UTF8.self))
        XCTAssertEqual(host.desk.workspaces.appsToOpenAfterRestart, ["com.apple.mail"])
    }

    func testWebPagesAreNotInTheFileAndAnImportKeepsThem() throws {
        fill()
        ok("app", "assign", "Chrome", "1", "--number", "7")
        ok("app", "pages", "Chrome", "7", "example.com/secret")
        let file = try text()
        XCTAssertFalse(file.contains("secret"))
        let elsewhere = file.replacingOccurrences(of: id(1).uuidString, with: UUID().uuidString)
        for text in [file, elsewhere] {
            ok("config", "import", text)
            XCTAssertEqual(host.desk.workspaces.slots(for: "com.google.Chrome").first { $0.number == 7 }?.pages, ["https://example.com/secret"])
        }
    }

    func testFilesThatDoNotFitAreExplained() {
        for (file, words) in [("{\"version\":2,\"future\":1}", "newer Tabtop"), ("hello", "not a Tabtop setup file"), ("{\"version\":1,", "damaged"), ("{\"name\":\"x\"}", "not a Tabtop setup file")] {
            let before = host.desk.workspaces
            let message = run("config", "import", file).error?.message ?? ""
            XCTAssertTrue(message.contains(words), message)
            XCTAssertEqual(host.desk.workspaces, before)
        }
    }

    func testAFileWithATallStripStillImports() throws {
        for height in ["regular", "compact"] {
            ok("config", "import", "{\"version\":1,\"settings\":{\"stripHeight\":\"\(height)\",\"switchToOpenedApps\":false,\"newTabLayout\":\"grid\",\"newTabGap\":4}}")
            XCTAssertEqual(host.desk.workspaces.settings.defaultLayout, .grid)
            XCTAssertEqual(host.desk.workspaces.settings.defaultGap, 4)
            XCTAssertFalse(host.desk.workspaces.settings.switchesToOpenedApps)
        }
        XCTAssertFalse(try host.desk.config.encoded().contains("stripHeight"))
    }

    func testAFileNeverTurnsOnAIAccess() throws {
        ok("settings", "set", "ai-access", "off")
        let file = "{\"version\":1,\"allowsAI\":true,\"settings\":{\"switchToOpenedApps\":true,\"newTabLayout\":\"grid\",\"newTabGap\":0,\"letsAIChangeProtected\":true,\"ai-sees-titles\":\"on\"}}"
        XCTAssertTrue(try SetupFile(file, for: host).summary.warnings.contains { $0.contains("Only you can turn it on") })
        ok("config", "import", file)
        let settings = host.desk.workspaces.settings
        XCTAssertFalse(settings.allowsAI || settings.letsAIChangeProtected || settings.sharesTitlesWithAI)
    }

    func testOnlyQuittingLinksAndInstallingWorkWhileTabtopWaits() {
        host.isWaitingFor = "AeroSpace to quit"
        XCTAssertEqual(run("tab", "new").error?.code, "not_running")
        XCTAssertTrue(use("get_state").error?.message.contains("AeroSpace") == true)
        ok("open-link", "accessibility")
        ok("quit")
        XCTAssertEqual(ControlService(host: host).state, .null)
    }

    func testLayoutApplyIsAllOrNothing() {
        XCTAssertEqual(code(run("layout", "apply", "{\"tabs\":[{\"name\":\"A\"},{\"tab\":9}]}")), "not_found")
        ok("layout", "apply", "{\"tabs\":[{\"name\":\"A\"}]}", "--dry-run")
        XCTAssertEqual(tabNames.count, 1)
        ok("layout", "apply", "{\"tabs\":[{\"name\":\"A\",\"windows\":[3]}]}")
        XCTAssertEqual(tabNames.last, "A")
        XCTAssertTrue(host.aiChanges.all.isEmpty)
    }

    func testLookingThingsUp() {
        XCTAssertTrue(done("look_up", ["what": "installed_apps", "search": "mus"]).text().contains("com.apple.Music"))
        XCTAssertTrue(done("look_up", ["what": "icons", "search": "star"]).text().contains("star.fill"))
        XCTAssertTrue(done("look_up", ["what": "ai_setup", "app": "codex"]).text().contains("codex mcp add tabtop"))
        XCTAssertTrue(done("look_up", ["what": "ai_connections"]).text().contains("waiting"))
        XCTAssertTrue(refusal("look_up", ["what": "icons"]).contains("search"))
    }
}

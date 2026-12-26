// SPDX-License-Identifier: MIT

import XCTest
@testable import TabtopControl
@testable import TileCore

final class ParityTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func text(_ path: String) throws -> String { try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8) }

    private func sources(_ folder: String) throws -> [(name: String, text: String)] {
        try FileManager.default.contentsOfDirectory(atPath: Self.root.appendingPathComponent("Sources/\(folder)").path).filter { $0.hasSuffix(".swift") }.map { ($0, try text("Sources/\(folder)/\($0)")) }
    }

    func testEveryActionHasACommandAToolHelpASchemaAndADocsEntry() throws {
        let docs = try text("docs/commands.md")
        let exceptions = Set(Parity.notForAIApps.map(\.command))
        for kind in Action.Kind.allCases {
            XCTAssertTrue(Commands.all.contains { $0.actions.contains(kind) }, "Add a command for “\(kind)” in Commands.swift.")
            XCTAssertTrue(AITools.all.contains { $0.actions.contains(kind) }, "Add a tool for “\(kind)” in AITools.swift.")
        }
        for command in Commands.all {
            XCTAssertFalse(command.summary.isEmpty, command.name)
            XCTAssertTrue(command.parameters.allSatisfy { !$0.help.isEmpty }, command.name)
            XCTAssertTrue(docs.contains("- `\(command.usage)`: "), "Put “\(command.name)” in docs/commands.md.")
            XCTAssertTrue(AITools.all.contains { $0.commands.contains(command.name) } || exceptions.contains(command.name),
                          "No tool does what “tabtop \(command.name)” does. Add it in AITools.swift. An exception in Parity.swift needs the owner's approval.")
        }
        for tool in AITools.all {
            XCTAssertFalse(tool.title.isEmpty || tool.summary.isEmpty, tool.name)
            XCTAssertEqual(tool.input["type"], "object")
            XCTAssertTrue(docs.contains("- `\(tool.name)`: "), "Put “\(tool.name)” in docs/commands.md.")
            for name in tool.commands { XCTAssertTrue(Commands.all.contains { $0.name == name }, "\(tool.name) lists “\(name)”, which is not a command.") }
        }
    }

    func testEverySettingCanBeChangedByCommandAndTool() {
        let names = SettingChange.Kind.allCases.map(\.word) + ["open-at-login"]
        XCTAssertEqual(Set(Call.settingNames), Set(names))
        let offered = AITools.all.first { $0.name == "change_settings" }!.input["properties"]?["name"]?["enum"]?.array?.compactMap(\.string)
        XCTAssertEqual(Set(offered ?? []), Set(names))
        XCTAssertEqual(names.filter(Parity.isLeftToThePerson).sorted(), ["ai-access", "ai-changes-protected"])
    }

    func testExceptionsAreRealAndHaveReasons() {
        for exception in Parity.notForAIApps {
            XCTAssertGreaterThan(exception.reason.count, 20, exception.command)
            XCTAssertFalse(AITools.all.contains { $0.commands.contains(exception.command) }, "\(exception.command) has a tool now, so it is no exception.")
            let setting = exception.command.hasPrefix("settings set ") ? String(exception.command.dropFirst(13)) : nil
            XCTAssertTrue(setting.map(Call.settingNames.contains) ?? Commands.all.contains { $0.name == exception.command }, exception.command)
        }
        let command = Commands.all.filter { command in Parity.notForAIApps.contains { $0.command == command.name } }
        XCTAssertTrue(command.allSatisfy(\.actions.isEmpty), "An action is never an exception.")
    }

    func testTheAppChangesItsStateOnlyThroughActions() throws {
        let events: Set = ["observe", "appLaunched", "dragging", "pick", "bringLastUsed", "leaveEmptyOthers", "arrange", "remove", "setHidden", "focusChanged", "userActed",
                           "displaysChanged", "plan", "confirm", "journal", "journalFailed", "putBack", "perform"]
        var found: Set<String> = []
        for name in ["Desk", "Workspaces", "TabGroup", "Arrangement", "Action"] {
            let source = try text("Sources/TileCore/\(name).swift")
            XCTAssertNil(source.range(of: "public var (workspaces|strips|layouts|settings|records)\\b[^{\\n]*(\\n|=)", options: .regularExpression), "Make it public internal(set) in \(name).swift.")
            for match in source.matches(of: #/public mutating func (\w+)/#) { found.insert(String(match.1)) }
        }
        XCTAssertEqual(found.subtracting(events), [], "The app must change this through an Action, so it cannot be public.")
        let manager = try text("Sources/TabtopUI/WindowManager.swift")
        for (name, source) in try sources("TabtopUI") {
            XCTAssertFalse(source.contains("@testable"), name)
            if source != manager { XCTAssertFalse(source.contains("desk.perform("), "\(name) must use perform.") }
            for call in ["aiChanges.undo(", "imports.undo("] where source.contains(call) {
                XCTAssertEqual(name, "AppDelegate.swift")
                XCTAssertEqual(source.components(separatedBy: call).count, 2, "\(call) belongs in carryOut only.")
            }
        }
    }

    func testTheAppReachesOutsideItselfInOnePlace() throws {
        let effects = ["NSWorkspace.shared.open(", ".openApplication(", ".terminate(", "SMAppService.mainApp.register", "SMAppService.mainApp.unregister", "CommandLink.install("]
        for (name, source) in try sources("TabtopUI") where name != "Outside.swift" {
            for effect in effects { XCTAssertFalse(source.contains(effect), "\(name) uses \(effect). Put it in Outside.swift behind an Action.") }
            if name != "AppDelegate.swift" { XCTAssertNil(source.range(of: "\\bOutside\\.", options: .regularExpression), "\(name) must use perform.") }
        }
    }

    func testEveryFileNamesItsLicenseAndTheAppNamesItsAuthor() throws {
        for folder in ["Sources", "Tests"] {
            let files = try XCTUnwrap(FileManager.default.enumerator(at: Self.root.appendingPathComponent(folder), includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                XCTAssertTrue(try String(contentsOf: file, encoding: .utf8).hasPrefix("// SPDX-License-Identifier: MIT\n"), file.lastPathComponent)
            }
        }
        XCTAssertTrue(try text("Sources/TabtopUI/SettingsViews.swift").contains("About.disclaimer"))
        for words in ["at your own risk", "no warranty", "not responsible"] {
            XCTAssertTrue(About.disclaimer.contains(words), words)
            XCTAssertTrue(try text("README.md").contains(words), words)
        }
        for path in ["LICENSE.txt", "README.md", "scripts/build-app.sh"] { XCTAssertTrue(try text(path).contains(About.author), path) }
    }

    func testTheAppAndItsPagesDescribeTabtopTheSameWay() throws {
        XCTAssertTrue(About.summary.contains("tile manager"))
        XCTAssertTrue(try text("Sources/TabtopUI/SettingsViews.swift").contains("About.summary"))
        for path in ["README.md", "AGENTS.md", "_config.yml"] { XCTAssertTrue(try text(path).contains(About.summary), path) }
    }

    func testLinksAndPicturesInTheDocsExist() throws {
        let docs = try FileManager.default.contentsOfDirectory(atPath: Self.root.appendingPathComponent("docs").path).filter { $0.hasSuffix(".md") }.map { "docs/" + $0 }
        for path in docs + ["README.md", "AGENTS.md"] {
            let page = try text(path)
            let folder = Self.root.appendingPathComponent(path).deletingLastPathComponent()
            let links = page.matches(of: #/\]\(([^)#]+)[^)]*\)/#).map { String($0.1) } + page.matches(of: #/(?:src|srcset)="([^"]+)"/#).map { String($0.1) }
            for link in links where !link.contains("://") {
                XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(link).path), "\(path) links to \(link)")
            }
        }
    }

    func testGuidesForAgentsAreThere() throws {
        XCTAssertEqual(try text("CLAUDE.md"), "@AGENTS.md\n")
        let guide = try text("AGENTS.md")
        let skills = try FileManager.default.contentsOfDirectory(atPath: Self.root.appendingPathComponent(".claude/skills").path).filter { !$0.hasPrefix(".") }
        XCTAssertFalse(skills.isEmpty)
        for skill in skills {
            XCTAssertTrue(guide.contains("`\(skill)`"), "AGENTS.md does not list the skill \(skill).")
            XCTAssertTrue(try text(".claude/skills/\(skill)/SKILL.md").hasPrefix("---\nname: \(skill)\ndescription: "), skill)
        }
        for page in ["AGENTS.md"] + skills.map({ ".claude/skills/\($0)/SKILL.md" }) {
            for path in try text(page).matches(of: #/`((?:Sources|Tests|scripts)\/[\w\/.-]+)`/#).map({ String($0.1) }) {
                XCTAssertTrue(FileManager.default.fileExists(atPath: Self.root.appendingPathComponent(path).path), "\(page) names \(path), which is gone.")
            }
        }
    }
}

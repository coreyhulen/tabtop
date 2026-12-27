// SPDX-License-Identifier: MIT

import XCTest

final class CleanupSurveyTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private var folder: URL!
    private var main: URL { folder.appendingPathComponent("main") }
    private var worktree: URL { main.appendingPathComponent(".worktrees/done") }

    override func setUpWithError() throws {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("tabtop survey \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: place.appendingPathComponent("main"), withIntermediateDirectories: true)
        folder = URL(fileURLWithPath: try XCTUnwrap(realpath(place.path, nil).map { path in defer { free(path) }; return String(cString: path) }))
        git("init", "--quiet", "--bare", "--initial-branch=main", folder.appendingPathComponent("origin.git").path)
        git("init", "--quiet", "--initial-branch=main")
        git("remote", "add", "origin", folder.appendingPathComponent("origin.git").path)
        try write(".worktrees/\ndist/\n", to: "main/.gitignore")
        git("add", ".gitignore")
        git("commit", "--quiet", "-m", "one")
        git("push", "--quiet", "origin", "main")
        git("worktree", "add", "--quiet", worktree.path, "-b", "done")
        git("-C", worktree.path, "commit", "--quiet", "--allow-empty", "-m", "two")
        try standIn("gh", "printf 'MERGED\\t7\\t%s\\tother-name\\n' \(git("rev-parse", "done"))")
        for tool in ["lsof", "ps"] { try standIn(tool, "true") }
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func run(_ tool: String, _ words: [String]) -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = words
        process.currentDirectoryURL = main
        process.environment = ["PATH": "\(folder.path)/tools:/usr/bin:/bin", "HOME": folder.path, "GIT_CONFIG_NOSYSTEM": "1",
                               "GIT_AUTHOR_NAME": "Test", "GIT_AUTHOR_EMAIL": "test@example.com", "GIT_COMMITTER_NAME": "Test", "GIT_COMMITTER_EMAIL": "test@example.com"]
        if let developer = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] { process.environment?["DEVELOPER_DIR"] = developer }
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, "\(error)") }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    @discardableResult
    private func git(_ words: String..., line: UInt = #line) -> String {
        let result = run("/usr/bin/git", words)
        XCTAssertEqual(result.status, 0, result.output, line: line)
        return result.output
    }

    private func write(_ text: String, to path: String) throws {
        let file = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }

    private func standIn(_ name: String, _ script: String) throws {
        try write("#!/bin/bash\n\(script)\n", to: "tools/\(name)")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.appendingPathComponent("tools/\(name)").path)
    }

    private func survey() -> (status: Int32, output: String) { run("/bin/bash", [Self.root.appendingPathComponent(".claude/skills/cleanup/survey.sh").path]) }
    private func row() -> String { survey().output.split(separator: "\n").map(String.init).first { $0.contains(" done ") } ?? "" }

    func testAMergedWorktreeIsReadyAndTheMainCheckoutIsProtected() {
        let result = survey()
        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertTrue(result.output.hasPrefix("PROTECTED"), result.output)
        XCTAssertTrue(row().hasPrefix("READY"), result.output)
        XCTAssertFalse(row().contains("ask first"), result.output)
    }

    func testAWorktreeThatAnAIAppIsSetUpWithIsInUseBeforeItEverConnects() throws {
        let command = worktree.path + "/dist/Tabtop.app/Contents/Helpers/tabtop"
        let escaped = command.replacingOccurrences(of: "/", with: "\\/")
        for (file, text) in [
            (".claude.json", "{\"mcpServers\":{\"tabtop\":{\"command\":\"\(command)\"}}}"),
            ("Library/Application Support/Claude/claude_desktop_config.json", "{\"mcpServers\":{\"tabtop\":{\"command\":\"\(escaped)\"}}}"),
            (".codex/config.toml", "[mcp_servers.tabtop]\ncommand = '\(command)'"),
            (".cursor/mcp.json", "{\"command\":\"~/main/.worktrees/done/dist/Tabtop.app/Contents/Helpers/tabtop\"}"),
            (".grok/settings.json", "{\"command\":\"\(command)\"}"),
            ("Library/Application Support/Tabtop/ai-apps.json", "[{\"command\":\"\(escaped)\"}]"),
        ] {
            try write(text, to: file)
            XCTAssertTrue(row().hasPrefix("IN_USE"), "\(file): \(row())")
            try FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
        XCTAssertTrue(row().hasPrefix("READY"))
    }

    func testOnlyNamingTheFolderOrASimilarOneIsNotUse() throws {
        try write("{\"projects\":{\"\(worktree.path)\":{}},\"command\":\"\(worktree.path)-2/dist/Tabtop.app/Contents/Helpers/tabtop\"}", to: ".claude.json")
        XCTAssertTrue(row().hasPrefix("READY"), row())
    }

    func testAsksFirstWhenTheWorktreeHasABuiltTabtop() throws {
        try write("", to: "main/.worktrees/done/dist/Tabtop.app/Contents/Info.plist")
        XCTAssertTrue(row().hasPrefix("READY"), row())
        XCTAssertTrue(row().contains("ask first"), row())
    }

    func testStopsWhenASetupFileCannotBeRead() throws {
        try write("secret", to: ".claude.json")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder.appendingPathComponent(".claude.json").path)
        let result = survey()
        XCTAssertEqual(result.status, 1)
        XCTAssertTrue(result.output.contains("Cannot read"), result.output)
        XCTAssertFalse(result.output.contains("READY"), result.output)
    }
}

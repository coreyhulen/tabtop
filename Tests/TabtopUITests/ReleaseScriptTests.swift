// SPDX-License-Identifier: MIT

import XCTest

final class ReleaseScriptTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private var folder: URL!
    private var clone: URL { folder.appendingPathComponent("clone") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tabtop release \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: clone.appendingPathComponent("scripts"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: Self.root.appendingPathComponent("scripts/release.sh"), to: clone.appendingPathComponent("scripts/release.sh"))
        git("init", "--quiet", "--bare", "--initial-branch=main", folder.appendingPathComponent("origin.git").path)
        git("init", "--quiet", "--initial-branch=main")
        git("remote", "add", "origin", folder.appendingPathComponent("origin.git").path)
        commit("one")
        git("push", "--quiet", "origin", "main")
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func run(_ tool: String, _ words: [String], version: String = "") -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = words
        process.currentDirectoryURL = clone
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": folder.path, "VERSION": version, "GIT_CONFIG_NOSYSTEM": "1",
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

    private func commit(_ message: String) { git("commit", "--quiet", "--allow-empty", "-m", message) }
    private func release(_ step: String, _ version: String) -> (status: Int32, output: String) { run("/bin/bash", ["scripts/release.sh", step], version: version) }
    private func withStandIns(_ step: String, _ version: String) -> (status: Int32, output: String) {
        run("/bin/bash", ["-c", "APPLE_ASC_KEY_ID=a APPLE_ASC_ISSUER_ID=b APPLE_ASC_KEY_P8=c PATH=\"$HOME/tools:$PATH\" scripts/release.sh \"$1\"", "bash", step], version: version)
    }

    private func standIn(_ name: String, _ script: String) throws {
        let file = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/bash\n\(script)\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    private var tagsOnOrigin: String { git("ls-remote", "--tags", "--refs", "origin") }

    func testTagsWhatIsOnMainAndNotWhatIsCheckedOut() {
        let main = git("rev-parse", "origin/main")
        git("checkout", "--quiet", "-b", "other")
        commit("two")
        for (step, version) in [("release", "v0.4.0"), ("release-pre", "v0.5.0-beta.1")] {
            let result = release(step, version)
            XCTAssertEqual(result.status, 0, result.output)
            XCTAssertTrue(tagsOnOrigin.contains("refs/tags/\(version)"))
            XCTAssertEqual(git("rev-parse", "\(version)^{commit}"), main)
            XCTAssertEqual(release("ensure", version).status, 0)
            XCTAssertNotEqual(release(step, version).status, 0)
        }
    }

    func testEachCommandTakesOnlyItsKindOfVersion() {
        let wrong = [("release", ["", "0.4.0", "v0.4", "v0.4.0-beta.1", "v0.4.0 ", "v0.4.0;true", "v0.4.0\nv0.4.1"]),
                     ("release-pre", ["", "v0.4.0", "v0.4.0-beta", "v0.4.0-beta1", "v0.4.0-beta.1.x", "v0.4.0-Beta.1", "0.4.0-beta.1"])]
        for (step, versions) in wrong {
            for version in versions { XCTAssertNotEqual(release(step, version).status, 0, "\(step) \(version)") }
        }
        XCTAssertEqual(tagsOnOrigin, "")
    }

    func testRefusesATagThatIsNotOnMain() {
        git("checkout", "--quiet", "-b", "other")
        commit("two")
        git("tag", "v0.4.0")
        XCTAssertNotEqual(release("ensure", "v0.4.0").status, 0)
        git("push", "--quiet", "origin", "v0.4.0")
        let result = release("ensure", "v0.4.0")
        XCTAssertNotEqual(result.status, 0)
        XCTAssertTrue(result.output.contains("not on main"), result.output)
    }

    func testOnlyAPrereleaseIsMarkedAsOneAndNotesStartAtTheLastRelease() throws {
        try standIn("tools/gh", "echo \"$*\"")
        func published(_ version: String) -> String { withStandIns("publish", version).output }
        for version in ["v0.4.0", "v0.5.0-beta.1", "v0.5.0"] {
            commit(version)
            git("tag", version)
        }
        XCTAssertFalse(published("v0.4.0").contains("--prerelease"))
        XCTAssertFalse(published("v0.4.0").contains("--notes-start-tag"))
        XCTAssertTrue(published("v0.5.0-beta.1").contains("--prerelease"))
        XCTAssertFalse(published("v0.5.0").contains("--prerelease"))
        XCTAssertTrue(published("v0.5.0").contains("--notes-start-tag v0.4.0"))
        for version in ["v0.4.0", "v0.5.0"] { XCTAssertTrue(published(version).contains("release create \(version) .build/github/Tabtop.zip")) }
    }

    func testBuildsAZipOnlyWhenAppleApprovesAndLeavesNoKeyBehind() throws {
        try standIn("clone/scripts/build-app.sh", "mkdir -p \"$APP\"; echo \"$VERSION $SIGN $ARCH $NOTARIZE\"")
        try standIn("tools/security", "echo '  1) ABC \"Developer ID Application: Someone (285A9XA3DF)\"'")
        try standIn("tools/spctl", "true")
        try standIn("tools/mktemp", "mkdir -p \"$HOME/keys\"; echo \"$HOME/keys\"")
        try standIn("tools/xcrun", "case \"$2\" in submit) cat \"$HOME/answer\";; log) echo \"log of $3\";; esac")
        let answer = folder.appendingPathComponent("answer")
        try #"{"id":"one","status":"Accepted"}"#.write(to: answer, atomically: true, encoding: .utf8)
        let approved = withStandIns("build", "v0.4.0-beta.1")
        XCTAssertEqual(approved.status, 0, approved.output)
        XCTAssertTrue(approved.output.contains("v0.4.0-beta.1 ABC universal 1"), approved.output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: clone.appendingPathComponent(".build/github/Tabtop.zip").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("keys").path))
        try #"{"id":"one","status":"Invalid"}"#.write(to: answer, atomically: true, encoding: .utf8)
        let refused = withStandIns("build", "v0.4.0-beta.1")
        XCTAssertNotEqual(refused.status, 0)
        XCTAssertTrue(refused.output.contains("log of one"), refused.output)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("keys").path))
    }

    func testTheInstallerTakesOnlyTheLatestRelease() throws {
        let text = try String(contentsOf: Self.root.appendingPathComponent("scripts/install.sh"), encoding: .utf8)
        XCTAssertEqual(text.components(separatedBy: "/releases/latest/download/Tabtop.zip").count, 2)
        XCTAssertFalse(text.contains("/releases/download/"))
    }
}

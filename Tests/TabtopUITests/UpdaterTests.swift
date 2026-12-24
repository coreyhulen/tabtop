// SPDX-License-Identifier: MIT

@testable import TabtopControl
@testable import TabtopUI
@testable import TileCore
import XCTest

final class UpdaterTests: XCTestCase {
    private var folder: URL!
    private var app: URL!
    private var staged: [URL] = []
    private var genuine = true

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("tabtop update \(UUID().uuidString)")
        app = folder.appendingPathComponent("Apps/Tabtop.app")
        try makeApp(at: app, version: "0.3")
        staged = []
        genuine = true
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func makeApp(at place: URL, version: String) throws {
        let contents = place.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        XCTAssertTrue(NSDictionary(dictionary: ["CFBundleShortVersionString": version]).write(to: contents.appendingPathComponent("Info.plist"), atomically: true))
    }

    private func version(of app: URL) -> String? { NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }

    private func answer(_ tag: String, address: String = "https://github.com/coreyhulen/tabtop/releases/download/x/Tabtop.zip") -> Data {
        Data("{\"tag_name\":\"\(tag)\",\"assets\":[{\"name\":\"Tabtop.zip\",\"browser_download_url\":\"\(address)\"}],\"draft\":false}".utf8)
    }

    private func updater(_ version: String = "0.3", holding: String = "0.4", answer: @escaping () -> Result<Data?, Error>) -> Updater {
        Updater(version: version, app: app, source: UpdateSource(read: { address, done in
            XCTAssertEqual(address.host, "api.github.com")
            done(answer())
        }, download: { [unowned self] _, place, done in
            do {
                let new = self.folder.appendingPathComponent("new/Tabtop.app")
                try self.makeApp(at: new, version: holding)
                let ditto = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-c", "-k", "--keepParent", new.path, place.path])
                ditto.waitUntilExit()
                done(nil)
            } catch { done(error) }
        }), isGenuine: { [unowned self] _ in self.genuine }, restart: { [unowned self] in self.staged.append($0) })
    }

    private func wait(for updater: Updater, until isDone: () -> Bool) {
        let end = Date().addingTimeInterval(10)
        while !isDone(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertTrue(isDone(), "\(updater.status)")
    }

    private func checked(_ updater: Updater) throws -> UpdateStatus {
        try updater.check()
        XCTAssertEqual(updater.status, .checking)
        wait(for: updater) { updater.status != .checking }
        return updater.status
    }

    func testComparesVersionsByNumber() {
        XCTAssertLessThan(ReleaseVersion("0.9")!, ReleaseVersion("v0.10")!)
        XCTAssertEqual(ReleaseVersion("1.0"), ReleaseVersion("1.0.0"))
        for bad in ["", "v", "1.", "1.x", "-1", "1.2.3.4.5", "Development build", "99999999999999999999"] { XCTAssertNil(ReleaseVersion(bad), bad) }
    }

    func testFindsOnlyNewerReleases() throws {
        XCTAssertEqual(try checked(updater { .success(self.answer("v0.4")) }), .available("0.4"))
        XCTAssertEqual(try checked(updater { .success(self.answer("v0.3")) }), .current)
        XCTAssertEqual(try checked(updater { .success(self.answer("v0.2")) }), .current)
    }

    func testSaysWhatWentWrongWithACheck() throws {
        let problems: [Result<Data?, Error>] = [.success(nil), .failure(URLError(.notConnectedToInternet)), .success(Data("no".utf8)), .success(answer("newest")),
                                                .success(answer("v0.4", address: "https://example.com/Tabtop.zip"))]
        for problem in problems {
            guard case .failed = try checked(updater { problem }) else { XCTFail("\(problem)"); continue }
        }
        XCTAssertThrowsError(try updater("Development build") { .success(nil) }.check())
    }

    func testInstallsWhatItFoundAndOnlyThen() throws {
        let updater = updater { .success(self.answer("v0.4")) }
        XCTAssertThrowsError(try updater.install())
        _ = try checked(updater)
        try updater.install()
        XCTAssertEqual(updater.status, .installing("0.4"))
        XCTAssertThrowsError(try updater.install())
        wait(for: updater) { !staged.isEmpty }
        XCTAssertEqual(version(of: staged[0].appendingPathComponent("Tabtop.app")), "0.4")
        XCTAssertEqual(version(of: app), "0.3")
        try FileManager.default.removeItem(at: staged[0])
    }

    func testRefusesAnUpdateSignedBySomeoneElseOrWithAnotherVersion() throws {
        for (isGenuine, holding) in [(false, "0.4"), (true, "0.2")] {
            genuine = isGenuine
            let updater = updater(holding: holding) { .success(self.answer("v0.4")) }
            _ = try checked(updater)
            try updater.install()
            wait(for: updater) { if case .failed = updater.status { return true } else { return false } }
            XCTAssertTrue(staged.isEmpty)
            XCTAssertEqual(version(of: app), "0.3")
        }
    }

    func testRefusesAFolderItCannotWriteTo() throws {
        let updater = updater { .success(self.answer("v0.4")) }
        _ = try checked(updater)
        let parent = app.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: parent)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent) }
        XCTAssertThrowsError(try updater.install())
        XCTAssertEqual(updater.status, .available("0.4"))
    }

    func testReplacesTheAppOnlyAfterItQuits() throws {
        let new = folder.appendingPathComponent("staged folder")
        try makeApp(at: new.appendingPathComponent("Tabtop.app"), version: "0.4")
        let running = try Process.run(URL(fileURLWithPath: "/bin/sleep"), arguments: ["30"])
        try Outside.replace(app, withAppIn: new, after: running.processIdentifier, opener: "/usr/bin/true")
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(version(of: app), "0.3")
        running.terminate()
        running.waitUntilExit()
        let end = Date().addingTimeInterval(5)
        while version(of: app) != "0.4", Date() < end { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(version(of: app), "0.4")
    }

    func testPutsTheOldAppBackWhenTheNewOneIsGone() throws {
        let empty = folder.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let opened = folder.appendingPathComponent("opened")
        let opener = folder.appendingPathComponent("opener")
        try "#!/bin/sh\ntouch \"\(opened.path)\"\n".write(to: opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
        let gone = try Process.run(URL(fileURLWithPath: "/usr/bin/true"), arguments: [])
        gone.waitUntilExit()
        try Outside.replace(app, withAppIn: empty, after: gone.processIdentifier, opener: opener.path)
        let end = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: opened.path), Date() < end { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: opened.path))
        XCTAssertEqual(version(of: app), "0.3")
    }

    func testTheSignatureRuleIsRealAndTheSameInTheInstaller() throws {
        XCTAssertFalse(Updater.isSignedByMaker(app))
        XCTAssertFalse(Updater.isSignedByMaker(URL(fileURLWithPath: "/System/Applications/Notes.app")))
        var rule: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(Updater.maker as CFString, [], &rule), errSecSuccess)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        XCTAssertTrue(try String(contentsOf: root.appendingPathComponent("scripts/install.sh"), encoding: .utf8).contains("-R='\(Updater.maker)'"))
    }

    func testChecksByItselfUnlessTurnedOffAndNeverInstallsByItself() throws {
        XCTAssertTrue(Preferences().checksForUpdates)
        XCTAssertTrue(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).checksForUpdates)
        var asked = 0
        let updater = updater { asked += 1; return .success(self.answer("v0.4")) }
        updater.setAutomatic(false)
        XCTAssertEqual(asked, 0)
        updater.setAutomatic(true)
        updater.setAutomatic(true)
        wait(for: updater) { updater.status == .available("0.4") }
        XCTAssertEqual(asked, 1)
        XCTAssertTrue(staged.isEmpty)
        updater.setAutomatic(false)
    }

    func testAnImportedSetupNeverChangesTheDailyCheck() throws {
        let area = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let empty = Desk(displays: [DisplayArea(id: "A", bounds: area, usable: area).reservingStrip()])
        var desk = empty
        try desk.perform(.change(.checksForUpdates(false)))
        XCTAssertFalse(try desk.config.encoded().lowercased().contains("update"))
        var other = empty
        try other.perform(.applyConfig(desk.config))
        XCTAssertTrue(other.workspaces.settings.checksForUpdates)
        try desk.perform(.applyConfig(other.config))
        XCTAssertFalse(desk.workspaces.settings.checksForUpdates)
    }
}

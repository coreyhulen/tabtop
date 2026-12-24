// SPDX-License-Identifier: MIT

import XCTest

final class QuitRunningTests: XCTestCase {
    private let standIn = "StandIn\(getpid())"
    private let source = """
        #include <signal.h>
        #include <unistd.h>
        static void finish(int number) { sleep(1); _exit(0); }
        int main(int count, char **words) {
            signal(SIGTERM, count > 1 ? SIG_IGN : finish);
            alarm(60);
            write(1, "ready", 5);
            for (;;) pause();
        }
        """
    private var folder: URL!
    private var started: [Process] = []

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("quit-running-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let code = folder.appendingPathComponent("main.c")
        try source.write(to: code, atomically: true, encoding: .utf8)
        let built = try run("/usr/bin/xcrun", ["clang", "-o", folder.appendingPathComponent(standIn).path, code.path])
        XCTAssertEqual(built.status, 0, built.output)
    }

    override func tearDown() {
        started.filter(\.isRunning).forEach { kill($0.processIdentifier, SIGKILL) }
        try? FileManager.default.removeItem(at: folder)
    }

    func testWaitsForEveryCopyToFinishWhereverItWasOpenedFrom() throws {
        let first = try open(in: "one/Tabtop.app/Contents/MacOS")
        let second = try open(in: "two words/Tabtop.app/Contents/MacOS")
        let result = try quit(patience: 10)
        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertFalse(result.output.contains("forced"), result.output)
        for process in [first, second] {
            process.waitUntilExit()
            XCTAssertEqual(process.terminationReason, .exit)
            XCTAssertEqual(process.terminationStatus, 0)
        }
    }

    func testForcesACopyThatHangsAndSaysSo() throws {
        let hung = try open(in: "Tabtop.app/Contents/MacOS", ignoringRequests: true)
        let result = try quit(patience: 1)
        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertTrue(result.output.contains("forced"), result.output)
        hung.waitUntilExit()
        XCTAssertEqual(hung.terminationStatus, SIGKILL)
    }

    func testLeavesAProgramAloneThatOnlySharesTheName() throws {
        let other = try open(in: "bin")
        let result = try quit(patience: 1)
        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertEqual(result.output, "")
        XCTAssertTrue(other.isRunning)
    }

    func testDoesNothingWhenNothingRuns() throws {
        let result = try quit(patience: 1)
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.output, "")
    }

    private func open(in place: String, ignoringRequests: Bool = false) throws -> Process {
        let home = folder.appendingPathComponent(place)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let program = home.appendingPathComponent(standIn)
        try FileManager.default.copyItem(at: folder.appendingPathComponent(standIn), to: program)
        let process = Process()
        let ready = Pipe()
        process.executableURL = program
        process.arguments = ignoringRequests ? ["hang"] : []
        process.standardOutput = ready
        try process.run()
        started.append(process)
        XCTAssertEqual(ready.fileHandleForReading.readData(ofLength: 5), Data("ready".utf8))
        XCTAssertTrue(process.isRunning)
        return process
    }

    private func quit(patience: Int) throws -> (status: Int32, output: String) {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try run(root.appendingPathComponent("scripts/quit-running.sh").path, [standIn, String(patience)])
    }

    private func run(_ program: String, _ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, output)
    }
}

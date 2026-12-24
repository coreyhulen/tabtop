// SPDX-License-Identifier: MIT

import Foundation
import TileCore

public final class SavedHost: ControlHost {
    public let desk: Desk
    private let name: (String) -> String

    public let aiChanges = AIChanges()
    public let aiConnections = AIConnections(file: nil)
    public let command = ""

    public init(desk: Desk, appName: @escaping (String) -> String = { $0 }) {
        self.desk = desk
        name = appName
    }

    public static func load(_ folder: URL, appName: @escaping (String) -> String) throws -> SavedHost {
        let file = folder.appendingPathComponent("tabs.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return SavedHost(desk: Desk(saved: nil), appName: appName) }
        do { return SavedHost(desk: Desk(saved: try JSONDecoder().decode(SavedDesk.self, from: Data(contentsOf: file))), appName: appName) } catch {
            throw ControlError.failed("Could not read \(file.path). It was left alone.")
        }
    }

    public func perform(_ action: Action, asksForFocus: Bool) throws -> ActionResult { throw ActionError.needsApp }
    public func adopt(_ desk: Desk, after actions: [Action], asksForFocus: Bool) throws { throw ActionError.needsApp }
    public func isInstalled(_ bundleID: String) -> Bool { false }
    public func installedApps() -> [AppNames.App] { [] }
    public func icons(matching text: String) -> [String] { [] }
    public func appName(_ bundleID: String) -> String { name(bundleID) }
    public func findApps(named name: String) -> [String] { [] }
    public func displayName(_ id: DisplayID) -> String { "Display" }
    public func iconExists(_ icon: String) -> Bool { false }
    public func titles(of windows: [WindowID]) -> [WindowID: String] { [:] }
    public func problem(with shortcut: Shortcut) -> Shortcuts.Problem? { nil }
    public var opensAtLogin: String { "unknown" }
    public var knowsWindows: Bool { false }
    public var version: String { "" }
    public var commit: String { "" }
}

public struct Runner {
    public var folder: URL
    public var out: (String) -> Void
    public var err: (String) -> Void
    public var appName: (String) -> String = { $0 }
    public var isAppRunning: () -> Bool = { false }
    public var read: (String) throws -> String = Runner.read
    public var here: (Invocation) throws -> Void = { _ in }

    public init(folder: URL, out: @escaping (String) -> Void, err: @escaping (String) -> Void) {
        self.folder = folder
        self.out = out
        self.err = err
    }

    public func run(_ words: [String]) -> Int32 {
        var isJSON = words.contains("--json")
        do {
            switch try CommandParser.parse(words) {
            case .help(let path): out(Help.text(path))
            case .run(let invocation):
                isJSON = invocation.isJSON
                try run(invocation)
            }
            return 0
        } catch let error as ControlError {
            err(isJSON ? Self.json(error) : Self.safe(error.message))
            return error.exitCode
        } catch {
            err(Self.safe(error.localizedDescription))
            return 1
        }
    }

    private func run(_ invocation: Invocation) throws {
        let command = Commands.all.first { $0.path == invocation.command }!
        if command.place == .here {
            if invocation.isJSON && !command.printsJSON { throw ControlError.usage("“\(command.name)” has no JSON output.") }
            return try here(invocation)
        }
        var request = Request(invocation)
        for parameter in command.parameters where parameter.kind == .document {
            if let path = request.arguments[parameter.name]?.first { request.arguments[parameter.name] = [try read(path)] }
        }
        if request.isWatch {
            return try explainingSilence { try ControlClient.watch(request, folder: folder) { out(Self.escaped(String(decoding: $0, as: UTF8.self))); return true } }
        }
        let response = try answer(request, for: command, isJSON: invocation.isJSON)
        if let problem = response.error { throw ControlError.from(code: problem.code, message: problem.message) }
        let result = response.result ?? .null
        if invocation.isJSON { return out(Self.escaped(result.text(pretty: true))) }
        let message = response.message ?? ""
        out(Self.safe(message.isEmpty ? Help.table(result, columns: command.columns) : message))
    }

    private func answer(_ request: Request, for command: Command, isJSON: Bool) throws -> Response {
        do {
            let response = try explainingSilence { try ControlClient.ask(request, folder: folder) }
            if let problem = response.error, problem.code == "not_running" { throw ControlError.notRunning(problem.message) }
            return response
        } catch ControlError.notRunning(let message) {
            guard command.place == .appOrSaved else { throw ControlError.notRunning(message + (command.changesThings ? " Nothing was changed." : "")) }
            let response = ControlService(host: try SavedHost.load(folder, appName: appName)).respond(to: request)
            if !isJSON { err(message + " This is the setup it saved last.") }
            return response
        }
    }

    public func explainingSilence<Result>(_ body: () throws -> Result) throws -> Result {
        do { return try body() } catch ControlError.notRunning(let message) {
            guard isAppRunning() else { throw ControlError.notRunning(message) }
            throw ControlError.notRunning("Tabtop is open but not taking commands. It may be an older build, or waiting for Accessibility permission or for AeroSpace to quit.")
        }
    }

    public static func read(_ path: String) throws -> String {
        let data: Data?
        if path == "-" {
            data = try FileHandle.standardInput.read(upToCount: ControlSocket.longestRequest + 1)
        } else {
            let file = FileHandle(forReadingAtPath: path)
            data = try? file?.read(upToCount: ControlSocket.longestRequest + 1)
            if file == nil { throw ControlError.usage("Could not read \(path).") }
        }
        guard let data, data.count <= ControlSocket.longestRequest else { throw ControlError.usage(data == nil ? "Could not read \(path)." : "The config is larger than 1 MB.") }
        guard let text = String(data: data, encoding: .utf8) else { throw ControlError.usage("The config is not text.") }
        return text
    }

    static func json(_ error: ControlError) -> String {
        escaped(JSONValue.object(["error": .object(["code": .string(error.code), "message": .string(error.message)])]).text(pretty: true))
    }

    static func safe(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { $0 != "\n" && $0.properties.generalCategory == .control ? "?" : $0 }))
    }

    static func escaped(_ json: String) -> String {
        json.unicodeScalars.reduce(into: "") {
            if (0x7f...0x9f).contains($1.value) { $0 += String(format: "\\u%04x", $1.value) } else { $0.unicodeScalars.append($1) }
        }
    }
}

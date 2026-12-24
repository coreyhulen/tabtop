// SPDX-License-Identifier: MIT

import Foundation

public enum CommandLink {
    public static let name = "tabtop"

    public enum Outcome: Equatable { case made(URL), alreadyThere(URL) }

    public static func folder(in path: [String], home: String = NSHomeDirectory(), isWritable: (String) -> Bool = FileManager.default.isWritableFile) -> String? {
        ["\(home)/.local/bin", "\(home)/bin", "/opt/homebrew/bin", "/usr/local/bin"].first { path.contains($0) && isWritable($0) }
    }

    public static func existing(in path: [String]) -> String? {
        path.map { $0 + "/" + name }.first { (try? FileManager.default.attributesOfItem(atPath: $0)) != nil }
    }

    public static func pathsMacOSUses() -> [String] {
        let files = ["/etc/paths"] + ((try? FileManager.default.contentsOfDirectory(atPath: "/etc/paths.d")) ?? []).sorted().map { "/etc/paths.d/" + $0 }
        return files.flatMap { ((try? String(contentsOfFile: $0, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }
    }

    public static var runningCommand: URL { Bundle.main.executableURL!.resolvingSymlinksInPath() }

    public static func install(command: URL, path: [String], folder wanted: String? = nil) throws -> String {
        if let wanted, !path.contains(wanted) { throw ControlError.refused("\(wanted) is not on your PATH, so nothing was made.") }
        guard let folder = wanted ?? folder(in: path) else {
            throw ControlError.refused("No usual folder on your PATH can be written to, so nothing was made. Name one with --folder.")
        }
        if let existing = existing(in: path), (try? FileManager.default.destinationOfSymbolicLink(atPath: existing)) != command.path {
            throw ControlError.refused("\(existing) already exists, so it was left alone and nothing was made.")
        }
        switch try make(to: command, in: folder) {
        case .made(let link): return "Made \(link.path). You can run “tabtop” in a new Terminal window."
        case .alreadyThere(let link): return "\(link.path) is already there."
        }
    }

    public static func make(to command: URL, in folder: String) throws -> Outcome {
        let link = URL(fileURLWithPath: folder).appendingPathComponent(name)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isFolder), isFolder.boolValue else { throw ControlError.usage("There is no folder \(folder).") }
        guard FileManager.default.isExecutableFile(atPath: command.path) else { throw ControlError.failed("The command is not at \(command.path).") }
        if (try? FileManager.default.attributesOfItem(atPath: link.path)) != nil {
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) == command.path { return .alreadyThere(link) }
            throw ControlError.refused("\(link.path) already exists, so it was left alone.")
        }
        do { try FileManager.default.createSymbolicLink(at: link, withDestinationURL: command) } catch {
            throw ControlError.failed("Could not make \(link.path): \(error.localizedDescription)")
        }
        return .made(link)
    }
}

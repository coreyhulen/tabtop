// SPDX-License-Identifier: MIT

import AppKit
import ApplicationServices
import ServiceManagement
import TabtopControl
import TileCore

enum Outside {
    static func open(_ link: AppLink) {
        if link == .accessibility, !AXIsProcessTrusted() {
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        }
        NSWorkspace.shared.open(URL(string: link.address)!)
    }

    static func launch(_ url: URL, activates: Bool = true, pages: [String] = [], again: Bool = false, done: @escaping (Int32?) -> Void = { _ in }) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        configuration.arguments = WebPages.launchArguments(pages)
        configuration.createsNewApplicationInstance = again
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
            if let error { log.error("Could not open the app: \(error.localizedDescription, privacy: .public)") }
            let pid = app?.processIdentifier
            DispatchQueue.main.async { done(pid) }
        }
    }

    static func setOpensAtLogin(_ value: Bool) throws {
        do { if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
            throw ActionError.refused("macOS did not change this: \(error.localizedDescription)")
        }
    }

    static func installCommand() throws -> String { try CommandLink.install(command: command, path: CommandLink.pathsMacOSUses()) }

    static func commandStatus() -> CommandLink.Status { CommandLink.status(of: command, in: CommandLink.foldersToLookIn()) }

    static func quit() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) } }

    private static let swap = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.1; done
        if mv "$2" "$3/old.app"; then mv "$3/Tabtop.app" "$2" || mv "$3/old.app" "$2"; fi
        "$4" "$2"
        """

    static func replace(_ app: URL, withAppIn folder: URL, after process: Int32, opener: String = "/usr/bin/open") throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", swap, "tabtop-update", String(process), app.path, folder.path, opener]
        try shell.run()
    }

    static func restart(withAppIn folder: URL) throws {
        try replace(Bundle.main.bundleURL, withAppIn: folder, after: getpid())
        quit()
    }

    static var command: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(CommandLink.name)").resolvingSymlinksInPath() }
}

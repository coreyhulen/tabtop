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

    static func launch(_ url: URL) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { log.error("Could not open the app: \(error.localizedDescription, privacy: .public)") }
        }
    }

    static func setOpensAtLogin(_ value: Bool) throws {
        do { if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {
            throw ActionError.refused("macOS did not change this: \(error.localizedDescription)")
        }
    }

    static func installCommand() throws -> String { try CommandLink.install(command: command, path: CommandLink.pathsMacOSUses()) }

    static func quit() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) } }

    static var command: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(CommandLink.name)").resolvingSymlinksInPath() }
}

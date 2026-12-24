// SPDX-License-Identifier: MIT

public enum Parity {
    struct Exception {
        let command: String
        let reason: String
    }

    static let notForAIApps: [Exception] = [
        Exception(command: "settings set ai-access", reason: "An AI app must not give itself access."),
        Exception(command: "settings set ai-changes-protected", reason: "An AI app must not give itself more access."),
        Exception(command: "mcp", reason: "This is the connection itself."),
        Exception(command: "watch", reason: "It never ends, and a tool gives one answer. get_state reads the same."),
        Exception(command: "doctor", reason: "It is for Terminal, to find out why Tabtop does not run. get_state shows the problems of a running Tabtop."),
        Exception(command: "list", reason: "It is for Terminal, to check what macOS lets it see while Tabtop is not running."),
        Exception(command: "restore", reason: "It puts windows back after a crash and refuses to run while Tabtop runs."),
        Exception(command: "bench", reason: "It is a developer's test that needs Tabtop to be quit."),
        Exception(command: "parktest", reason: "It is a developer's test that needs Tabtop to be quit."),
        Exception(command: "completions", reason: "It prints a script for zsh."),
        Exception(command: "reference", reason: "It prints the README's command list. The tools describe themselves."),
    ]

    static func isLeftToThePerson(setting name: String) -> Bool { notForAIApps.contains { $0.command == "settings set \(name)" } }
}

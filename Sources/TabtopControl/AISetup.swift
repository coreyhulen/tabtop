import Foundation

public enum AISetup {
    public static func claudeCode(command: String) -> String {
        "claude mcp add --scope user --transport stdio tabtop -- '\(command.replacingOccurrences(of: "'", with: "'\\''"))' mcp"
    }

    public static func claudeDesktop(command: String) -> String {
        JSONValue.object(["mcpServers": ["tabtop": ["command": .string(command), "args": ["mcp"]]]]).text(pretty: true)
    }

    public static func guide(command: String) -> String {
        """
        Claude Code: run this once in Terminal.

        \(claudeCode(command: command))

        Claude Desktop: open Settings > Developer > Edit Config, and add this to the file.
        If the file already has "mcpServers", add only the "tabtop" part to it.
        Then quit Claude completely and open it again.

        \(claudeDesktop(command: command))
        """
    }

    public static func version(of command: URL) -> String {
        let info = command.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Info.plist")
        return NSDictionary(contentsOf: info)?["CFBundleShortVersionString"] as? String ?? "development"
    }
}

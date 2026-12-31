// SPDX-License-Identifier: MIT

public enum SettingsSection: String, CaseIterable {
    case general, layout, shortcuts, ai, about

    public var title: String { self == .ai ? "AI" : rawValue.capitalized }
}

public enum AppLink: String, CaseIterable {
    case accessibility, automation, loginItems = "login-items"
    case claudeCode = "claude-code", claudeDesktop = "claude-desktop", chatGPT = "chatgpt", codex
    case grokBuild = "grok-build", grokBuildWindow = "grok-build-window", grokBot = "grok-bot", mcp

    public var address: String {
        switch self {
        case .accessibility: return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        case .automation: return "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation"
        case .loginItems: return "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
        case .claudeCode: return "https://code.claude.com/docs/en/mcp"
        case .claudeDesktop: return "https://modelcontextprotocol.io/docs/develop/connect-local-servers"
        case .chatGPT, .codex: return "https://learn.chatgpt.com/docs/extend/mcp"
        case .grokBuild: return "https://docs.grok.com/build/features/mcp-servers"
        case .grokBuildWindow: return "https://docs.grok.com/build/agents-window/mcp"
        case .grokBot: return "https://docs.grok.com/grok-bot/approvals-security-and-privacy"
        case .mcp: return "https://modelcontextprotocol.io/"
        }
    }

    public var title: String {
        switch self {
        case .accessibility: return "the Accessibility pane in System Settings"
        case .automation: return "the Automation pane in System Settings"
        case .loginItems: return "the Login Items pane in System Settings"
        case .claudeCode: return "the Claude Code page about MCP"
        case .claudeDesktop: return "the page about local servers in Claude Desktop"
        case .chatGPT: return "the ChatGPT page about MCP"
        case .codex: return "the Codex page about MCP"
        case .grokBuild: return "the Grok Build page about MCP"
        case .grokBuildWindow: return "the Grok Build page about MCP in the Agents Window"
        case .grokBot: return "the Grok Bot page about access to your Mac"
        case .mcp: return "the MCP website"
        }
    }
}

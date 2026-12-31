# AI apps

AI apps can read and arrange your tabs over MCP. The app starts `tabtop mcp` itself, which talks to Tabtop through the
same socket as the command. Settings > AI shows the steps for each app, with something to copy, how to check it and how to
remove it. It also shows when each app last connected. `tabtop ai setup <app>` prints the same steps:

| App | Command for its steps |
| --- | --- |
| Claude Code | `tabtop ai setup claude-code` |
| Claude Desktop | `tabtop ai setup claude-desktop` |
| ChatGPT for Mac | `tabtop ai setup chatgpt` |
| Codex | `tabtop ai setup codex` |
| Grok Build | `tabtop ai setup grok-build` |
| Grok Bot | `tabtop ai setup grok-bot` |
| Any other app that runs local MCP servers | `tabtop ai setup other` |

- Tabtop never edits another app's settings. The steps hold the place Tabtop is in, so do them again if you move it.
- ChatGPT on the web and Grok Bot run in the cloud, so they cannot connect. Grok Bot can run the `tabtop` command on your Mac
  instead, if you let it. That has none of the limits below, no undo list, and reaches far beyond Tabtop.
- ChatGPT and Codex share one setup and use the same name, so Tabtop cannot tell which of them connected.
- `get_state` reads the setup. `apply_layout` arranges tabs and windows in one step: all of it happens or none, and
  `dry_run` shows the result first. The other tools change one thing each. `undo` goes back up to 20 changes.
- An AI app sees app names, tab names, rules and window places. Window titles and the web pages you chose for Chrome windows are left out until you turn on “Share window
  titles with AI apps”. It never sees what is in a window.
- It can open apps, Settings, the layout editor and the pages Tabtop links to. It cannot quit other apps, close windows, type, run commands or
  change macOS settings.
- Shortcuts, web pages for Chrome windows, open at login, sharing titles, showing names in recordings, replacing the whole setup, installing the command,
  quitting Tabtop, undoing past your own changes and undoing what you did in the layout editor are refused until you turn on
  “Let AI apps change these”. An AI app can never change that switch, or
  the one that turns AI access on.
- Settings > AI lists recent changes, each with Undo. `tabtop ai changes` and `tabtop ai undo` do the same. Undo stops if
  you changed something since, so that it does not lose that.
- Names and titles are data from other programs. They are shortened, and invisible characters are removed.
- The server is written by hand and adds no dependency. It speaks MCP 2026-07-28, 2025-11-25, 2025-06-18 and 2024-11-05.

Every tool is in [Commands and MCP tools](commands.md#mcp-tools). [Back to Tabtop](../README.md)

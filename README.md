# tabtop

A Mac workspace manager whose workspaces look and act like Chrome tabs.

## Run it

    scripts/build-app.sh
    open dist/Tabtop.app

Quit AeroSpace first. Tabtop asks for Accessibility permission once, then starts by itself.
Quit from the menu bar icon, or right-click an empty part of the strip. Every window goes back.

If Tabtop is force quit, open it again and it recovers your windows. Without opening it:

    .build/release/tabtop restore

## Shortcuts

| Keys | Action |
| --- | --- |
| Ctrl-Cmd-1 to 8 | Go to tab |
| Ctrl-Cmd-9 | Other when it shows, else the last tab |
| Ctrl-Opt-Cmd-Right / Left | Next / previous tab |
| Ctrl-Cmd-T | New tab |
| Ctrl-Cmd-W | Close tab |
| Ctrl-Shift-Cmd-T | Reopen closed tab |
| Ctrl-Shift-Cmd-PageDown / PageUp | Move tab right / left |
| Ctrl-Opt-Cmd-1 to 8 | Send the focused window to a tab |
| Ctrl-Cmd-Return | Maximize the window in the tab, or put it back |
| Ctrl-Cmd-P | Float the window, or put it back in its slot |
| Ctrl-Cmd-L | Next layout: even columns, wide plus two, grid, free |
| Ctrl-Cmd-E | Even out sizes |
| Ctrl-Cmd-arrows | Focus the window on that side; up and down cycle a stack |
| Ctrl-Shift-Cmd-arrows | Swap with the window on that side |
| Ctrl-Opt-Cmd-D | Show or hide the desktop |

They act on the display that holds the focused window. Change them in Settings > Shortcuts.

## Layouts

Each tab has its own layout, even columns unless you change it by right-clicking the tab. Free leaves windows
where you put them.

- Drag a border to resize neighbors. Drag a window onto another to swap them. Anywhere else, it snaps back.
- Gaps go between windows and around the outside. A maximized window has none.
- Windows beyond the last slot stack behind one another in the slot you used last.
- Windows that cannot be resized, dialogs and Finder are never tiled.
- A window that refuses to get smaller keeps its size, and the others share what is left.

## Floating windows

Right-click a tab for "Float This Window", or check it under "Float" in the Windows list. "Always Float" is a rule, separate
from the tab an app is assigned to. It remembers the window's last place and size in that tab. Tiling such a
window by hand lasts until it closes.

A floating window takes no space in the layout. The tiled windows fill the tab without it. It comes to the front when
it opens, when you float it, and once each time its tab is shown. After that it behaves like any other window, so
clicking a tiled window can cover it. To bring it back, pick it under "Bring to Front" in the tab menu's Windows list.
If it belongs to the same app as the window you used last, it stays behind that window when the tab is shown.

## Dragging windows

- Onto a tab: moves the window there. You stay where you are. It changes no rule.
- Between two tabs: makes a tab for it there. A line shows the place, in the group's color if it will join a group.
- Onto +: makes a tab for it at the end. Onto Other: Tabtop stops arranging it.
- A floating window held near the top of the tab, or over the strip, for a third of a second shows where it will
  go in the layout. Release to put it there.

Esc does not cancel a drag, because Tabtop does not watch the keyboard. Drag away from the target instead.

## Where windows open

The first rule that fits decides:

1. A title rule: windows of an app whose title contains some text.
2. A window rule: "Google Chrome, window 2". A new window takes the lowest free number. Closing a window
   frees its number, and no other window is renumbered or moved.
3. An all-windows rule for the app.
4. An app that has only window rules opens further windows in the current tab.
5. Apps with no rule open in Other, at the right end of the strip. Other shows only while it holds a window.

Other works as if Tabtop were not there. Its windows have no layout, no menu and no floating. Tabtop only hides
and shows them, and moves a window down when its title bar is under the strip.

Finder opens on the current tab and floats. Moving a window by hand changes only that window.

Window rules are exact while an app keeps running, even if Tabtop restarts. When the app or the Mac restarts,
macOS gives windows new numbers, so matching is best effort: same title, then same size and place, then order.
Tabtop waits about a second after such an app launches, so its windows are matched together.

## Tab groups

Right-click a tab for "Add Tab to New Group" or "Add Tab to Group". A group has a name, a color and a line along its
tabs. Without a name it shows a dot, or its icon if you picked one.

- Click the chip to close or open the group. Closed, it shows how many tabs are inside. Closing the group you are in
  goes to the nearest tab outside it. If there is none, the group stays open.
- Anything that switches to a tab in a closed group opens the group.
- Drag tabs in and out, or drag the chip to move the whole group. A group's only tab takes the group with it. Use
  "Remove from Group" to take it out.
- A window dropped on a closed group goes to the tab you last used in it.
- Tabs and groups take an icon and a color from their right-click menus. "More Icons…" searches all of Apple's symbols
  and emoji. "Custom Color…" opens the macOS color panel, and the strip follows as you pick. The last six custom colors
  stay in the menu. Where a color would be hard to see on the strip, its lines and icons are drawn darker or lighter.
- Right-click the chip to rename, color, move, ungroup or close the group. Closing moves its windows to the nearest tab
  outside it. No app quits.
- Shortcuts count and visit only the tabs you can see. The new tab shortcut adds to the group you are in. The + button
  never does.

## Settings

The gear at the right end of the strip. General, Layout (for new tabs), Apps (every rule), Shortcuts, AI and About.
Settings are saved in `tabs.json` with everything else.

### Backup

Settings > General has Export and Import. `tabtop config export` and `config import` do the same, and so do the MCP tools
`export_setup` and `import_setup`.

- The file holds tabs, groups, icons, colors, layouts, app rules, shortcuts and settings, including the text you typed in
  title rules. It never holds window titles, window places or the switches for AI apps.
- Import checks the whole file first and shows what would be added, changed and removed, and what does not fit this Mac. A
  file that is damaged, from a newer version or not a Tabtop setup changes nothing.
- The setup it replaces is saved in `Backups` in Tabtop's folder, which keeps the last five. Undo Import goes back to it
  until Tabtop restarts. If something changed since, it asks before that is lost.
- No window is lost. Windows of a tab that disappears go to another tab or to Other.
- A file never turns on anything for AI apps.

## Tab names

A tab is named after its apps until you rename it. Clear the name to go back to app names.

## Command line

`tabtop` does everything the app can do, in the running app, at once. To install it, press Install Command in
Settings > General, or run `dist/Tabtop.app/Contents/Helpers/tabtop install-cli`. Either one makes a single link in a
folder on your PATH, and replaces nothing. For zsh completion, add this to `~/.zshrc` after `compinit`:

    source <(tabtop completions zsh)

Examples:

    tabtop window frame 1234 --at top-right --width 40% --height 50%
    tabtop tab new "Email" --color blue --icon envelope.fill
    tabtop app assign Mail Email
    tabtop layout set Email wide-plus-two
    tabtop window send current 3
    tabtop config export > tabtop.json
    tabtop watch

- Name a tab by number (`3`, or `2:3` for tab 3 on display 2), name, id or the start of its id, or say `current`, `last`
  or `other`. `id:` and `name:` settle a clash. Numbers count every tab, also those in closed groups. A name that fits
  several tabs lists them and changes nothing.
- Leave the tab, group or window out to use the current one.
- Commands leave the keyboard focus where it is, except `select`, `next`, `previous`, `reopen`, `focus`, `open` and
  anything with `--select`. macOS moves the focus when a command hides the window that had it.
- `--json` prints the result as JSON. Names of fields stay the same, and new ones may be added. Errors print
  `{"error": {"code", "message"}}` to standard error.
- `layout apply` takes what the MCP tool `apply_layout` takes:
  `{"tabs": [{"name": "Mail", "apps": ["Mail"]}, {"tab": 1, "layout": "grid", "windows": [12, 34]}]}`.
- Exit codes: 0 done, 1 something failed, 2 bad command or no such thing, 3 Tabtop is not running, 4 refused.
- While Tabtop waits for permission or for AeroSpace to quit, only `quit`, `open-link` and `install-cli` work.
- While Tabtop is not running, `list`, `get` and `config export` show what it saved last. Nothing can be changed.
- `watch` prints `{"changed": [...], "state": {...}}` after each change. It never contains window titles.
- Only `window list --titles` shows window titles.
- `window frame` measures from the top left corner of the tab area, below the strip. It refuses places where the title bar
  would be out of reach, and tiled windows.
- `config export` leaves out the three AI switches, so that a config can never give AI apps more access.
- `config import` checks the whole file first. A config with an unknown icon, color or tab changes nothing. Parts that
  are left out stay as they are.

The command reaches the app through a socket in Tabtop's folder that only your user can open. There is no network port.

## AI apps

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
- An AI app sees app names, tab names, rules and window places. Window titles are left out until you turn on “Share window
  titles with AI apps”. It never sees what is in a window.
- It can open apps, Settings and the pages Tabtop links to. It cannot quit other apps, close windows, type, run commands or
  change macOS settings.
- Shortcuts, open at login, sharing titles, replacing the whole setup, installing the command, quitting Tabtop and undoing
  past your own changes are refused until you turn on “Let AI apps change these”. An AI app can never change that switch, or
  the one that turns AI access on.
- Settings > AI lists recent changes, each with Undo. `tabtop ai changes` and `tabtop ai undo` do the same. Undo stops if
  you changed something since, so that it does not lose that.
- Names and titles are data from other programs. They are shortened, and invisible characters are removed.
- The server is written by hand and adds no dependency. It speaks MCP 2026-07-28, 2025-11-25, 2025-06-18 and 2024-11-05.

## Every command

<!-- commands -->
### tabtop tab

Make, change, move and close tabs.

- `tabtop tab list`: List the tabs on every display.
- `tabtop tab new [name] [--display <display>] [--after <after>] [--group <group>] [--color <color>] [--icon <icon>] [--select]`: Make a tab. It stays in the background unless you add --select.
- `tabtop tab select <tab>`: Switch to a tab.
- `tabtop tab next`: Switch to the next tab.
- `tabtop tab previous`: Switch to the previous tab.
- `tabtop tab close [tab]`: Close a tab. Its windows move to the nearest tab, and no app quits.
- `tabtop tab close-others [tab]`: Close every other tab on the display.
- `tabtop tab close-right [tab]`: Close the tabs to the right.
- `tabtop tab reopen`: Reopen the tab closed last, and switch to it.
- `tabtop tab rename [tab] <name>`: Rename a tab.
- `tabtop tab use-app-names [tab]`: Name a tab after its apps again.
- `tabtop tab color [tab] <color>`: Set a tab's color.
- `tabtop tab icon [tab] <icon>`: Set a tab's icon.
- `tabtop tab move [tab] <position> [--group <group>]`: Move a tab along the strip.
- `tabtop tab duplicate [tab] [--select]`: Make another tab with the same name, color and icon.
- `tabtop tab send [tab] <display>`: Send a tab to another display.

### tabtop group

Make and change tab groups.

- `tabtop group list`: List the tab groups.
- `tabtop group new [tab] [--name <name>] [--color <color>] [--icon <icon>]`: Put a tab in a new group.
- `tabtop group add [tab] <group>`: Add a tab to a group.
- `tabtop group remove [tab]`: Take a tab out of its group.
- `tabtop group new-tab [group] [--select]`: Make a tab in a group.
- `tabtop group rename [group] <name>`: Rename a group. An empty name removes it.
- `tabtop group color [group] <color>`: Set a group's color.
- `tabtop group icon [group] <icon>`: Set a group's icon.
- `tabtop group collapse [group]`: Close a group's tabs up behind its label.
- `tabtop group expand [group]`: Show a group's tabs.
- `tabtop group move [group] <position>`: Move a group along the strip.
- `tabtop group send [group] <display>`: Send a group to another display.
- `tabtop group ungroup [group]`: Remove a group and keep its tabs.
- `tabtop group close [group]`: Close a group and its tabs. Windows move to the nearest tab, and no app quits.

### tabtop window

Move, focus, float and tile windows.

- `tabtop window list [--tab <tab>] [--titles]`: List the windows Tabtop manages.
- `tabtop window focus <window>`: Focus a window, or the one on that side of the current window.
- `tabtop window swap <side>`: Swap the current window with the one on that side.
- `tabtop window send [window] <tab>`: Send a window to a tab. You stay where you are.
- `tabtop window new-tab [window] [--position <position>] [--group <group>] [--display <display>]`: Send a window to a new tab.
- `tabtop window float [window]`: Float a window above the layout.
- `tabtop window tile [window] [--slot <slot>]`: Put a window in the layout.
- `tabtop window frame <window> [--x <x>] [--y <y>] [--width <width>] [--height <height>] [--at <at>]`: Set a floating window's position and size, in points from the tab area's top left corner or in percent.
- `tabtop window maximize [window]`: Fill the tab with a window.
- `tabtop window unmaximize [window]`: Put a maximized window back.
- `tabtop window always-float [window] <value>`: Make a rule that floats this window.

### tabtop layout

Change how a tab arranges its windows.

- `tabtop layout get [tab]`: Show a tab's layout.
- `tabtop layout set [tab] <layout>`: Set a tab's layout.
- `tabtop layout next [tab]`: Switch a tab to the next layout.
- `tabtop layout even [tab]`: Even out a tab's sizes.
- `tabtop layout gap [tab] <points>`: Set the gap around a tab's windows.
- `tabtop layout widths <widths>... [--tab <tab>]`: Set the column widths, for example 50 25 25.
- `tabtop layout heights <heights>... --column <column> [--tab <tab>]`: Set the row heights in one column, for example 60 40.
- `tabtop layout order <windows>... [--tab <tab>]`: Tile windows in this order, and bring them to the tab if needed.
- `tabtop layout apply <arrangement> [--dry-run]`: Arrange several tabs and windows in one step from JSON, or change nothing. The README shows an example.
- `tabtop layout new-windows [tab] <value>`: Choose what happens to new windows in a tab.
- `tabtop layout apply-defaults`: Use the new-tab layout and gap for every tab.

### tabtop app

Choose where apps open.

- `tabtop app list`: List the rules that decide where apps open.
- `tabtop app assign <app> [tab] [--number <number>] [--title <title>]`: Open all of an app's windows in a tab. With --number or --title, move that rule instead.
- `tabtop app assign-window <app> [tab] [--window <window>]`: Open one window of an app in a tab.
- `tabtop app title-rule <app> <text> [tab]`: Open an app's windows in a tab when their title contains some text.
- `tabtop app unassign <app> [--number <number>] [--title <title>]`: Remove an app's rule for all windows, or one rule with --number or --title.
- `tabtop app always-float <app> <value> [--number <number>] [--title <title>]`: Always float an app's windows.
- `tabtop app switch <app> <value>`: Switch to an app's tab when it opens. Off makes it stay put.
- `tabtop app open <app>`: Open an app in the current tab, as the picker in an empty tab does.
- `tabtop app installed [search]`: List the apps on this Mac that can be opened or assigned.

### tabtop icon

Find icons.

- `tabtop icon search <text>`: Find an icon for a tab or a group. Shows at most 50.

### tabtop desktop

Show or hide the desktop.

- `tabtop desktop show [display]`: Show the desktop.
- `tabtop desktop hide [display]`: Go back to the tab.
- `tabtop desktop toggle [display]`: Show the desktop, or go back to the tab.

### tabtop settings

Read and change settings.

- `tabtop settings list`: List every setting.
- `tabtop settings get <name>`: Show one setting.
- `tabtop settings set <name> <value>`: Change a setting.
- `tabtop settings open [section]`: Open the Settings window.
- `tabtop settings close`: Close the Settings window.

### tabtop shortcuts

Read and change keyboard shortcuts.

- `tabtop shortcuts list`: List every shortcut.
- `tabtop shortcuts set <action> <keys>`: Change a shortcut.
- `tabtop shortcuts clear <action>`: Remove a shortcut.
- `tabtop shortcuts reset`: Put every shortcut back to its default.

### tabtop config

Save or replace the whole setup.

- `tabtop config export`: Print tabs, groups, rules and settings as JSON. Add “> file” to save it.
- `tabtop config import <config> [--dry-run]`: Replace tabs, groups, rules and settings with a config. It is checked first, and a bad one changes nothing.
- `tabtop config undo-import [--force]`: Go back to the setup from before the last import. Works until Tabtop restarts.

### tabtop ai

Connect AI apps, and see or undo what they changed.

- `tabtop ai setup [app]`: Print how to connect an AI app. It changes nothing.
- `tabtop ai connections`: List when each AI app last connected.
- `tabtop ai changes`: List the last changes AI apps made, newest first.
- `tabtop ai undo [--steps <steps>] [--force]`: Undo the last changes AI apps made.

- `tabtop mcp`: Answer an AI app over MCP. The AI app starts this itself.
### Other commands

- `tabtop status`: Show whether Tabtop runs, and what it manages.
- `tabtop open-link <link>`: Open a macOS settings pane or a help page that Tabtop links to.
- `tabtop quit`: Quit Tabtop and put every window back.
- `tabtop watch`: Print one line of JSON after every change, until you press Ctrl-C.
- `tabtop doctor`: Check permission, displays and conflicts. Moves nothing.
- `tabtop list`: Count the windows Tabtop can manage, per app. Needs Accessibility permission. Moves nothing.
- `tabtop restore`: Bring windows back after a crash.
- `tabtop bench [--rounds <rounds>]`: Time tab switches with your open windows, then put every window back. Quit Tabtop first.
- `tabtop parktest`: Park every window in three places, report what still shows, then put every window back. Quit Tabtop first.
- `tabtop install-cli [--folder <folder>]`: Make a link to this command in a folder on your PATH. It never replaces a file.
- `tabtop completions <shell>`: Print a completion script.
- `tabtop reference`: Print this command reference as Markdown.

### MCP tools

What AI apps can use. Several take an `operation`.

- `get_state`: Look at the windows and tabs. Same as `tabtop tab list`, `tabtop group list`, `tabtop window list`, `tabtop layout get`, `tabtop app list`, `tabtop settings list`, `tabtop settings get`, `tabtop shortcuts list`, `tabtop ai changes`, `tabtop status`.
- `look_up`: Look something up. Same as `tabtop app installed`, `tabtop icon search`, `tabtop ai connections`, `tabtop ai setup`.
- `apply_layout`: Arrange tabs and windows. Same as `tabtop layout apply`.
- `edit_tabs`: Make and change tabs. Operations: `new`, `select`, `next`, `previous`, `rename`, `use_app_names`, `color`, `icon`, `move`, `duplicate`, `send`, `reopen`. Same as `tabtop tab new`, `tabtop tab select`, `tabtop tab next`, `tabtop tab previous`, `tabtop tab rename`, `tabtop tab use-app-names`, `tabtop tab color`, `tabtop tab icon`, `tabtop tab move`, `tabtop tab duplicate`, `tabtop tab send`, `tabtop tab reopen`.
- `close_tabs`: Close tabs. Operations: `tab_close`, `tab_close_others`, `tab_close_right`, `group_close`. Same as `tabtop tab close`, `tabtop tab close-others`, `tabtop tab close-right`, `tabtop group close`.
- `edit_groups`: Make and change tab groups. Operations: `new`, `add`, `remove`, `new_tab`, `rename`, `color`, `icon`, `collapse`, `expand`, `move`, `send`, `ungroup`. Same as `tabtop group new`, `tabtop group add`, `tabtop group remove`, `tabtop group new-tab`, `tabtop group rename`, `tabtop group color`, `tabtop group icon`, `tabtop group collapse`, `tabtop group expand`, `tabtop group move`, `tabtop group send`, `tabtop group ungroup`.
- `edit_windows`: Move and arrange windows. Operations: `focus`, `swap`, `send`, `new_tab`, `float`, `tile`, `maximize`, `unmaximize`, `frame`. Same as `tabtop window focus`, `tabtop window swap`, `tabtop window send`, `tabtop window new-tab`, `tabtop window float`, `tabtop window tile`, `tabtop window maximize`, `tabtop window unmaximize`, `tabtop window frame`.
- `edit_layout`: Change a tab's layout. Operations: `set`, `next`, `order`, `even`, `gap`, `widths`, `heights`, `new_windows`, `apply_defaults`. Same as `tabtop layout set`, `tabtop layout next`, `tabtop layout order`, `tabtop layout even`, `tabtop layout gap`, `tabtop layout widths`, `tabtop layout heights`, `tabtop layout new-windows`, `tabtop layout apply-defaults`.
- `edit_app_rules`: Choose where apps open. Operations: `app_assign`, `app_assign_window`, `app_title_rule`, `app_always_float`, `app_switch`, `app_unassign`, `window_always_float`. Same as `tabtop app assign`, `tabtop app assign-window`, `tabtop app title-rule`, `tabtop app always-float`, `tabtop app switch`, `tabtop app unassign`, `tabtop window always-float`.
- `show_desktop`: Show or hide the desktop. Operations: `show`, `hide`, `toggle`. Same as `tabtop desktop show`, `tabtop desktop hide`, `tabtop desktop toggle`.
- `change_settings`: Change a setting. Same as `tabtop settings set`.
- `change_shortcuts`: Change keyboard shortcuts. Operations: `set`, `clear`, `reset`. Same as `tabtop shortcuts set`, `tabtop shortcuts clear`, `tabtop shortcuts reset`.
- `export_setup`: Read the whole setup. Same as `tabtop config export`.
- `import_setup`: Replace the whole setup. Same as `tabtop config import`.
- `undo_import`: Undo the last import. Same as `tabtop config undo-import`.
- `open_things`: Open apps, Settings and links. Operations: `app_open`, `settings_open`, `settings_close`, `open_link`. Same as `tabtop app open`, `tabtop settings open`, `tabtop settings close`, `tabtop open-link`.
- `install_command`: Install the tabtop command. Same as `tabtop install-cli`.
- `quit_tabtop`: Quit Tabtop. Same as `tabtop quit`.
- `undo`: Undo AI changes. Same as `tabtop ai undo`.
<!-- end of commands -->

## Layout

- `TileCore`: tabs, rules, focus, dragging, settings, display changes, parking and recovery. Plain types, no window calls.
  `Desk` decides what should happen and returns a `Plan`. Every change goes through one list, `Action`.
- `TabtopControl`: the commands, their help, and the socket. A test fails if an `Action` has no command,
  no MCP tool, no help or no entry here. It also holds the MCP server, import and export.
- `TileEngine`: Accessibility calls, one thread per app, so a hung app only delays itself.
- `TabtopUI`: strip, menus, shortcuts, app picker, and `WindowManager`, which carries out plans.
- `TabtopApp`: starts the app.
- `tabtop`: the command. `doctor` and `list` move nothing. `bench` and `parktest` move your
  windows for a few seconds and put them back. Quit AeroSpace and Tabtop before those two.

## Design rules

- Window positions are saved to disk before anything moves.
- `Desk` is used only on the main thread. App threads report back to it. Each move carries a version,
  so a late answer to an old move is ignored.
- A newer switch cancels moves that have not been sent. Those windows stay "unknown" and are sent again.
- Corrections and refocusing are limited per period, so Tabtop never fights an app forever.
- Parked windows leave a line 1 point wide and up to about 52 points tall, because macOS keeps a title bar's
  height on screen.

## Files

`~/Library/Application Support/Tabtop/` holds `tabs.json` (tabs, rules, window places) and
`journal.json` (where windows go back to). `ai-apps.json` holds which AI apps connected and when, and
`Backups` holds the last five setups an import replaced. While Tabtop runs, `control.sock` is there too. Window titles are never saved or logged. For window rules, a
salted hash of the title is saved.

Switch timings: `log stream --info --predicate 'subsystem == "com.coreyhulen.tabtop"'`

It uses one private macOS call, `_AXUIElementGetWindow`, to identify windows.

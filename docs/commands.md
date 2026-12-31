# Commands and MCP tools

The same list as `tabtop reference`. `tabtop <command> --help` explains one command.
[Command line](command-line.md) shows how to name tabs and windows. [Back to Tabtop](../README.md)

<!-- commands -->
### tabtop tab

Make, change, move and close tabs.

- `tabtop tab list`: List the tabs on every display.
- `tabtop tab new [name] [--display <display>] [--after <after>] [--group <group>] [--icon <icon>] [--select]`: Make a tab. It stays in the background unless you add --select.
- `tabtop tab select <tab>`: Switch to a tab.
- `tabtop tab next`: Switch to the next tab, through the tabs of every group.
- `tabtop tab previous`: Switch to the previous tab, through the tabs of every group.
- `tabtop tab close [tab]`: Close a tab. Its windows move to the nearest tab, and no app quits.
- `tabtop tab close-others [tab]`: Close every other tab on the display.
- `tabtop tab close-right [tab]`: Close the tabs to the right in the same group, or the ones in no group.
- `tabtop tab reopen`: Reopen the tab closed last, and switch to it.
- `tabtop tab rename [tab] <name>`: Rename a tab.
- `tabtop tab use-app-names [tab]`: Name a tab after its apps again.
- `tabtop tab icon [tab] <icon>`: Set a tab's icon.
- `tabtop tab move [tab] <position> [--group <group>]`: Move a tab along its row, or into a group.
- `tabtop tab duplicate [tab] [--select]`: Make another tab with the same name and icon.
- `tabtop tab send [tab] <display>`: Send a tab to another display.

### tabtop group

Make and change tab groups.

- `tabtop group list`: List the tab groups.
- `tabtop group new [tab] [--name <name>] [--icon <icon>]`: Put a tab in a new group. It gets a random emoji unless you add --icon.
- `tabtop group new-with-tab [--name <name>] [--icon <icon>] [--display <display>] [--select]`: Make a tab in a new group. The group gets a random emoji unless you add --icon.
- `tabtop group add [tab] <group>`: Add a tab to a group.
- `tabtop group remove [tab]`: Take a tab out of its group.
- `tabtop group new-tab [group] [--select]`: Make a tab in a group.
- `tabtop group rename [group] <name>`: Rename a group. An empty name removes it.
- `tabtop group icon [group] <icon>`: Set a group's icon.
- `tabtop group select [group] [--number <number>]`: Switch to the first tab in a group, or to the one you number.
- `tabtop group move [group] <position>`: Move a group along the top row.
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
- `tabtop window fill [window]`: Fill the screen with a window and hide the strip, without macOS full screen.
- `tabtop window unfill [window]`: Put a window that fills the screen back.
- `tabtop window always-float [window] <value>`: Make a rule that floats this window.

### tabtop layout

Change how a tab arranges its windows.

- `tabtop layout get [tab]`: Show a tab's layout.
- `tabtop layout set [tab] <layout>`: Set a tab's layout.
- `tabtop layout edit [tab]`: Open the layout editor for a tab.
- `tabtop layout close-editor`: Close the layout editor.
- `tabtop layout undo`: Undo the last change made in the open layout editor.
- `tabtop layout next [tab]`: Switch a tab to the next layout.
- `tabtop layout even [tab]`: Even out a tab's sizes.
- `tabtop layout gap [tab] <points>`: Set the gap around a tab's windows.
- `tabtop layout widths <widths>... [--tab <tab>]`: Set the column widths, for example 50 25 25. Give one for each column, also when some areas are empty.
- `tabtop layout heights <heights>... --column <column> [--tab <tab>]`: Set the row heights in one column, for example 60 40. Give one for each row now, or for each row of the full layout.
- `tabtop layout order <windows>... [--tab <tab>]`: Tile windows in this order, and bring them to the tab if needed.
- `tabtop layout apply <arrangement> [--dry-run]`: Arrange several tabs and windows in one step from JSON, or change nothing. docs/command-line.md shows an example.
- `tabtop layout new-windows [tab] <value>`: Choose what happens to new windows in a tab.
- `tabtop layout apply-defaults`: Use the new-tab layout and gap for every tab.

### tabtop app

Choose where apps open.

- `tabtop app list`: List the rules that decide where apps open.
- `tabtop app assign <app> [tab] [--number <number>] [--title <title>] [--area <area>]`: Open all of an app's windows in a tab. With --number, only the first, second or later window it opens. With --title, move that rule.
- `tabtop app assign-window <app> [tab] [--window <window>] [--number <number>] [--area <area>]`: Open one window of an app in a tab.
- `tabtop app area <app> <area> [--number <number>] [--title <title>]`: Choose the area where one window of an app, or windows with a title, open in their tab.
- `tabtop app title-rule <app> <text> [tab] [--area <area>]`: Open an app's windows in a tab when their title contains some text.
- `tabtop app unassign <app> [--number <number>] [--title <title>]`: Remove an app's rule for all windows, or one rule with --number or --title.
- `tabtop app always-float <app> <value> [--number <number>] [--title <title>]`: Always float an app's windows.
- `tabtop app switch <app> <value>`: Switch to an app's tab when it opens. Off makes it stay put.
- `tabtop app open-after-restart <app> <value>`: Offer to open an app in its tab after the Mac restarts. The app needs a tab first.
- `tabtop app pages <app> <number> [page]... [--clear]`: Choose the web pages that one numbered window of Google Chrome opens with after a restart. They replace those chosen before.
- `tabtop app open-chosen`: Open the apps that are set to open after a restart, each in its tab, with a new window for each numbered window that does not come back. Apps that are open already stay as they are.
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

### tabtop update

Look for a newer Tabtop and install it.

- `tabtop update status`: Show whether a newer Tabtop is known. It does not go online.
- `tabtop update check`: Ask GitHub for the latest version. “tabtop update status” shows the answer.
- `tabtop update install`: Install the version that “update check” found. Tabtop puts every window back and restarts.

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
- `look_up`: Look something up. Same as `tabtop app installed`, `tabtop icon search`, `tabtop ai connections`, `tabtop ai setup`, `tabtop update status`.
- `apply_layout`: Arrange tabs and windows. Same as `tabtop layout apply`.
- `edit_tabs`: Make and change tabs. Operations: `new`, `select`, `next`, `previous`, `rename`, `use_app_names`, `icon`, `move`, `duplicate`, `send`, `reopen`. Same as `tabtop tab new`, `tabtop tab select`, `tabtop tab next`, `tabtop tab previous`, `tabtop tab rename`, `tabtop tab use-app-names`, `tabtop tab icon`, `tabtop tab move`, `tabtop tab duplicate`, `tabtop tab send`, `tabtop tab reopen`.
- `close_tabs`: Close tabs. Operations: `tab_close`, `tab_close_others`, `tab_close_right`, `group_close`. Same as `tabtop tab close`, `tabtop tab close-others`, `tabtop tab close-right`, `tabtop group close`.
- `edit_groups`: Make and change tab groups. Operations: `new`, `new_with_tab`, `add`, `remove`, `new_tab`, `rename`, `icon`, `select`, `move`, `send`, `ungroup`. Same as `tabtop group new`, `tabtop group new-with-tab`, `tabtop group add`, `tabtop group remove`, `tabtop group new-tab`, `tabtop group rename`, `tabtop group icon`, `tabtop group select`, `tabtop group move`, `tabtop group send`, `tabtop group ungroup`.
- `edit_windows`: Move and arrange windows. Operations: `focus`, `swap`, `send`, `new_tab`, `float`, `tile`, `maximize`, `unmaximize`, `fill`, `unfill`, `frame`. Same as `tabtop window focus`, `tabtop window swap`, `tabtop window send`, `tabtop window new-tab`, `tabtop window float`, `tabtop window tile`, `tabtop window maximize`, `tabtop window unmaximize`, `tabtop window fill`, `tabtop window unfill`, `tabtop window frame`.
- `edit_layout`: Change a tab's layout. Operations: `set`, `next`, `order`, `even`, `gap`, `widths`, `heights`, `new_windows`, `apply_defaults`. Same as `tabtop layout set`, `tabtop layout next`, `tabtop layout order`, `tabtop layout even`, `tabtop layout gap`, `tabtop layout widths`, `tabtop layout heights`, `tabtop layout new-windows`, `tabtop layout apply-defaults`.
- `edit_app_rules`: Choose where apps open. Operations: `app_assign`, `app_assign_window`, `app_area`, `app_title_rule`, `app_always_float`, `app_switch`, `app_open_after_restart`, `app_pages`, `app_unassign`, `window_always_float`. Same as `tabtop app assign`, `tabtop app assign-window`, `tabtop app area`, `tabtop app title-rule`, `tabtop app always-float`, `tabtop app switch`, `tabtop app open-after-restart`, `tabtop app pages`, `tabtop app unassign`, `tabtop window always-float`.
- `show_desktop`: Show or hide the desktop. Operations: `show`, `hide`, `toggle`. Same as `tabtop desktop show`, `tabtop desktop hide`, `tabtop desktop toggle`.
- `change_settings`: Change a setting. Same as `tabtop settings set`.
- `change_shortcuts`: Change keyboard shortcuts. Operations: `set`, `clear`, `reset`. Same as `tabtop shortcuts set`, `tabtop shortcuts clear`, `tabtop shortcuts reset`.
- `export_setup`: Read the whole setup. Same as `tabtop config export`.
- `import_setup`: Replace the whole setup. Same as `tabtop config import`.
- `undo_import`: Undo the last import. Same as `tabtop config undo-import`.
- `undo_layout_edit`: Undo a change in the layout editor. Same as `tabtop layout undo`.
- `open_things`: Open apps, Settings, the layout editor and links. Operations: `app_open`, `app_open_chosen`, `settings_open`, `settings_close`, `layout_edit`, `layout_close_editor`, `open_link`. Same as `tabtop app open`, `tabtop app open-chosen`, `tabtop settings open`, `tabtop settings close`, `tabtop layout edit`, `tabtop layout close-editor`, `tabtop open-link`.
- `install_command`: Install the tabtop command. Same as `tabtop install-cli`.
- `check_for_updates`: Check for a new Tabtop. Same as `tabtop update check`.
- `install_update`: Update Tabtop. Same as `tabtop update install`.
- `quit_tabtop`: Quit Tabtop. Same as `tabtop quit`.
- `undo`: Undo AI changes. Same as `tabtop ai undo`.
<!-- end of commands -->

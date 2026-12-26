# Command line

`tabtop` does everything the app can do, in the running app, at once. To install it, press Install Command in
Settings > General, or run `dist/Tabtop.app/Contents/Helpers/tabtop install-cli`. Either one makes a single link in a
folder on your PATH, and replaces nothing. Homebrew makes the link when it installs Tabtop. Settings shows whether it is installed. If the name is taken, also by another
copy of Tabtop, it says by what and how to change that. To remove the command, delete the link. For zsh completion, add this to `~/.zshrc` after `compinit`:

    source <(tabtop completions zsh)

Examples:

    tabtop window frame 1234 --at top-right --width 40% --height 50%
    tabtop tab new "Email" --icon envelope.fill
    tabtop app assign Mail Email
    tabtop app assign "Google Chrome" Work --number 2 --area right
    tabtop layout set Email 33-67
    tabtop layout order 12 34+56 --tab Email
    tabtop layout edit Email
    tabtop window send current 3
    tabtop config export > tabtop.json
    tabtop watch

- Name a tab by number (`3`, or `2:3` for tab 3 on display 2), name, id or the start of its id, or say `current`, `last`
  or `other`. `id:` and `name:` settle a clash. Numbers count every tab on the display from left to right, also those in groups that are not showing, as in `tab list`. A name that fits
  several tabs lists them and changes nothing.
- Leave the tab, group or window out to use the current one.
- Commands leave the keyboard focus where it is, except `select`, `next`, `previous`, `reopen`, `focus`, `open` and
  anything with `--select`. macOS moves the focus when a command hides the window that had it.
- `--json` prints the result as JSON. Names of fields stay the same, and new ones may be added. Errors print
  `{"error": {"code", "message"}}` to standard error.
- `layout apply` takes what the MCP tool `apply_layout` takes:
  `{"tabs": [{"name": "Mail", "apps": ["Mail"]}, {"tab": 1, "layout": "grid", "windows": [12, 34]}]}`.
  In `windows`, a list such as `[12, [34, 56]]` stacks windows in one place. `layout order` writes that as `12 34+56`.
  To leave an area empty, write `[]` in `windows`, or `empty` in `layout order`.
- `layout edit` opens the layout editor for a tab. `layout undo` takes back the last change made in it.
- Exit codes: 0 done, 1 something failed, 2 bad command or no such thing, 3 Tabtop is not running, 4 refused.
- While Tabtop waits for permission or for AeroSpace to quit, only `quit`, `open-link` and `install-cli` work.
- While Tabtop is not running, `list`, `get` and `config export` show what it saved last. Nothing can be changed.
- `watch` prints `{"changed": [...], "state": {...}}` after each change. It never contains window titles.
- Only `window list --titles` shows window titles.
- `window frame` measures from the top left corner of the tab area, below the strip. It refuses places where the title bar
  would be out of reach, and tiled windows.
- `config export` leaves out the three AI switches, so that a config can never give AI apps more access.
- `config import` checks the whole file first. A config with an unknown icon or tab changes nothing. Parts that
  are left out stay as they are.

The command reaches the app through a socket in Tabtop's folder that only your user can open. There is no network port.

Every command is in [Commands and MCP tools](commands.md). [Back to Tabtop](../README.md)

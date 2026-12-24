# tabtile

A Mac workspace manager whose workspaces look and act like Chrome tabs. `TabTile` is a working name.

## Run it

    scripts/build-app.sh
    open dist/TabTile.app

Quit AeroSpace first. TabTile asks for Accessibility permission once, then starts by itself.
Quit from the menu bar icon, or right-click an empty part of the strip. Every window goes back.

If TabTile is force quit, open it again and it recovers your windows. Without opening it:

    .build/release/tabtile restore

## Shortcuts

| Keys | Action |
| --- | --- |
| Ctrl-Cmd-1 to 8 | Go to tab |
| Ctrl-Cmd-9 | Last tab |
| Ctrl-Opt-Cmd-Right / Left | Next / previous tab |
| Ctrl-Cmd-T | New tab |
| Ctrl-Cmd-W | Close tab |
| Ctrl-Shift-Cmd-T | Reopen closed tab |
| Ctrl-Shift-Cmd-PageDown / PageUp | Move tab right / left |
| Ctrl-Opt-Cmd-1 to 8 | Send the focused window to a tab |

They act on the display that holds the focused window.

## Layout

- `TileCore`: tabs, rules, focus, display changes, parking and recovery. Plain types, no window calls.
  `Desk` decides what should happen and returns a `Plan`.
- `TileEngine`: Accessibility calls, one thread per app, so a hung app only delays itself.
- `TabTileUI`: strip, menus, shortcuts, app picker, and `WindowManager`, which carries out plans.
- `TabTileApp`: starts the app.
- `tabtile`: command-line tools. `doctor` and `list` move nothing. `bench` and `parktest` move your
  windows for a few seconds and put them back. Quit AeroSpace and TabTile before those two.

## Design rules

- Window positions are saved to disk before anything moves.
- `Desk` is used only on the main thread. App threads report back to it. Each move carries a version,
  so a late answer to an old move is ignored.
- A newer switch cancels moves that have not been sent. Those windows stay "unknown" and are sent again.
- Corrections and refocusing are limited per period, so TabTile never fights an app forever.
- Parked windows leave a line 1 point wide and up to 41 points tall, because macOS keeps a title bar's
  height on screen.

## Files

`~/Library/Application Support/TabTile/` holds `tabs.json` (tabs, rules, window places) and
`journal.json` (where windows go back to). Window titles are never saved or logged.

Switch timings: `log stream --info --predicate 'subsystem == "com.coreyhulen.tabtile"'`

It uses one private macOS call, `_AXUIElementGetWindow`, to identify windows.

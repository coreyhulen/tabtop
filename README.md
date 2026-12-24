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

They act on the display that holds the focused window.

## Layouts

Each tab has its own layout, even columns unless you change it by right-clicking the tab. Free leaves windows
where you put them.

- Drag a border to resize neighbors. Drag a window onto another to swap them. Anywhere else, it snaps back.
- Gaps go between windows and around the outside. A maximized window has none.
- Windows beyond the last slot stack behind one another in the slot you used last.
- Windows that cannot be resized, dialogs and Finder are never tiled.
- A window that refuses to get smaller keeps its size, and the others share what is left.

## Where windows open

The first rule that fits decides:

1. A title rule: windows of an app whose title contains some text.
2. A window rule: "Google Chrome, window 2". A new window takes the lowest free number. Closing a window
   frees its number, and no other window is renumbered or moved.
3. An all-windows rule for the app.
4. An app that has only window rules opens further windows in the current tab.
5. Apps with no rule open in Other, at the right end of the strip. Other shows only while it holds a window.

Finder opens on the current tab and floats. Moving a window by hand changes only that window.

Window rules are exact while an app keeps running, even if Tabtop restarts. When the app or the Mac restarts,
macOS gives windows new numbers, so matching is best effort: same title, then same size and place, then order.
Tabtop waits about a second after such an app launches, so its windows are matched together.

## Tab names

A tab is named after its apps until you rename it. Clear the name to go back to app names.

## Layout

- `TileCore`: tabs, rules, focus, display changes, parking and recovery. Plain types, no window calls.
  `Desk` decides what should happen and returns a `Plan`.
- `TileEngine`: Accessibility calls, one thread per app, so a hung app only delays itself.
- `TabtopUI`: strip, menus, shortcuts, app picker, and `WindowManager`, which carries out plans.
- `TabtopApp`: starts the app.
- `tabtop`: command-line tools. `doctor` and `list` move nothing. `bench` and `parktest` move your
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
`journal.json` (where windows go back to). Window titles are never saved or logged. For window rules, a
salted hash of the title is saved.

Switch timings: `log stream --info --predicate 'subsystem == "com.coreyhulen.tabtop"'`

It uses one private macOS call, `_AXUIElementGetWindow`, to identify windows.

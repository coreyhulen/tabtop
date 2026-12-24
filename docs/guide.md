# Guide

[Back to Tabtop](../README.md)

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

Right-click a tab for "Add Tab to New Group" or "Add Tab to Group". A group has a name, a color and a line under its
tabs. The line goes up and around the tab you are in, as in Chrome. Without a name the group shows a dot, or its icon if
you picked one.

- Click the chip to close or open the group. Closed, it shows how many tabs are inside. Closing the group you are in
  goes to the nearest tab outside it. If there is none, the group stays open.
- Anything that switches to a tab in a closed group opens the group.
- Switching to a tab outside a group closes the group you leave, however you switch. It stays open if it holds the
  display's only open tabs. To keep groups open, turn off "Collapse a tab group when you leave it" in Settings > General,
  or run `tabtop settings set auto-collapse-groups off`.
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

## How it works

- Every change goes through one list, `Action`. `Desk` decides what should happen and returns a `Plan`.
- Window positions are saved to disk before anything moves.
- `Desk` is used only on the main thread. App threads report back to it. Each move carries a version,
  so a late answer to an old move is ignored.
- A newer switch cancels moves that have not been sent. Those windows stay "unknown" and are sent again.
- macOS lists only the windows of the current Space. A full screen window Tabtop knew before it restarted keeps its tab
  anyway, and selecting that tab brings its app to the front.
- Selecting a tab prefers its full screen window over its floating windows, unless you picked a floating one.
- Corrections and refocusing are limited per period, so Tabtop never fights an app forever.
- Parked windows leave a line 1 point wide and up to about 52 points tall, because macOS keeps a title bar's
  height on screen.

## Files

`~/Library/Application Support/Tabtop/` holds `tabs.json` (tabs, rules, window places) and
`journal.json` (where windows go back to). `ai-apps.json` holds which AI apps connected and when, and
`Backups` holds the last five setups an import replaced. While Tabtop
runs, `control.sock` is there too. Window titles are never saved or logged. For window rules, a salted hash of the title
is saved.

Switch timings: `log stream --info --predicate 'subsystem == "com.coreyhulen.tabtop"'`

It uses one private macOS call, `_AXUIElementGetWindow`, to identify windows.

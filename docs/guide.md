# Guide

[Back to Tabtop](../README.md)

## Layouts

Each tab has its own layout, even columns unless you change it. Free leaves windows where you put them.

- Drag a border to resize neighbors. Drag a window onto another to swap them, or onto an empty area to move it there. Anywhere else, it snaps back.
- Gaps go between windows and around the outside. A maximized window has none.
- When every area is taken, the next window floats instead of stacking. That goes for a window that opens, one you drag onto the
  tab, and the extra ones when you pick a layout with fewer areas. A window with a chosen area stays in the layout.
  Pick a larger layout, and the windows that had no room go back in.
- Tiling a floating window in a full layout, or dropping it on an area, floats the one that was there.
- Dialogs and windows that cannot be resized are never tiled. A dialog belongs to [its app's tab](#dialogs).
- A window that refuses to get smaller keeps its size, and the others share what is left.

## A tab's right-click menu

It has Edit Layout, "Bring to Front" with the tab's windows, the items for tab groups, and Close Tab. For the rest:

- New tab: the + in the top row has a menu with New Tab, which makes a tab outside groups, and New Tab Group. The + in the second row
  makes a tab in the group shown there. Ctrl-Cmd-T
  adds to the group you are in, or outside groups if you are in none or in Other.
- Close a tab: Close Tab in this menu, a middle-click, or Ctrl-Cmd-W. A tab has no x, so that a stray click does not close it.
  `tabtop tab close-others` and `tabtop tab close-right` close several. The second one closes only tabs in the same group, or only tabs outside groups.
- Move to another display, fill the screen, and keep a window or app in a tab: the layout editor.
- Duplicate a tab: `tabtop tab duplicate`.

## The strip's right-click menu

Right-click an empty part of the top row for New Tab, New Tab Group and Settings, or of the second row for New Tab and Settings.
New Tab goes in the row you clicked, or in the top row while the second is empty. New Tab Group makes a tab in a new
group and lets you type the group's name. The command is `tabtop group new-with-tab --select`. To reopen a closed tab, press
Ctrl-Shift-Cmd-T or run `tabtop tab reopen`. To quit, use the menu bar icon.

## The layout editor

Right-click a tab and choose Edit Layout. It works for any tab, also one that is not showing. Every change is
saved as you make it, and if the tab is showing, its windows move right away. A drag is saved when you let go, and the name when
you press Return or leave the field. Press Esc or close the window when you are finished.

Settings > Layout lists your tab groups with their tabs, and the tabs outside groups, in the order of the strip. Each tab shows
the apps that open there, from left to right, such as "Mail (window 1)", and its Edit Layout button opens the editor.
Apps that always float but have no tab of their own are listed below, where you can remove that rule. The layout and gaps new
tabs start with are in Settings > General, under "Defaults for New Tabs".

Cmd-Z takes back one change at a time, up to the last 100 since you opened the editor. `tabtop layout undo` does the same.
If something else changed the setup since, such as a command, it does nothing, because it would lose that change too.

- The top row has the tab's icon and name. Leave the name empty to name the tab after its apps.
- Click a picture to pick a layout: even columns (up to four), 50/50, 33/67, 67/33, 33/33/33, 50/25/25, 25/50/25, 25/25/50,
  three equal columns with the right or the left one split into top and bottom,
  a grid, one large with two beside it, two rows, or free.
- Below is a small copy of the tab. Each app fills the area its window will really take, drawn as a window with the app's icon,
  name and color, not its contents. Drag one onto another to swap their areas.
- Areas without a window stay empty in the copy, each with an Add button. Pick an app, or windows with a title, and its next window
  opens there. If the app has a window open in another tab, that one comes over at once. If not, the area shows the app's icon,
  faded, until it opens. If the app is already in this tab, its windows here are pinned first and the new area waits for the next one.
- The screen looks the same. Each window stays in its own area, also when it is the only one, and an empty area stays free for
  floating windows until a window opens in it. A new window takes an area that does not wait for an app first.
- Even columns have no empty areas, so the windows you have fill the tab. "Add Column" under the copy adds one,
  also for another window of an app that is there already. While the tab has no windows, the copy shows a column for each app it waits for.
- Drop a window on an empty area to put it there. That works on the screen too.
- An app that is not open yet moves the same way. Drag its faded icon to another area, and it opens there. If a window or another app
  is in that area, the two trade places. Drag it to Floating to make it float when it opens, and back to give it an area. In even
  columns with windows it is listed under "Also open here". Drag it from there onto the copy to choose its column.
- Drag a window to Floating to take it out of the layout, and back to put it in. Dropped on another window, it replaces that one, which
  goes to Floating. In even columns it gets its own column while there is room. Dragging never stacks windows.
- Floating always has an Add button too. It takes an app's next window, all of its windows, or windows with a title, and they float.
- Add lists the apps that are open or have a rule. "Other Apps" has the rest of the apps on your Mac.
- "Also open here" lists what opens in the tab without an area, such as all windows of an app. Click a pin to remove it, or
  right-click for its area, another tab, "Always Float" and whether Tabtop switches to the tab when the app opens.
- Drag a border to change the sizes. It snaps at 25, 33, 50, 67 and 75 percent.
- Windows stack only when you ask for it, with Option-arrows or the right-click menu. The front one fills the area, and the
  others show above it.
- The pin beside a window's icon makes its app open there. It looks pushed in while the window is pinned. The first click asks which
  windows: by launch order, such as the 2nd window the app opens, or by title, filled in with the title the window has now.
  The choice shows under the app's name. Another click unpins it. If you drag a pinned window to another area, the pin follows.
- Windows that are minimized, hidden or full screen are dimmed and take no area.
- Right-click a window there for Fill Screen, "Always Open This Window Here", the same for one area or for all windows of the app, and "Always Float".
  If a rule already opens it there, "Always Open in Another Tab" moves the rule.
- With more than one display, pick the tab's display below the gaps.
- At the bottom are the gaps and what new windows do.
- If a window opens or closes meanwhile, the copy follows and your edits stay.

With the keyboard: arrows pick a window, Shift-arrows move it, Option-arrows stack it on its neighbor, F floats it or puts it
back, and P pins or unpins it. Tab goes to the layouts, where arrows pick one. VoiceOver reads each window with its area and offers the same moves.

Window titles are shown in the editor only. There is no shortcut for it until you set one in Settings > Shortcuts.
`tabtop layout edit` opens it too.

## Floating windows

Drag a window to Floating in the layout editor. "Always Float" is a rule, separate from the tab an app is assigned to.
It remembers the window's last place and size in that tab. Tiling such a window by hand lasts until it closes.

A floating window takes no space in the layout. The tiled windows stay in their areas, or fill the tab in even columns. It comes to the front when
it opens, when you float it, and once each time its tab is shown. After that it behaves like any other window, so
clicking a tiled window can cover it. To bring it back, pick it under "Bring to Front" in the tab's right-click menu.
If it belongs to the same app as the window you used last, it stays behind that window when the tab is shown.

## Dialogs

A dialog, such as an alert or a window for saving a file, belongs to the tab of the window you last used in the same app. It hides and
comes back with that tab, and goes along when you move the window to another tab.

- If it opens while you are in another tab, Tabtop switches to its tab. For an app that is set not to switch, you stay where you are and
  the dialog waits in its tab, so you may not notice it.
- Tabtop never tiles or resizes a dialog. Rules do not apply to it, and the layout editor does not show it.
- Drag a dialog to another tab to keep it there until it closes.
- Windows that an app keeps above all others, such as picture in picture, stay on screen in every tab. So do small popups without
  a close button, and dialogs of an app that has no other window or only minimized ones.

## Filling the screen

Ctrl-Shift-Cmd-Return, Fill Screen on a window in the layout editor, or `tabtop window fill` gives one window the whole screen and
hides the strip. It does not use macOS full screen, so switching tabs stays instant. Other tabs show the strip as usual.

- Move the pointer to the top edge of the screen to show the strip. It hides again when the pointer moves away.
- Do the same again to put the window back. So does opening another tiled window in that tab, or changing its layout.
- macOS draws the menu bar and the Dock above every window. To cover them too, let macOS hide them, under Control Center and
  Desktop & Dock in System Settings, then quit and reopen Tabtop.

In macOS full screen the strip hides in the same way. At the top edge it appears below the menu bar and the app's title bar.
Shortcuts work in both.

## Dragging windows

- Onto a tab: moves the window there. You stay where you are. It changes no rule.
- Between two tabs: makes a tab for it there. A line shows the place.
- Onto the + in either row, or the empty part to the right of it: makes a tab for it at the end of that row.
- Onto a group in the top row: moves the window to the tab you last used in it. Hold it there for a third of a second and the
  second row shows that group's tabs, so you can drop the window on one of them or between two.
- Onto Other: Tabtop stops arranging it.
- A floating window held near the top of the tab, or over the tab you are on, for a third of a second shows where it will
  go in the layout. Release to put it there.

Esc does not cancel a drag, because Tabtop does not watch the keyboard. Drag away from the target instead.

## Where windows open

The first rule that fits decides:

1. A title rule: windows of an app whose title contains some text.
2. A window rule: "Google Chrome, window 2". A new window takes the lowest free number. Closing a window
   frees its number, and no other window is renumbered or moved.
3. An all-windows rule for the app.
4. An app that has only window rules opens further windows in the current tab.
5. Apps with no rule open in Other, at the right end of the top row. Other shows only while it holds a window.

Other works as if Tabtop were not there. Its windows have no layout, no menu and no floating. Tabtop only hides
and shows them, and moves a window down when its title bar is under the strip.

### Opening apps after a restart

Tabs come back by themselves after your Mac restarts, but the apps in them do not. Choose the ones you want back:

- In the layout editor, click a window's pin and turn on "Open after a restart". Or right-click a window, or an app that is
  not open yet, and choose "Open After a Restart". A small power sign marks it.
- Settings > Layout lists every app that has a tab, each with a switch, under "Open After a Restart".
- `tabtop app open-after-restart Mail on` does the same.

When Tabtop starts for the first time since your Mac restarted, it waits a few seconds and then asks once whether to open them. Each app opens
in its tab and its area of the layout, and you stay in the tab you are in.

- It leaves out apps that are open already, such as those macOS opened again, and apps that are no longer installed.
- Choose Not Now and it does not ask again until the next restart. `tabtop app open-chosen` opens them at any time.
- Turn on "Open Tabtop at login" in Settings > General. Without it, Tabtop asks when you open it.
- The choice is for the whole app. The app decides which of its windows and documents come back.
- When fewer windows come back than you gave a number, Tabtop opens new ones for the rest, each in its tab and area. They are
  new, empty windows. It waits until no window has appeared for 5 seconds, so that a slow app is not given too many.
- It uses the app's own New Window menu item. An app without one, or in a language other than English, gets no new windows. Neither
  does an app that opens no window at all. A window you chose by title is not opened, and one in full screen may not be counted.
- "Also open Chrome's pages again" is a switch below the apps. See below.
- An app needs a tab for this. If you choose it for a window without a pin, the window is pinned to the tab too.
- Quitting and opening Tabtop, updating it, or logging out does not count as a restart.

#### Chrome's pages

Chrome can bring back its own windows and pages: in Chrome, Settings > On startup > "Continue where you left off". When it does not,
Tabtop can open them. Turn on "Also open Chrome's pages again" in Settings > Layout, or run `tabtop settings set reopen-chrome-pages on`.
It is off unless you turn it on.

- macOS asks once whether Tabtop may control Chrome. If you said no, allow it in System Settings > Privacy & Security > Automation.
- Give each Chrome window a number in the layout editor. Tabtop remembers the pages of each number, not of windows pinned by title.
- After a restart, each numbered window that does not come back opens with its own pages, in its tab and area. A window that comes
  back empty gets its pages too. A window that already shows pages is never changed.
- It works when Tabtop opens Chrome, after its question or with `tabtop app open-chosen`, not when you open Chrome yourself.
- Pages are read up to 20 seconds after something changes in a Chrome window, so the last changes before a restart may be missing. Two windows that look
  the same, with the same page in front at the same place, are left as they were remembered.
- Only web pages come back, up to 100 for each window, without their history, tab groups, pins or what you typed in them.
- The web addresses are saved in `chrome-pages.json` in Tabtop's folder, which only your user can read. An address can hold private things,
  such as a sign-in link. The pages of Incognito windows are never read or saved. Turning the switch off deletes the file. AI apps and exported
  setups never get the addresses, and an AI app can turn this on only if you let it change protected things.

### A place for each window of an app

Windows of an app are counted in the order they open, and each number can have its own tab and its own area of that
tab's layout. For example, Chrome's first window on the left of tab 1, and its second on the right of tab 2:

    tabtop app assign "Google Chrome" 1 --number 1 --area left
    tabtop app assign "Google Chrome" 2 --number 2 --area right

In the app, open Edit Layout on the tab, put the window where you want it and click its pin. Or click Add in an
empty area and choose Google Chrome. Or put an open window where you want it, right-click it there and choose "Always Open This
Window in This Area". `tabtop app area` changes only the area.

A title can have an area too. This puts Chrome windows with "Inbox" in the title on the left of tab 1:

    tabtop app title-rule "Google Chrome" Inbox 1 --area left

To give an open window a number, use `tabtop app assign-window "Google Chrome" 1 --window 12 --number 2`. If another window had
that number, it loses it.

- An area is left, right, top-left and so on, or its number. Each layout has its own. In a layout with fewer areas, the
  last one is used. The free layout has none. Moving a rule to another tab clears its area.
- A window goes to its area even when it is alone in the tab. Only even columns have no areas to keep, so there it fills the tab.
- If another window is in the area, that one moves to a free area. When there is none, it floats, and stays floating until you
  put it back.
- Two windows with the same tab and area do not stack. The one that opened last gets the area.
- Moving the window by hand lasts until it closes. The next window with that number uses the area again.
- A window with an area is tiled even where new windows float. "Always Float" wins over the area.
- When a window closes, its number is free and the next one that opens takes it. The others stay where they are.

Finder follows the same rules as any other app. Moving a window by hand changes only that window.

Window rules are exact while an app keeps running, even if Tabtop restarts. When the app or the Mac restarts,
macOS gives windows new numbers, so matching is best effort: same title, then same size and place, then order. The lowest numbers are always filled first, so an app that opens a single
window uses window 1.
Tabtop waits about a second after such an app launches, so its windows are matched together.

## Tab groups

The strip has two rows of the same height. The top row holds your tab groups and the tabs that are in no group, in any order you
like, with Other at the right end. The second row holds the tabs of one group, each with its own layout. A gray
line around the group you see joins it to its tabs.

Right-click a tab for "Add Tab to New Group" or "Add Tab to Group", or an empty part of the top row for New Tab Group.
A group has a name and an icon. A new group gets a random emoji. Pick another, or No Icon, in its right-click menu.
Without a name or an icon it shows a dot.

- Click a group to go to its first tab, or run `tabtop group select`. The second row always follows the tab you are in, however
  you got there. It is empty while you are in a tab outside groups or in Other.
- Drag a tab along its row to reorder it. Drop it on a group in the top row to add it at the end of that group, or anywhere else in
  the top row to take it out of its group. A tab from the top row can also go straight to a place in the second row.
- Hold a tab over a group for a third of a second and the second row shows that group's tabs, so you can place the tab where you want.
- Drag a group along the top row to move it, also past tabs. When its last tab leaves, the group is gone.
- The top row shows whole names while it has room. Then the longest are shortened first.
- Tabs take an icon in the layout editor, and groups in their right-click menu. "More Icons…" searches all of Apple's symbols
  and emoji.
- Tabs and groups have no colors. Colors in saved tabs and setup files from older versions are ignored.
- Right-click a group to rename, ungroup or close it. Closing moves its windows to the nearest tab
  outside it. No app quits.
- The shortcuts for next, previous and last go through every tab, also those in other groups. Sending a window to a number counts the tabs
  of the group you are in. If you are in none, it counts the top row, where a group stands for the tab you last used in it.
- A setup file from an older version still loads. Groups no longer collapse, so what it says about that is ignored.

### Number keys

Press Option and a number from 1 to 9 to go to the first tab of that group, counted from the left. The numbers go only to groups and
to tabs outside groups. For the other tabs in a group, use the shortcuts for next and previous, or click them.

- Tabs outside groups take the numbers after the last group, from left to right. Without groups, the numbers are the tabs.
- A number with no group or tab behind it does nothing.
- While these shortcuts are set, Option and a number no longer types symbols such as ¡, ™ and £, or reaches the app you are in.
  To get one back, change or clear it in Settings > Shortcuts, or run `tabtop shortcuts clear goTo1`.
- Some early versions of macOS 15 may refuse shortcuts that use Option alone. `tabtop status` lists any that were refused.
- A setup file saved by an older Tabtop brings its old keys, Ctrl-Cmd-1 to 8, back with it.
- In Terminal, `tabtop group select Work --number 2` still goes to any tab of a group.

### Learning the shortcuts

When you click a tab, the shortcut that goes to it flashes in the middle of that screen, large and see-through, for less than half
a second. A long shortcut shrinks to fit a narrow screen. A click on a group shows the group's number. It never takes the keyboard
or blocks a click.

- It shows your own shortcuts from Settings > Shortcuts. Other, or the last tab, shows the shortcut for that.
- Nothing shows when no shortcut goes there, such as for a tab in a group after the first, past number 9, after you cleared it, or on a display you are not using,
  because the numbers count on the display in use.
- Switching with the keyboard, the `tabtop` command or an AI app shows nothing.
- With Reduce Motion on in macOS, it appears and disappears without fading.
- It holds no names, so it stays visible in recordings and shared screens.
- Turn off "Flash keyboard shortcuts" in Settings > Shortcuts, or run `tabtop settings set flash-shortcuts off`.

## Settings

The gear at the right end of the strip. General, Layout (for new tabs), Apps (every rule), Shortcuts, AI and About.
Settings are saved in `tabs.json` with everything else.

### Recordings and shared screens

"Hide tab and group names in recordings and shared screens" in Settings > General is on by default. You see everything as
always. In what others see, a gray box covers each name in the strip, and Tabtop's menus, hover text, layout editor, Settings
and other windows are left out. `tabtop settings set hide-names-from-viewers off` turns it off.

- It covers the names all the time, not only while something records, so screenshots have the gray boxes too. Turn it off to
  take a picture of Tabtop.
- App icons, tab icons and emoji stay visible, and so does everything in other apps, such as their window titles or a
  terminal that shows `tabtop tab list`.
- macOS has no official way to hide only part of a window, so this uses a private call. It was tested on macOS 15.7 with
  Tabtop's own test windows. Make a short test recording with the app you share with before you rely on it, and again after
  a macOS update. If the call is missing in some version of macOS, Tabtop asks macOS to leave out the whole strip instead.
- A camera, or a screen connected by cable, shows what you see.
- AI apps can change this only if you let them change protected things. An imported setup never changes it.

### Updates

Settings > About shows whether there is a newer Tabtop. Check Now asks GitHub, and Install and Restart installs what it found.
Tabtop also looks when it starts and once a day, unless you turn off "Check for updates every day". It never installs
anything by itself. When there is an update, the menu bar icon offers it too.

- "Include pre-releases" also offers versions that come out before the next release and are less tested. It is off unless
  you turn it on, or run `tabtop settings set include-pre-releases on`.
- If you turn it off while you have a pre-release, you keep it until a newer release is out. To go back sooner, quit Tabtop
  and run the install line from the README. An older version may not read tabs and settings saved by a newer one.
- An update is installed only if it is signed by the maker of Tabtop and has the version GitHub names.
- Tabtop quits first, so every window goes back, and then the new version opens.
- `tabtop update check`, `update status` and `update install` do the same.
- AI apps can do this only if you let them change protected things. An imported setup never changes these two settings.

### Backup

Settings > General has Export and Import. `tabtop config export` and `config import` do the same, and so do the MCP tools
`export_setup` and `import_setup`.

- The file holds tabs, groups, icons, layouts, app rules, shortcuts and settings, including the text you typed in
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
`Backups` holds the last five setups an import replaced. `chrome-pages.json` holds the web addresses in your numbered Chrome
windows, only while you have that turned on. While Tabtop runs, `control.sock` is there too. Window titles are never saved or logged. For window rules, a salted hash of the title
is saved.

Switch timings: `log stream --info --predicate 'subsystem == "com.coreyhulen.tabtop"'`

It uses private macOS calls for two things: `_AXUIElementGetWindow` identifies windows, and `SLSSetWindowCaptureExcludeShape`,
with `CGSMainConnectionID` and `CGSNewRegionWithRectList`, covers names in recordings.

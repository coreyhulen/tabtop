<img src="docs/images/icon.png" alt="" width="128">

# Tabtop

A tile manager for Mac whose workspaces look and act like Chrome tabs.

<a href="https://github.com/coreyhulen/tabtop/releases/latest/download/Tabtop.zip"><img src="assets/download.svg" alt="Download for Mac" width="220"></a>

Free, for macOS 14 or later. [Other ways to install](#install).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/desktop-dark.png">
  <img src="docs/images/desktop-light.png" alt="A strip of tabs along the top of a Mac display, with three windows arranged below it" width="1180">
</picture>

*Tabtop drawn with made-up windows.*

Tabtop is a tiling window manager for macOS. It puts a strip along the top of each display, with your tab groups and single tabs in one row and the tabs of a group below. Each tab holds a set of windows, arranged side by side. Click a
tab and its windows appear, and the others move out of the way.

<img src="docs/images/demo.gif" alt="Tabs being clicked to switch windows, a border dragged to resize, two windows swapped, and a window dropped on a tab" width="960">

*An animation of Tabtop, drawn with made-up content.*

**This is early software. Use it at your own risk.** It has been used on very few Macs, so save your work before you try it.
It comes with no warranty, and its author is not responsible for anything it does or any damage or loss it causes. The
[license](LICENSE.txt) has the full terms.

## What it does

- **Tabs that work as you expect.** Drag them, rename them, give them icons, group them, close and reopen them.
- **Layouts.** Each tab arranges its windows in columns, a grid, rows, or not at all. Right-click a tab and choose Edit
  Layout to pick one and drag its windows into place. On the desktop, drag a border to resize, and drag a window onto
  another to swap them.
- **Apps open where you want them.** Give an app, or one of its windows, a tab of its own.
- **Floating windows.** Keep a window out of the layout when it should not be tiled.
- **A way out.** Apps you have not assigned go to a tab called Other, where windows work as they always did. Quitting
  Tabtop puts every window back where it was.
- **Command line and AI.** Everything you can do in the app, you can do with the `tabtop` command, and an AI app can do for
  you if you connect one.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/editor-dark.png">
  <img src="docs/images/editor-light.png" alt="The layout editor: pictures of layouts, and a small copy of the tab where a window is being dragged onto another" width="560">
</picture>

*The layout editor with made-up windows.*

The [guide](docs/guide.md) explains each of these.

## What you need

- macOS 14 or later. It has only been run on macOS 15 on Apple silicon.
- No other tile manager or window manager running. Tabtop waits until AeroSpace has quit.

## Install

Pick one. All three give you the latest [release](https://github.com/coreyhulen/tabtop/releases), signed and checked by Apple,
and never a pre-release. To update, use Settings > About.

### Download

1. [Download Tabtop](https://github.com/coreyhulen/tabtop/releases/latest/download/Tabtop.zip). If your browser leaves a file
   named `Tabtop.zip`, open it.
2. Drag Tabtop to your Applications folder.
3. Open it from there. macOS asks once whether to open an app from the internet.

### Homebrew

If you use [Homebrew](https://brew.sh), run this in Terminal:

    brew tap coreyhulen/tabtop https://github.com/coreyhulen/tabtop
    brew install --cask coreyhulen/tabtop/tabtop

This also installs the `tabtop` command. `brew upgrade` leaves Tabtop alone, because it updates itself.

### Script

In Terminal:

    curl -fsSL https://raw.githubusercontent.com/coreyhulen/tabtop/main/scripts/install.sh | bash

This checks the signature and puts Tabtop in your Applications folder. It never asks for your password, and stops if Tabtop
is running.

## Build it yourself

You need Xcode. Only Xcode 26.2 has been tried. In Terminal:

    git clone https://github.com/coreyhulen/tabtop.git
    cd tabtop
    make run

This builds `dist/Tabtop.app`, quits any Tabtop that is running and opens the new one. If the build fails, the running one
stays open. To keep Tabtop, use `make install` instead, which copies it to your Applications
folder, and open it from there.

`make` lists every command. These options go after a command, as in `make app CONFIG=debug SIGN=adhoc`:

| Option | Choices |
| --- | --- |
| `CONFIG` | `release` or `debug` |
| `SIGN` | `auto` picks your Apple certificate, `adhoc` uses none, or give the name of a certificate |
| `ARCH` | `native` for this Mac, `arm64` for Apple silicon, `x86_64` for Intel, or `universal` for both |
| `DEST` | The folder for `make install` and `make uninstall` |

The Intel version builds, but nobody has run it. `make run` quits a running Tabtop, wherever it was opened from,
which puts your windows back. If it has not quit after 40 seconds, `make run` forces it to and says so. No other command
replaces or deletes a Tabtop that is running. Quit it from its menu bar icon first.

### The Accessibility permission

macOS lets an app move other apps' windows only if you allow it under System Settings > Privacy & Security >
Accessibility. Tabtop asks once and starts by itself when you allow it. It uses this to find, move, resize and focus windows,
and to read their titles for title rules.

If you have no Apple developer certificate, the build is signed only for your Mac, and macOS may ask for this permission
again after every rebuild.

## First steps

1. Your open windows start in Other, at the right end of the strip.
2. Press + to make a tab. Pick an app there, or drag a window onto the tab.
3. Right-click a tab and choose Edit Layout to pick a layout, assign apps, or give it a name and an icon.
4. The gear at the right end opens Settings.
5. To stop, choose Quit from the menu bar icon. Every window goes back.

If Tabtop is ever forced to quit, open it again and it brings your windows back.

## Shortcuts

| Keys | Action |
| --- | --- |
| Opt-1 to 9 | Go to a tab group, counted from the left, then to the tabs outside groups |
| Ctrl-Cmd-9 | Other when it shows, else the last tab |
| Ctrl-Opt-Cmd-Right / Left | Next / previous tab |
| Ctrl-Cmd-T | New tab |
| Ctrl-Cmd-W | Close tab |
| Ctrl-Shift-Cmd-T | Reopen closed tab |
| Ctrl-Shift-Cmd-PageDown / PageUp | Move tab right / left |
| Ctrl-Opt-Cmd-1 to 8 | Send the focused window to a tab |
| Ctrl-Cmd-Return | Maximize the window in the tab, or put it back |
| Ctrl-Shift-Cmd-Return | Fill the screen with the window and hide the strip, or put it back |
| Ctrl-Cmd-P | Float the window, or put it back in its slot |
| Ctrl-Cmd-L | Next layout: even columns, 50/25/25, grid, free |
| Ctrl-Cmd-E | Even out sizes |
| Ctrl-Cmd-arrows | Focus the window on that side; up and down cycle a stack |
| Ctrl-Shift-Cmd-arrows | Swap with the window on that side |
| Ctrl-Opt-Cmd-D | Show or hide the desktop |

They act on the display that holds the focused window. Change them in Settings > Shortcuts, where you can also give Edit Layout one.
[How the number keys work](docs/guide.md#number-keys).

## Command line

Optional, for people who use Terminal or write scripts. Press Install Command in Settings > General, unless you
used Homebrew, which already installed it. Then:

    tabtop tab new "Email" --icon envelope.fill
    tabtop app assign Mail Email
    tabtop layout set Email wide-plus-two

[How to use it](docs/command-line.md), and [every command](docs/commands.md).

## AI apps

You can connect an AI app such as Claude, ChatGPT or Codex on your Mac and ask it to arrange your windows. Settings > AI has
the steps for each one.

- It sees app names, tab names, rules and window places. Window titles are left out unless you share them, and it never
  sees what is in a window.
- It cannot close windows, quit other apps, type, or change macOS settings. Shortcuts, your whole setup and a few other
  things need your permission first.
- You can undo its changes, and turn its access off.

So far this has been tested with simulated connections only. [More about AI apps](docs/ai-apps.md).

## Privacy

Tabtop has no account and no statistics, and sends nothing about you or your windows. It goes online only for updates: once
a day, and when it starts, it asks GitHub for the latest version number. You can turn that off in Settings > About.

What it saves stays in `~/Library/Application Support/Tabtop`: your tabs, rules and settings, where windows go back to, and
which AI apps connected. Window titles are never saved or logged. It keeps a scrambled form of some titles, to recognize a
window again.

Tab and group names are covered in screen recordings and shared screens, while you still see them. You can turn that off in
Settings > General. [What it covers and what it does not](docs/guide.md#recordings-and-shared-screens).

If you connect an AI app, that app receives what it reads from Tabtop and handles it by its own rules, which can include
sending it to the company that makes it.

## Backup

Settings > General can export your setup to a file and import it again, also on another Mac. An import shows what would change
first, and keeps a copy of the setup it replaces.

## Uninstall

1. Turn off Open Tabtop at login in Settings > General, if you turned it on.
2. Quit Tabtop, so that your windows go back.
3. Run one of these in Terminal. It removes Tabtop and the link to its command, and keeps your saved tabs and settings.

   If you used Homebrew:

       brew uninstall --cask coreyhulen/tabtop/tabtop

   Otherwise:

       curl -fsSL https://raw.githubusercontent.com/coreyhulen/tabtop/main/scripts/install.sh | bash -s -- uninstall

4. To delete those too, delete the folder `~/Library/Application Support/Tabtop`.
5. Remove Tabtop under System Settings > Privacy & Security > Accessibility, and from any AI app you connected.

## Known limits

- Windows of other tabs are parked at the edge of the display, because macOS does not let an app hide a single window. A
  line 1 point wide stays visible.
- Windows on other Spaces and in full screen are not moved. Selecting the tab of a full screen window goes to it, but macOS
  slides between Spaces, which takes about a second. For fast switching, use Fill Screen instead.
- Some windows cannot be resized or refuse to get smaller, so a layout can be uneven.
- After an app or the Mac restarts, rules for one of several windows of the same app are matched as well as possible, not
  exactly.
- It uses one private macOS call to identify windows, so a macOS update could break it.

## Contributing

[AGENTS.md](AGENTS.md) explains the code, how to build and test it, and the rules for changes. They apply to people and to AI
coding tools alike.

## License

[MIT](LICENSE.txt). Made by Corey Hulen.

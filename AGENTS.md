# Working on Tabtop

## The rule that comes first

Everything a person can do in the app must also work from the `tabtop` command and from the MCP server. Every feature ships
in all three in the same change, through one shared `Action`, with tests and an entry in `docs/commands.md` for the command and the tool.

Tests fail when an action has no command, no MCP tool, no help or no entry in the docs, and when app code changes state
without an action. Do not work around them.

To add something a person can do:

1. Add a case to `Action` and `Action.Kind` in `Sources/TileCore/Action.swift`. If it changes tabs, windows, rules or
   settings, carry it out there in `Desk`. A new setting also goes in `SettingChange` and `SettingChange.Kind`, and gets its
   name in `Sources/TabtopControl/Call.swift`. A shortcut goes through `Desk.action(for:)`.
2. If it reaches outside the setup, such as opening something, put the effect in `Sources/TabtopUI/Outside.swift` and call it
   from `carryOut` in `Sources/TabtopUI/AppDelegate.swift`.
3. Add the command in `Sources/TabtopControl/Commands.swift` and list the action in `actions`.
4. Add it to a tool in `Sources/TabtopControl/AITools.swift`. Use `needPermission` when it changes what a person would not
   expect an AI app to change.
5. Add the menu item, button or gesture in `Sources/TabtopUI`. It calls `perform` with the action and nothing else.
6. Add a sample to `Tests/TabtopControlTests/CommandTests.swift` and `Tests/TabtopControlTests/AIToolTests.swift`, and test
   the behavior in `Tests/TileCoreTests`.
7. Put the output of `.build/work/debug/tabtop reference` between the two `commands` marks in `docs/commands.md`, and
   describe the feature in `docs/guide.md`.

Exceptions are in `Sources/TabtopControl/Parity.swift`, each with a reason. A new one needs the owner's approval first.

## What it is

A Mac workspace manager whose workspaces look and act like Chrome tabs. A Swift package for macOS 14 and later, with no
dependencies. Keep it that way. `README.md` is the front page on GitHub and the web page, and `docs` has the rest.

- `Sources/TileCore`: all decisions, as plain types. `Desk` takes an `Action` or an event and returns a `Plan`.
- `Sources/TabtopControl`: commands, their help, the local socket, the MCP server, import and export.
- `Sources/TileEngine`: Accessibility calls, one thread per app.
- `Sources/TabtopUI`: strip, menus, Settings, and `WindowManager`, which carries out plans.
- `Sources/TabtopApp` and `Sources/tabtop`: the app and the command.

## Build and test

    swift build --build-tests --scratch-path .build/work
    swift test --scratch-path .build/work
    swift test --scratch-path .build/work --filter ParityTests

The tests use simulated windows and move nothing. After any change to how something looks, look at the pictures the UI tests
write to `.build/strip-previews`, in light and dark.

    swift test --scratch-path .build/work --filter TabtopUITests

## Try a branch

The owner does this, not an AI app. Quit Tabtop first, because a second copy cannot run beside it. Then, in the branch's worktree:

    scripts/build-app.sh && open dist/Tabtop.app

- The build goes to that worktree's own `dist`. The one in the main checkout stays, so going back is quitting and opening it.
- Both copies use the same saved tabs and settings. A file saved with something new may not load in an older build.
- A build signed with the same Apple certificate counts as the same app to macOS, so it should keep the Accessibility
  permission. Without a certificate, macOS may ask again after every build.
- AI apps and an installed `tabtop` link keep the path they were set up with, so they go on running the command from that
  copy. It talks to whichever Tabtop is running, but does not know commands that only the branch has.

## Safety

- The owner uses Tabtop on this Mac. Never start it, never run `tabtop bench`, `tabtop parktest` or `tabtop restore`, and
  never move real windows, unless the owner says so.
- `scripts/build-app.sh` replaces `dist`. Never run it while Tabtop runs. The owner rebuilds.
- Save window positions before anything moves, and always put every window back on quit and after a crash.
- No keyboard event taps. No network ports. The only way in is the socket that this user alone can open.
- Never log or save a window title. A salted hash is the most that may reach the disk.
- Names and titles come from other programs. Clean them before an AI app or a terminal sees them.
- Never edit an AI app's configuration, and never run its command that adds a server.

## Speed

- One thread per app, so that an app that hangs delays only itself.
- No polling. React to events.
- Nothing may make a tab switch slower.
- `testRedrawIsFast` holds the limit for drawing the strip.

## Ways of working

- One worktree under `.worktrees`, one branch and one pull request per piece of work. Branch from GitHub's current `main`.
- Never commit to `main` or merge into it, on this Mac or on GitHub. The owner reviews the pull request, and merging waits
  for the owner's word. Do not turn on automatic merging, and never force push.
- Files saved by older versions must keep loading. Add a test for that when you change what is saved.
- Push only your own branch, and only when it is tested.
- No comments in code. Names and tests carry the meaning. Only the license line stays at the top of each file.
- Pictures in `docs/images` come from the UI tests, with made-up windows. Never use a picture of a real screen.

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
7. Run `make docs` to update the list in `docs/commands.md`, and describe the feature in `docs/guide.md`.

Exceptions are in `Sources/TabtopControl/Parity.swift`, each with a reason. A new one needs the owner's approval first.

## What it is

A tile manager for Mac whose workspaces look and act like Chrome tabs. A Swift package for macOS 14 and later, with no
dependencies. Keep it that way. `README.md` is the front page on GitHub and the web page, and `docs` has the rest.

- `Sources/TileCore`: all decisions, as plain types. `Desk` takes an `Action` or an event and returns a `Plan`.
- `Sources/TabtopControl`: commands, their help, the local socket, the MCP server, import and export.
- `Sources/TileEngine`: Accessibility calls, one thread per app.
- `Sources/TabtopUI`: strip, menus, Settings, and `WindowManager`, which carries out plans.
- `Sources/TabtopApp` and `Sources/tabtop`: the app and the command.

## Build and test

    make build
    make test
    make test FILTER=ParityTests
    make test-threads

`make` lists the rest. The GitHub workflow runs `make check`.

The tests use simulated windows and move nothing. After any change to how something looks, look at the pictures the UI tests
write to `.build/strip-previews`, in light and dark.

    make images

It also copies two of them to `docs/images`. Commit those only when the look changed.

The app icon and the menu bar icon are drawn in `Sources/TabtopUI/TabtopIcon.swift`. After a change there, run `make icon` and
commit `assets/Tabtop.icns` and `docs/images/icon.png`.

## Skills

Step-by-step guides for common work are in `.claude/skills`. Claude Code offers them as commands. Any other AI app can read the
`SKILL.md` in each folder. This file has the rules, and wins where a skill says something else.

- `create-plan`, `review-plan`, `create-code`: plan a change, check the plan, and build it. Plans go in `.scratch/plans`, which
  Git ignores.
- `add-tests`: find what is not tested, and how tests are written here.
- `review-code`: review a branch or a pull request.
- `security-review-all`: look for security holes in all of Tabtop.
- `cleanup`: remove worktrees whose pull request is merged.

## Release

Only the owner releases. The tag is the version, and no file holds it:

    make release VERSION=v0.4.0
    make release-pre VERSION=v0.4.0-beta.1

Both tag GitHub's `main` and push the tag. `.github/workflows/release.yml` then tests, signs, notarizes and publishes it,
so everyone sees it at once. `docs/releasing.md` has the setup and what to do when it fails.

Installed copies look for a release with such a tag and a file named `Tabtop.zip`, signed by the same team. Changing any of
these stops their updates. A tag with a suffix must be marked as a pre-release on GitHub, or the one-line install takes it.

## Try a branch

The owner does this, not an AI app, because it quits the Tabtop that is running. In the branch's worktree:

    make run

- The build goes to that worktree's own `dist`. The one in the main checkout stays, so going back is quitting and opening it.
- The running copy quits only after the build worked, wherever it was opened from.
- Both copies use the same saved tabs and settings. A file saved with something new may not load in an older build.
- A build signed with the same Apple certificate counts as the same app to macOS, so it should keep the Accessibility
  permission. Without a certificate, macOS may ask again after every build.
- AI apps and an installed `tabtop` link keep the path they were set up with, so they go on running the command from that
  copy. It talks to whichever Tabtop is running, but does not know commands that only the branch has.

## Safety

- The owner uses Tabtop on this Mac. Never start it, never run `tabtop bench`, `tabtop parktest` or `tabtop restore`, and
  never move real windows, unless the owner says so.
- Never run `make run` or `scripts/build-app.sh --quit-running`. They quit the owner's Tabtop, by force if it hangs. The same
  goes for `scripts/quit-running.sh Tabtop`. Try that script only with a stand-in that has another name.
- `scripts/build-app.sh`, which `make app` and `make install` also use, replaces `dist`. Never run any of them, or
  `make uninstall` or `make clean`, while Tabtop runs. The owner rebuilds.
- Save window positions before anything moves, and always put every window back on quit and after a crash.
- Go online only for updates, in `Sources/TabtopUI/Updater.swift`. When the person turned off the daily check, only when they ask.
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
- Pictures in `docs/images` come from the UI tests, with made-up windows. Only `demo.gif` is drawn separately, also with made-up
  content. Never use a picture of a real screen.

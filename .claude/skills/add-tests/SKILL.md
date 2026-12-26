---
name: add-tests
description: Finds untested code with a coverage report and adds XCTest tests that follow this project's patterns. Use to raise coverage, test a feature, or cover a bug before fixing it. Also the reference for how tests are written here.
---

# Add Tests

```
/add-tests                  # Find the gaps, propose tests, then write them
/add-tests <path or type>   # Only for this code
```

## 1. Measure

```bash
swift test --scratch-path .build/coverage --enable-code-coverage --skip testRedrawIsFast
report="$(swift test --scratch-path .build/coverage --show-codecov-path)"
jq -r --arg root "$PWD/Sources/" '.data[0].files[] | select(.filename | startswith($root))
  | [.summary.lines.count - .summary.lines.covered, (.summary.lines.percent | floor), (.filename | ltrimstr($root))] | @tsv' "$report" | sort -nr
```

The columns are lines not covered, percent covered, and file. It has its own build folder, so it does not disturb `make test`. The
first run takes a few minutes.

To see which lines of one file are not covered:

```bash
xcrun llvm-cov show "$(dirname "$report")/../tabtopPackageTests.xctest/Contents/MacOS/tabtopPackageTests" \
  -instr-profile "$(dirname "$report")/default.profdata" Sources/TileCore/Desk.swift | grep -E '^ +[0-9]+\| +0\|'
```

## 2. Choose

Start with what would hurt most if it broke, not with the lowest number:

1. Windows that are lost or not put back: `Desk`, `Journal`, `Parking`, `Workspaces`
2. Saved files that no longer load: `Config`, `SavedDesk`, `Preferences`
3. What AI apps may do: `AITools`, `AIService`, `SetupFile`, `Socket`
4. Updates: `Updater`
5. Everything else with untested branches

`WindowManager`, `AppDelegate`, `AX`, `AppObserver` and most of `Engine` are low because they act on real windows and apps. Never
test them against real ones. If a decision in there needs a test, move the decision to `Sources/TileCore` and test it there. Do
that only as part of an agreed change.

Propose the list of tests, by class, before writing more than a handful.

## 3. Write

| Code | Tests in | Start from |
|---|---|---|
| Decisions about tabs, windows and layouts | `Tests/TileCoreTests` | `FakeMac` in `DeskTests.swift`, which has made-up windows that can refuse sizes, and `Shorthand.swift` |
| Commands | `Tests/TabtopControlTests` | `ControlTestCase` in `TestHost.swift`: `ok("tab", "new", "Work")`, or `run` and `code` for errors |
| MCP tools | `Tests/TabtopControlTests` | `AITestCase` in `AIToolTests.swift`: `done(...)`, `refusal(...)`, which also checks that nothing changed, and `allow()` for permission |
| The socket | `Tests/TabtopControlTests` | `SocketTests.swift`, with a server in a temporary folder |
| Strip, menus, Settings, editor | `Tests/TabtopUITests` | `StripRenderTests.swift`, which draws views to `.build/strip-previews` without a window on screen |
| Updates | `Tests/TabtopUITests` | `UpdaterTests.swift`, with a made-up `UpdateSource` |
| Scripts | `Tests/TabtopUITests` | `ReleaseScriptTests.swift` and `QuitRunningTests.swift`, with stand-ins |
| Threads | `Tests/TileEngineTests` | `EngineTests.swift` |

Add to the nearest existing class. A new file starts with `// SPDX-License-Identifier: MIT`, which a test checks.

- The name says the behavior: `testClosingTheLastTabKeepsItsWindows`. No comments.
- Test what comes out, such as frames, plans, answers and messages, not private steps.
- For each action: that it works, each reason it is refused, and that a refusal changes nothing.
- For anything that moves a window: that it goes back.
- For anything saved: that a file written by an older version loads. Put that file's text in the test.
- Use expectations, never `sleep`. Pass the time in, as `Desk` does with `now`.
- Do not depend on this Mac's displays, apps, language or settings.
- Files go in a temporary folder that the test removes. Never read or write `~/Library/Application Support/Tabtop`.
- No network. Windows, titles and names are made up.
- For a bug, watch the test fail before fixing it.

## 4. Check

```bash
make test FILTER=DeskTests    # while writing
make check                    # at the end
make test-threads             # if threads are involved
```

A test that passed the first time may not test anything. Break the code it covers, see it fail, and put the code back by hand.

If a test shows a bug in the app, report it and ask before fixing it. Never change what a test expects just to make it pass.

Report the tests added, coverage before and after for the files you worked on, any bugs found, and what is still not covered and why.

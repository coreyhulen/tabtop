---
name: review-code
description: Reviews a branch, uncommitted changes, a path or a pull request with parallel read-only reviewers, each looking for one kind of problem (window safety, threads, parity, saved files, AI access, speed, tests and more), then checks every finding against the code.
---

# Review Code

```
/review-code                  # This branch since origin/main, and uncommitted changes
/review-code --uncommitted    # Uncommitted changes only
/review-code <path>           # A file or folder
/review-code --pr 123         # A pull request on GitHub
/review-code --quick          # Only the reviewers that always run
/review-code --full           # Every reviewer
```

## 1. Find the changes

| Mode | Changes |
|---|---|
| Default | `git diff origin/main...HEAD`, `git diff HEAD` and untracked files, after `git fetch origin` |
| `--uncommitted` | `git diff HEAD` and untracked files |
| Path | The files, whole |
| `--pr` | `gh pr diff <number>` |

Read `AGENTS.md`. Breaking one of its rules is a finding.

## 2. Run the reviewers

Record `git status --porcelain`. Then start the reviewers in one message, as read-only subagents such as `Explore`.

Always:

| Reviewer | Looks for |
|---|---|
| Correctness | Wrong logic, missed cases, force unwraps and array indexes that can crash, errors swallowed by `try?` that the person should hear about |
| Simplicity | More code than the job needs, abstractions nothing uses, a second way to do what a helper already does |
| Rules | Anything `AGENTS.md` forbids: comments, dependencies, polling, event taps, network use, titles in logs or on disk |

By what changed:

| Changed | Reviewer | Looks for |
|---|---|---|
| `Action`, commands, tools, menus, buttons | Parity | A way in that is missing or behaves differently. App code that changes state or reaches outside without an `Action`. Missing samples, help or docs. Tests made weaker to pass. |
| `Desk`, `Workspaces`, `TileEngine`, `WindowManager` | Window safety | A window moved before its position is saved, or not put back on quit or after a crash. Apps that refuse a size, hang, or close a window midway. Displays that come and go. Full screen, minimized and fixed-size windows. |
| `TileEngine`, the socket, `Updater`, closures and queues | Threads | Accessibility calls on the main thread, one app blocking others, state touched from two threads, late answers applied to a newer state, retain cycles, observers never removed |
| `SavedDesk`, `Config`, `Preferences`, `Journal`, other `Codable` types | Saved files | New fields without a default, renamed cases, an older file that no longer loads, no test for one |
| `AITools`, `AIService`, `MCPServer`, `Socket`, `SetupFile` | AI and trust | A missing `needPermission`, names or titles that are not cleaned, input without limits, a change that cannot be undone, an import that turns on access |
| `StripView`, layout, tab switching | Speed | Work on every redraw or mouse move, a slower tab switch, calls that wait for another app |
| `Sources/TabtopUI` | Look and use | Light and dark, long names, many tabs, narrow displays, VoiceOver labels, plain text |
| `scripts`, `.github`, `Casks`, `Updater` | Release | Unquoted variables, deleting the wrong folder, secrets a pull request can reach, actions not pinned to a commit, anything that stops installed copies from updating |
| Tests, or new code without them | Tests | Behavior with no test, tests that cannot fail, waits for a fixed time, tests that depend on the Mac they run on or touch real windows |

`--quick` runs the first table only. `--full` runs both tables whole.

Give each reviewer the changes, the rules in `AGENTS.md` that apply, its row, and this:

```
Look for this kind of problem only. You may read the rest of the repository.

MUST FIX is only for: a crash, wrong behavior, lost windows or saved data, a security hole, a race, or a broken rule from
AGENTS.md. Give file:line, the exact steps or input that go wrong, and the fix. SHOULD FIX is for the rest that is worth doing.
Leave out taste. If you find nothing, say so.

Report findings only. Do not edit, create or delete any file. Do not start Tabtop or run the tabtop command.
```

Afterward, `git status --porcelain` must be the same as before. If not, find out what changed it before touching anything. It may be
the owner or another session.

## 3. Check what they found

Open the code and confirm every MUST FIX yourself. Drop or downgrade what you cannot confirm, and merge duplicates. Where it is
cheap, prove it with an existing test or a new one that fails.

## 4. Report

```markdown
## Code review: <what was reviewed>

### MUST FIX
| Problem | Where | Fix | Found by |

### SHOULD FIX
| Problem | Where | Fix | Found by |

### Checked and fine
### Verdict: APPROVED / NEEDS WORK
```

Then ask whether to fix all, MUST FIX only, or nothing. After fixing, run the affected tests with `make test FILTER=<class>`, then
`make check`. For a pull request that is not checked out here, offer the fixes as text instead. Post nothing on GitHub unless asked.

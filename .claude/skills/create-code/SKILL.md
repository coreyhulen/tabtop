---
name: create-code
description: Builds an approved plan from its saved file in .scratch/plans, one task at a time with tests, then runs the checks and reports.
---

# Create Code

```
/create-code <plan-file>          # Build the plan
/create-code <plan-file> --tdd    # Write each failing test first
/create-code                      # List the plans and ask
```

## 1. Read the plan from its file

Read the file and say which one you are building from. The owner may have edited it since it was discussed. If none was given, list
`.scratch/plans`, newest first, and ask.

Stop and ask if the plan is unclear, contradicts itself, or no longer fits the code.

## 2. Check where you are

Work in a worktree under `.worktrees` on its own branch, never in the main checkout. If there is none for this work:

```bash
git fetch origin
git worktree add .worktrees/<name> -b <name> origin/main
```

Copy the plan into the new worktree's `.scratch/plans`.

Read `AGENTS.md`. Its rules bind the code. The ones most often missed:

- Every feature goes through one `Action`, and reaches the app, the command and the MCP server in the same change.
- No comments in code. Only the license line at the top of each file.
- No dependencies.
- No em dashes, and US spelling.
- Nothing may start Tabtop, quit it, move real windows, or replace `dist` while it runs. "Safety" in `AGENTS.md` has the list.

## 3. Build one task at a time

1. Read the code it touches.
2. Make the change, following the patterns the plan names.
3. Add tests. The `add-tests` skill has the patterns.
4. Run them, and go on only when they pass:

```bash
make test FILTER=DeskTests
```

With `--tdd`, write the test first and watch it fail for the right reason.

Stay inside the plan. If a task needs something it did not foresee, say what and why before widening the change.

## 4. Check

```bash
make docs          # after a change to commands, tools or their help
make check         # always, it is what GitHub runs
make test FILTER=testRedrawIsFast    # after a change to the strip, since make check skips it
make test-threads  # after a change to threads, the engine or the socket
```

After a change to how something looks, run `make images` and look at the pictures in `.build/strip-previews`, in light and dark.
Commit the changed files in `docs/images` only if the look was meant to change. After a change to the icon, run `make icon`.

Run the make targets of one worktree one after another, since they share `.build`. Fix what fails in what you touched. If you cannot,
report it with its output. A task with failing tests is not done.

## 5. Hand over

Commit to the branch, push it and open its pull request, as "Ways of working" in `AGENTS.md` says. Never merge it.

Report:

- what was built, and any task that is not done and why
- each check that ran and its result
- the pictures, if the look changed
- anything done differently from the plan, and why
- what only the owner can check with real windows, step by step, using `make run` in this worktree

Suggest `/review-code` next.

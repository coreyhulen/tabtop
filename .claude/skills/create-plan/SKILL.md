---
name: create-plan
description: Researches the code, writes an implementation plan, and saves it to .scratch/plans/YY-MM-DD-NN-<feature-name>.md before asking for approval. Use before building a feature or a change that spans several files.
---

# Create Plan

Plan a change before building it, and save the plan where it can be read, edited and built from later.

```
/create-plan <request>
```

## 1. Enter plan mode

Enter plan mode before any research, if the tool has one. While planning, write nothing but the plan.

## 2. Research

- Read `AGENTS.md`. A plan that breaks one of its rules is wrong however well it reads.
- Find how the code already does something similar, and note `file:line` for the patterns to follow.
- Check that every function, file and macOS call the plan relies on exists.
- Ask the owner about anything that the request and the code cannot settle.

## 3. Write the plan

Use whatever form fits. It always names:

- **The three ways in.** For anything a person can do: the `Action`, the command, the MCP tool, and the menu item, button or
  gesture. If one seems not to fit, ask. An exception in `Sources/TabtopControl/Parity.swift` needs the owner's approval first.
- **AI permission.** Whether the tool needs `needPermission`, and why.
- **Where decisions live.** Decisions go in `Sources/TileCore` as plain types, where tests reach them. `WindowManager` only
  carries out plans.
- **Saved files.** If anything saved changes, how files from older versions still load, and the test for it.
- **Tests.** Which test classes get new tests, and which existing ones the change can break.
- **Looks.** If the look changes, which pictures in `.build/strip-previews` to check, in light and dark.
- **Docs.** What changes in `docs/guide.md`, and that `make docs` updates `docs/commands.md`.
- **What only the owner can check.** Anything that needs real windows, since AI apps may not start Tabtop.

## 4. Save the plan

Save it as `.scratch/plans/YY-MM-DD-NN-<feature-name>.md` in the current worktree. `NN` counts that day's plans from `01`, and the
name is in kebab-case, such as `.scratch/plans/26-12-26-01-tab-search.md`.

Plans stay out of Git. The repository is public, and `docs` is also the web page. The folder goes away with the worktree.

Confirm that the file is there and tell the owner its full path. If plan mode has its own file, write the same text there. If plan
mode refuses this file, writing it is the first step after approval.

## 5. Ask for approval

Leave plan mode and wait for the answer. If the owner wants changes, change the saved file too.

After approval, build from the file and not from memory, since the owner may have edited it. `/create-code <file>` does this, and
`/review-plan <file>` can check the plan first.

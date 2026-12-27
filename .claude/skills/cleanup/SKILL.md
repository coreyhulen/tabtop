---
name: cleanup
description: Removes worktrees under .worktrees whose pull request is merged, with their local and remote branches, and updates the main checkout. Surveys every worktree first and touches only those the owner picks. Never touches the main checkout, unmerged work, uncommitted changes, or a worktree that something is still using.
---

# Cleanup

Each piece of work has a worktree under `.worktrees`, a branch and a pull request. This removes the worktree and both
branches once the pull request is merged.

```
/cleanup              # Survey, then ask which to remove
/cleanup <folder>     # Remove one, if the survey says READY
```

To delete only build files, this is the wrong skill.

## 1. Survey

```bash
.claude/skills/cleanup/survey.sh
```

It changes nothing except that it fetches from GitHub. Show the owner its table.

| Status | Meaning |
|---|---|
| `READY` | A merged pull request holds every commit, and nothing is uncommitted. The only status that may be removed. |
| `PROTECTED` | The main checkout. Never removed. |
| `IN_USE` | A program runs from it, a terminal or AI session is in it, or the `tabtop` command or an AI app points to it. |
| `DIRTY` | It has uncommitted changes. |
| `OPEN_PR` | Its pull request is open. |
| `NEW` | It has no commits that `main` lacks. Someone may have just started there. |
| `UNMERGED` | It has commits that its merged pull request lacks. |
| `NO_PR` | No pull request holds its commits. |
| `MISSING` | The folder is gone but Git still lists it. |

Pull requests are squashed when they merge, so `git branch --merged` does not see them. The survey compares commits with the
pull requests on GitHub instead. Branch names do not decide it, because the name here and the name on GitHub can differ.

## 2. Ask

Ask which `READY` worktrees to remove. Say that this also deletes their branches here and on GitHub. Before asking, list what
each one's `.scratch` holds, because it is ignored by Git and exists nowhere else:

```bash
find <main>/.worktrees/<folder>/.scratch -type f 2>/dev/null
```

The survey looks for each worktree in the setup files of the AI apps that Tabtop has steps for. It cannot know every app or every
place a setup is kept. Where it says "it has a built Tabtop", ask whether any AI app, script or link uses that copy, and remove the
worktree only after the owner says that none does. Never print the setup files, since they can hold keys, and never change them.

Offer to copy anything worth keeping, such as a plan, into the main checkout's `.scratch`. For any other status, say what is in
the way and leave it to the owner. Never discard, stash or commit someone's changes to make a worktree `READY`.

## 3. Remove

Work from the main checkout, which is the first line of `git worktree list`. A worktree cannot be removed from inside, so if this
session is in one that is to be removed, leave it first.

Run the survey again right before removing, and go on only with those that are still `READY`. For each:

```bash
git -C <main> worktree remove .worktrees/<folder>
git -C <main> branch -D <branch>
```

- Do not add `--force`. Git ignores `.build`, `dist` and `.scratch` when it decides, so a refusal means there is real work.
- `-D` is needed because of squashing, and safe because the survey found every commit in a merged pull request. Skip it for a
  detached worktree.

Then delete the branch on GitHub, by the name the pull request has, and only if nobody pushed to it after the merge:

```bash
gh pr view <number> --json headRefName,headRefOid
git -C <main> ls-remote --heads origin <headRefName>
git -C <main> push origin --delete <headRefName>
```

Skip the last command if the second shows nothing, or a commit other than `headRefOid`.

## 4. Update the main checkout

If it is on `main` and clean:

```bash
git -C <main> fetch --prune origin
git -C <main> pull --ff-only origin main
```

If it cannot fast-forward, stop and say so. Someone committed to `main` here, and the owner decides what happens to that.

## 5. Report

List what was removed, with the pull request of each, what was kept and why, and the commit that `main` is on now.

## Never

- Quit Tabtop, or remove a worktree it runs from, to get past `IN_USE`.
- Run `make clean` or `make uninstall`, here or in a worktree.
- Delete a worktree folder with `rm`. If `git worktree remove` fails, report what it said.

---
name: security-review-all
description: Security audit of all of Tabtop. Looks for holes in the local socket, the MCP server and AI permissions, setup import, updates, the install script, saved files and the release workflow, proves each one against the code, and reports them by impact with a fix. Use before a release, now and then, or when asked to find security holes. Read-only.
---

# Security Review

Tabtop holds the Accessibility permission, so whoever controls it can move and focus windows of every app. It takes orders from a
socket, from AI apps and from files, and it replaces itself with downloads. Find real holes with a path from an attacker to harm,
not a list of good practices.

This is read-only. Do not edit, commit or push. Do not go online, start Tabtop, connect to its socket or run the `tabtop` command.

```
/security-review-all            # Everything
/security-review-all <path>     # One file or folder
/security-review-all --diff     # Only what changed since origin/main
```

If a hole is found, say so only to the owner. The repository is public, so no issue, pull request or commit message may describe one
that is not fixed and released, unless the owner says so.

## 1. Know the ways in

Read `AGENTS.md`, above all "Safety". Every rule there is a claim to break.

| Way in | Attacker | Where |
|---|---|---|
| Control socket | Another user on this Mac, or a sandboxed app | `Sources/TabtopControl/Socket.swift`, `Service.swift` |
| MCP server and tools | An AI app that was misled by text it read | `Sources/TabtopControl/MCPServer.swift`, `AITools.swift`, `AIService.swift`, `ApplyLayout.swift` |
| Names and titles | A web page or program that picks its own window title or app name | `AIText` in `AIService.swift`, `Runner.swift`, `AppNames.swift` |
| Setup files | Someone who sends a file to import | `Sources/TabtopControl/SetupFile.swift`, `Sources/TileCore/Config.swift` |
| Updates | Someone who controls the network or a GitHub release | `Sources/TabtopUI/Updater.swift`, `Outside.swift` |
| Install and Homebrew | The same, and other users of this Mac | `scripts/install.sh`, `Casks/tabtop.rb`, `CommandLink.swift` |
| Saved files | Another program of this user | `StateStore.swift`, `Journal.swift`, `AIConnections.swift` |
| Building and releasing | The author of a pull request, or of an action it uses | `.github/workflows`, `scripts/release.sh`, `scripts/build-app.sh` |

A program that already runs as this user without a sandbox can do most of this without Tabtop. It matters only where Tabtop gives it
something new, such as what the Accessibility permission allows.

## 2. Hunt

Start one read-only subagent, such as `Explore`, for each of these, in one message. With a path or `--diff`, keep only those that
fit. Give each the table above and ask for `file:line` and the attack, step by step.

1. **Socket.** Who can connect, the mode of the folder and the socket, the check of the peer's user, races while the socket is made or
   replaced, links in its place, requests that are too long or never end, and too many connections.
2. **AI permission.** A tool that changes something protected without `needPermission`. A way for an AI app to turn on its own access,
   directly, by import, by `apply_layout`, or by undo. The command used to get past a limit on the tools. A dry run that changes
   something.
3. **Text from other programs.** Titles or names that reach an AI app or a terminal without cleaning: escape codes, invisible
   characters, text that poses as instructions. Titles shared while the setting is off, or while names are hidden in recordings.
4. **Input.** Setup files and tool input with huge numbers, deep nesting, repeated ids, NaN or empty lists that crash Tabtop, above
   all while windows are parked off screen.
5. **Updates and install.** Addresses that are not checked, the signature checked on something other than what is installed, a change
   between check and use, going back to an older version, links or paths in the zip, quoting in shell commands, temporary folders
   others can write to.
6. **Privacy.** Titles, app names or paths in logs, saved files, errors or exports. Network use other than for updates. Backups and
   saved files that others can read.
7. **Release.** Secrets that a pull request can reach, tags or titles put into shell commands, actions not pinned to a commit, wide
   permissions, artifacts swapped between jobs, and a release from something other than `main`.

End each prompt with: "Report findings only. Do not edit, create or delete any file. Do not go online, start Tabtop, connect to its
socket or run the tabtop command."

## 3. Prove it

For each candidate, follow the input through the code to the harm, and drop it if any check on the way stops it. Say where the attacker
has to be. Where it is cheap, run a test that already covers it, or a throwaway test with a crafted input, using the made-up host and a
socket in a temporary folder. Write it in a separate temporary worktree, so that this one stays as it was, and remove that worktree
afterward.

Mark each CONFIRMED, or PLAUSIBLE if it depends on something you could not check. Drop what the docs say is deliberate, and what
leads nowhere.

## 4. Report

By impact, then by certainty. For each: title and severity, `file:line`, who can do it, the steps, what they get, the smallest fix, and
the test that would hold it.

End with what you checked and found sound, and what you could not check. Offer to fix the confirmed ones. Do not fix them unasked.

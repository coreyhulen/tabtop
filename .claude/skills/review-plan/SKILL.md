---
name: review-plan
description: Checks an implementation plan before any code is written, with parallel read-only reviewers. By default asks whether it can be built, and with --spec whether it is the right thing to build. Reports the few problems that matter.
---

# Review Plan

```
/review-plan <plan-file>                        # Can this be built?
/review-plan <plan-file> --spec                 # Is this the right thing to build?
/review-plan <plan-file> --req <requirements>   # Compare with the original request
/review-plan <plan-file> --quick                # One reviewer instead of several
```

For a large feature, run `--spec` first. There is no point checking how to build the wrong thing.

## 1. Gather

Read the plan, `AGENTS.md`, the code the plan names, and the original request if there is one.

## 2. Run the reviewers

Each reviewer asks one question and has not seen how the plan was written. Use read-only subagents, such as `Explore`, and start
them all in one message. With `--quick`, use one for all questions.

Always:

| Reviewer | Asks |
|---|---|
| Design | Are there missing steps, impossible orders, contradictions, or states nobody handles? |
| Simplicity | What can be cut? What is built for a need nobody has yet? |

With `--spec`, add only this one:

| Reviewer | Asks |
|---|---|
| Requirements | Is every part of the request covered? Can each be checked? Is what is left out stated? Which assumptions would surprise the owner? |

Otherwise add those that fit:

| The plan touches | Reviewer | Asks |
|---|---|---|
| Anything a person can do | Parity | Do the app, the command and the MCP server all get it, through one `Action`, with samples, help and docs? |
| Windows, displays, parking | Window safety | Is the position saved before anything moves? Does every window come back on quit and after a crash? What if an app refuses the size, hangs, or closes the window midway? What about full screen, a display being unplugged, and fixed-size windows? |
| `Sources/TileEngine`, focus, events | Threads and speed | Does an app that hangs delay only itself? Does it poll? Does it make a tab switch slower? |
| `SavedDesk`, `Config`, `Journal`, other saved files | Saved files | Do files from older versions load? What does an older version do with a new file? |
| MCP tools, the socket, import | AI and trust | Which permission does it need? Are names and titles from other programs cleaned? Can it be undone? |
| Strip, menus, Settings, layout editor | Look and use | Does it work in light and dark, with many tabs, long names, narrow displays and VoiceOver? Is the text plain? |
| Updates, signing, the release workflow | Release | Do installed copies still find and accept updates? Can a pull request reach a secret? |

Give each reviewer the plan, the rules in `AGENTS.md` that apply, its question, and this:

```
You may read the repository to check what the plan claims.

MUST FIX is only for: a missing step that makes it impossible, lost windows or lost saved data, a security hole, a guess the
person building it would have to make, or a broken rule from AGENTS.md. Everything else is SHOULD FIX or not worth raising.

Answer with MUST FIX (what breaks, and the fix), SHOULD FIX, what to cut, and a verdict.
Report findings only. Do not edit, create or delete any file. Do not start Tabtop or run the tabtop command.
```

## 3. Check what they found

Check every MUST FIX against the plan and the code yourself. Drop or downgrade what you cannot confirm.

## 4. Report

```markdown
## Plan review: <plan>

### MUST FIX
| Problem | What breaks | Fix | Found by |

### SHOULD FIX
### Leave for later
### Rejected, and why

### Verdict: READY / NEEDS WORK / RETHINK
```

READY means nothing is left under MUST FIX. RETHINK is for a flaw in the idea itself.

Then ask whether to put the fixes in the plan: all, MUST FIX only, or none. Change only the parts they affect.

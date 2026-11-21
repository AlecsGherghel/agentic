---
name: handoff
description: Write a short handoff note for the current repo (.docs/SESSION.md) so the next session — in any tool, on this machine — resumes where this one stopped. Use at the end of a working session, when switching projects, or when the stop hook asks for it.
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git rev-parse:*), Bash(date:*), Bash(mkdir:*), Bash(cat:*), Read, Write, Edit, Grep, Glob
---

# handoff

Close a session. Write down what the next session needs. Keep it short and factual.
The note is for your future self. It is not a report.

## 1. Gather what actually happened

- Run `git rev-parse --show-toplevel` to find the repo root. Work only inside it.
- Run `git log --oneline` for the commits since the session started. Run `git status --short`.
- List the checks you ran in this session and what they said. If you ran none,
  say so plainly. Do not imply a verification that did not happen.

## 2. Write `<repo-root>/.docs/SESSION.md`

Overwrite the file. It holds the *current* state. It is not a log. Keep it under one screen:

```markdown
# Session handoff — <YYYY-MM-DD>

**Goal:** <one sentence: why this session ran>
**Branch:** <branch> (<ticket key, if any>)
**Session:** <session id, if you know it>

## Done
- <one change, in plain words, with a file or commit anchor>

## Verified
- <one check and its result, or "none run">

## Next
1. <the next concrete step>
2. <the step after it>

## Open questions / blockers
- <one decision the user must make, or one blocker>
```

Also append the same content to
`<repo-root>/.docs/sessions/<YYYY-MM-DD-HHMM>.md`. This keeps the history.

## 3. Keep it out of git

Skip this when the repo already tracks `.docs/` — `git ls-files
--error-unmatch .docs` succeeds. It committed the folder on purpose, and an
exclude entry there leaves every *new* file under `.docs/` untracked and
silently uncommitted. Otherwise check `<repo-root>/.git/info/exclude` for a
`.docs/` entry and append one if missing. Never touch the tracked
`.gitignore`.

## 4. Report

Tell the user that you wrote the file. Give the user the one line that resumes
this work later:

> Next session: "read `.docs/SESSION.md` and continue."

If you know the session ID, tell the user that `claude --resume <id>` reopens this
exact conversation. Suggest a name for it with `/rename <project> <ticket>
<short topic>`. The name makes the resume picker searchable.

## Notes
- Overwrite `SESSION.md` every time. The dated copies under
  `.docs/sessions/` hold the history.
- Never write anything outside `.docs/`. This is the whole footprint of this
  skill.
- The stop hook asks for this once per session when files changed. If you write the
  note, the hook accepts it. If you tell the user you skip it, the hook also accepts that.

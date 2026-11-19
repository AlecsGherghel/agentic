---
name: handoff
description: Write a short handoff note for the current repo (.docs/SESSION.md) so the next session — in any tool, on this machine — resumes where this one stopped. Use at the end of a working session, when switching projects, or when the stop hook asks for it.
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git rev-parse:*), Bash(date:*), Bash(mkdir:*), Bash(cat:*), Read, Write, Edit, Grep, Glob
---

# handoff

Close a session by writing down what the next one needs. Short and factual —
this is a note to your future self, not a report.

## 1. Gather what actually happened

- `git rev-parse --show-toplevel` for the repo root; work only inside it.
- `git log --oneline` since the session started, plus `git status --short`.
- Which checks you ran in this session and what they said. If you ran none,
  say that plainly — do not imply verification that did not happen.

## 2. Write `<repo-root>/.docs/SESSION.md`

Overwrite it — it is the *current* state, not a log. Keep it under a screen:

```markdown
# Session handoff — <YYYY-MM-DD>

**Goal:** <one line: what this session was for>
**Branch:** <branch> (<ticket key, if any>)
**Session:** <session id, if you know it>

## Done
- <what changed, in plain words, with file or commit anchors>

## Verified
- <checks that ran and their result — or "none run">

## Next
1. <the very next concrete step>
2. <then this>

## Open questions / blockers
- <decisions the user must make, or what is blocking>
```

Also append the same content, with a date suffix, to
`<repo-root>/.docs/sessions/<YYYY-MM-DD-HHMM>.md` so history is kept.

## 3. Keep it out of git

Skip this when the repo already tracks `.docs/` — `git ls-files
--error-unmatch .docs` succeeds. It committed the folder on purpose, and an
exclude entry there leaves every *new* file under `.docs/` untracked and
silently uncommitted. Otherwise check `<repo-root>/.git/info/exclude` for a
`.docs/` entry and append one if missing. Never touch the tracked
`.gitignore`.

## 4. Report

Tell the user the file was written, and give them the one line that resumes
this work later:

> Next session: "read `.docs/SESSION.md` and continue."

If the session ID is known, mention that `claude --resume <id>` reopens this
exact conversation, and suggest naming it with `/rename <project> <ticket>
<short topic>` so the resume picker is searchable.

## Notes
- Overwrite `SESSION.md` every time; the dated copies under
  `.docs/sessions/` are the history.
- Never write anything outside `.docs/` — that is the whole footprint of this
  skill.
- The stop hook asks for this once per session when files changed. Writing the
  note satisfies it; so does telling the user you are skipping it.

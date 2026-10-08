---
name: journal
description: Append a dated entry to this repo's HISTORY.md (or another local journal) recording what was decided and built, why, and what is still open. Use at the end of a working session on a repo that keeps a journal, or when the user asks to log, journal, or write up what was done.
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git rev-parse:*), Bash(cat:*), Bash(date:*), Read, Edit, Write, Grep, Glob
---

# journal

Record the decisions, not the diff. Git already has the diff.

## 1. Find the journal

Look for `HISTORY.md`, `JOURNAL.md`, or `CHANGELOG.local.md` at the repo root.
If none exists, ask before creating one, and say where it will live and whether
it will be tracked.

Read the top of the file first and match its conventions exactly: newest entry
first or last, heading format, date format, separators.

## 2. Write the entry

One entry per session, dated. Cover, briefly:

- **What was decided**, and the reason, especially where the reason is not
  visible in the code.
- **What was built**, in words a future reader can scan.
- **What was verified** — which checks ran and what they said.
- **What deviated** from the plan, and why. A deliberate deviation recorded is
  worth ten rediscovered later.
- **What is still open** — blockers, decisions waiting on the user, next step.

Absolute dates, never "yesterday" or "last week". Do not restate what the code
or git history already says. Do not inflate: if a session produced one decision
and no code, the entry is two lines.

## 3. Respect tracking

If the journal is excluded from git (check `.git/info/exclude` and
`.gitignore`), keep it that way and do not offer to commit it. If it is
tracked, say so, since the entry will be visible to the team.

## 4. Report

Say which file was appended to, how many lines, and whether it is tracked.

## Notes
- Correct an earlier entry that turned out to be wrong by adding a line to
  today's entry saying so. Never rewrite history silently.
- This pairs with `/handoff`: the handoff is for the next session, the journal
  is for next month.

---
name: check
description: Run this project's own lint, type, and test commands from .agentic/harness.yml, fix what fails within a bounded loop, and report the result honestly with real output. Use before claiming work is done, before opening a PR, and whenever the user asks to check, verify, or validate the current changes.
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git rev-parse:*), Bash(git merge-base:*), Bash(bin/agentic growth:*), Bash(agentic growth:*), Read, Edit, Write, Grep, Glob
---

# check

Verify the working tree against the project's own checks. "Done" means these
ran and passed, never that they probably would.

## 1. Find the commands

Read `<repo-root>/.agentic/harness.yml`. Use `check.quick` (lint and types)
and `check.full` (tests).

If that file does not exist, do **not** guess. Detect the obvious candidates
from `package.json` scripts, a `Makefile`, `pyproject.toml` or `Cargo.toml`,
show the one or two you would run, and ask the user to confirm. Offer to
record the answer by running `/init-context`, which writes the file.

## 2. Run quick, then full

Run the quick command first because it fails fastest. Run the full one only if
quick passes, unless the user asked for everything.

These commands are not pre-approved, so expect one permission prompt per repo.
Mention that adding the exact commands to that repo's
`.claude/settings.local.json` allow-list stops the prompting.

## 3. Fix what fails, within limits

Summarize each failure as `file:line — what is wrong`. Then fix, for at most
**three rounds**, re-running only the failing command between rounds.

While fixing:
- Never weaken a test, loosen an assertion, delete a case, or add a skip to
  make something pass. If a test looks genuinely wrong, say so and stop.
- Never disable a lint rule inline to silence it unless the user agrees.
- Keep every edit to the failure at hand. No drive-by refactoring.
- If three rounds do not clear it, stop and report rather than continuing.

## 4. Report

State plainly which commands ran and what each returned, what you fixed in one
line each, what is still failing with the **raw output** of the last failure,
and anything you did not run and why.

End with how much the change grew. When `bin/agentic` exists at the repo root
run `bin/agentic growth`, else `agentic growth` when it is on PATH, and report
its line, which has this shape:

```
Growth: code +A −R, tests +T −U, [docs +D −E, ]in N files (K new); budget W/B
```

W is code lines plus half the test lines. Add
`new dependencies: <names or none>` from the diff of any package manifest. With
neither command available, fall back to the diff against the merge base with
the default branch (`HEAD` on the default branch):

```
Growth: +<added> −<removed> lines in <n> files, <k> new files, new dependencies: <names or none>
```

taking line counts from `git diff --shortstat <base>`, new files from
`git status --porcelain` (`??` and `A`) plus `git diff --name-status <base>`
(`A`). The budget is `budget.lines` in `harness.yml`, 300 when that is `~` or
absent, and `0` means none; over it, add a line saying so. It is a warning,
not a failure: say whether the size is needed, or what could be cut. The stop
hook asks the same question once a session, so do not repeat it if it already
has.

Never report success for a command you did not actually run. If nothing could
run, say exactly that. "Unverified" is a valid, useful answer.

## Notes
- Other skills call this one by name, so keep the report short and factual.
- A failing check is information, not an emergency. Report it, don't route
  around it.

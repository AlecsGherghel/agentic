---
name: fix-ci
description: Diagnose a failing CI run for the current branch's pull request — fetch the failing job logs, reproduce the failure locally, fix it, and re-run the project's checks. Stops before pushing. Use when CI is red, a PR check fails, or the user asks why the build broke.
argument-hint: "[PR number or run URL] (defaults to the current branch's PR)"
allowed-tools: Bash(gh pr view:*), Bash(gh pr checks:*), Bash(gh run view:*), Bash(gh run list:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Read, Edit, Write, Grep, Glob, AskUserQuestion
---

# fix-ci

Turn a red pipeline into a local, understood, fixed failure. Never push.

## 0. Inputs

Arguments: $ARGUMENTS — a PR number, a run URL, or nothing. With nothing, use
`pr:` from the `.docs/*/TASK.md` whose `branch:` is the current branch, else
the current branch's PR.

## 1. Find what failed

- The PR and its check states.
- The failing run, then its failing jobs' logs — fetch only the failing steps,
  not the whole log.
- Name each distinct failure: which job, which step, which test or rule.

If everything is green, say so and stop. If the failure is infrastructure
rather than code — runner died, registry timeout, expired credential — say that
plainly and do not invent a code fix.

## 2. Reproduce locally before changing anything

Map the failing CI step to the local command from `.agentic/harness.yml`. Run
it and confirm you see the same failure.

If it passes locally, the difference is the environment. Look for the usual
causes and report which one it is: a different language version, a missing
environment variable, test ordering or shared state, a timezone or locale
difference, a dependency resolved differently by the lockfile, or a file that
exists locally but is not committed. Say which, and stop if the fix belongs in
CI configuration rather than the code.

## 3. Fix the cause

Fix the actual cause, at most three rounds, re-running the reproduced command
between them. The `/check` rules apply: never weaken a test or silence a lint
rule to make the pipeline green, and keep the change scoped to the failure.

## 4. Verify

Run `/check`. Where the failure was environment-shaped, also state what makes
you believe CI will now agree — the same version pin, the same seed, the
committed file.

## 5. Report and stop

Say which jobs failed and why, how you reproduced it, what you changed, what
the local checks now say, and that nothing has been pushed. Pushing the fix is
a separate confirmed step, and the outbound guard will ask for it anyway.

## Notes
- A failure you cannot reproduce is a finding, not a licence to guess. Report
  the environment difference instead of patching blindly.
- Re-running a job to see if it passes is an outbound action and needs
  confirmation. Prefer fixing flakiness over retrying it.

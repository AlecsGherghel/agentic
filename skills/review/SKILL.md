---
name: review
description: Review a pull request or the current branch against this project's own invariants, then general correctness and tests, and report severity-bucketed findings with file:line anchors. Read-only — never edits, comments, or pushes. Use when asked to review a PR, check a branch before opening one, or give feedback on proposed changes.
argument-hint: "[PR number or URL, or a branch] (defaults to the current branch)"
allowed-tools: Bash(gh pr view:*), Bash(gh pr diff:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git status:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git merge-base:*), Read, Grep, Glob, AskUserQuestion
---

# review

Review the change the way a careful colleague would: grounded in this
codebase, verified before stated, and honest about what you did not cover.

**Read-only.** No edits, no commits, no PR comments, no pushes. If the user
wants fixes applied, that is `/check` or a separate request. If they want the
review posted, that is a separate, explicitly confirmed step.

## 0. Inputs

Arguments: $ARGUMENTS — a PR number or URL, a branch name, or nothing.

- Nothing → the PR for the current branch, else the diff against the default
  branch.
- A PR that cannot be resolved → say so and ask. Never review a guess.

## 1. Gather the change

- PR metadata and diff when there is a PR; otherwise `git diff` against the
  merge base with the default branch.
- Commit subjects, so you can see the intended shape of the work.
- The diff size. If it is large, review the highest-risk files first — access
  control, migrations, money, anything security-adjacent — and say at the end
  which files you did not read closely.

## 2. Load this project's invariants

Read `.agentic/context.md`, especially its **Review invariants** section, and
the path named by `review` in `.agentic/harness.yml` if set. These are the
rules that actually matter here, and they outrank generic advice.

If neither exists, say so once, review on general grounds, and offer to record
the project's invariants by running `/init-context`.

## 3. Delegate the reading when the diff is wide

For a diff spanning several areas, hand each area to the `reviewer` subagent
and merge the results. For a small diff, just read it yourself. Either way the
verification rules below still apply to every finding.

## 4. Review in this order

1. **Intent** — does the diff do what the title and ticket claim? Scope creep?
   Anything claimed but missing?
2. **Project invariants** — the rules from step 2, every one the diff touches.
3. **Correctness** — access control and tenancy, data loss, money and
   rounding, migrations, transactions, N+1 queries, error handling, time
   zones, secrets, injection, concurrency.
4. **Style** — only where it deviates from the surrounding code. Never
   recommend renaming existing symbols as part of an unrelated change.
5. **Tests** — is the new branch covered, is there a regression test for a
   fix, do the assertions assert anything?

## 5. Verify every finding before writing it

- Re-read the whole function. The guard you think is missing may be in the
  caller, a mixin, or a base queryset.
- Grep for an existing helper before saying something should be extracted.
- If you cannot confirm it, drop it or move it to **Questions**, phrased as a
  question — never as an assertion.

## 6. Report

```
## <PR #n or branch> — <title>
<one line: what this change does, in project terms>
<files changed, +adds/-dels>

### Blocking
- `path:line` — what is wrong → why it matters → suggested fix

### Should fix
### Nits
### Questions

### Verdict
<Approve / Approve with comments / Request changes> — one or two sentences
```

Omit empty buckets. Every finding carries a `file:line`. State what you did not
cover. If the change is clean, say so briefly and do not invent findings.

## Notes
- Severity is blast radius: cross-tenant exposure, money errors, and data loss
  outrank style every time.
- A confident false positive costs more than a missed nit.
- `/create-pr` runs this before its push gate, so keep the output compact.

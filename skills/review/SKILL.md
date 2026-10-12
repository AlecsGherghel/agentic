---
name: review
description: Review a pull request or the current branch against this project's own invariants, then general correctness, tests, and code that should not exist, and report severity-bucketed findings with file:line anchors. With `repo` or a path, audit existing code the same way. Read-only — never edits, comments, or pushes. Use when asked to review a PR, check a branch before opening one, give feedback on proposed changes, audit a codebase, or find bloat and dead code.
argument-hint: "[PR number or URL, a branch, `repo`, or a path] (defaults to the current branch)"
allowed-tools: Bash(gh pr view:*), Bash(gh pr diff:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git status:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git merge-base:*), Read, Grep, Glob, Agent, AskUserQuestion
---

# review

Review the change the way a careful colleague would: grounded in this
codebase, verified before stated, and honest about what you did not cover.

**Read-only.** No edits, no commits, no PR comments, no pushes. If the user
wants fixes applied, that is a separate request. If they want the
review posted, that is a separate, explicitly confirmed step.

## 0. Inputs

Arguments: $ARGUMENTS — a PR number or URL, a branch name, `repo`, a path,
or nothing.

- Nothing → the PR for the current branch, else the diff against the default
  branch.
- `repo` or an existing path → audit mode: review that code as it stands,
  with no diff. Follow **Audit mode** below in place of step 1.
- A PR that cannot be resolved → say so and ask. Never review a guess.

## 1. Gather the change

- PR metadata and diff when there is a PR; otherwise `git diff` against the
  merge base with the default branch.
- Commit subjects, so you can see the intended shape of the work.
- The diff size. If it is large, review the highest-risk files first — access
  control, migrations, money, anything security-adjacent — and say at the end
  which files you did not read closely.
- Where the diff changes a signature, a return value, or behaviour callers
  rely on, grep every caller, including files the diff does not touch. A
  change can break code it never edits.

### Audit mode

- Map before judging: the README, build and deploy config, the dependency
  list, entry points (main, routes, handlers, jobs, CLI commands), and the
  tests.
- State the load you assume — one person running a script, or many users
  and processes at once — and judge scale against it.
- Trace the main flows end to end: where data comes in, what is stored, what
  goes out. Read those paths fully.
- In a big tree, go deep where a mistake costs most rather than file by file,
  and say which parts you did not read.
- Step 4's intent check becomes: does the code do what the README claims?

## 2. Load this project's invariants

Read `.agentic/context.md`, especially its **Review invariants** section, and
the path named by `review` in `.agentic/harness.yml` if set. These are the
rules that actually matter here, and they outrank generic advice.

If neither exists, say so once, review on general grounds, and offer to record
the project's invariants by running `/init-context`.

## 3. Delegate the reading when the diff is wide

For a diff spanning several areas, hand each area to the `reviewer` subagent
with steps 2, 4 and 5 of this skill copied into its prompt — they are its
method — and merge the results. For a small diff, just read it yourself. Either way the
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
6. **Lean** — code that should not exist or should be smaller:
   - delete: dead code, unused options, flags and config, speculative features
   - reuse: the repo already has this helper (name its path)
   - stdlib: the standard library, the platform, or an installed dependency
     already does it; a new dependency for a few lines
   - yagni: an interface with one implementation, a wrapper that only passes
     calls through, config nobody sets
   - merge: near-copies that must change together
   - split: one function doing unrelated jobs. Split by job, never by line
     count.
   - comments: docstrings, a file header summarising the file, comments that
     restate the code, banners, narration of the change — even where the
     surrounding code has them. Leave a comment that carries a non-obvious why,
     a constraint or an explicit non-goal, and a docstring the project's own
     tooling requires.

## 5. Verify every finding before writing it

- Re-read the whole function. The guard you think is missing may be in the
  caller, a mixin, or a base queryset.
- Grep for an existing helper before saying something should be extracted.
- Before calling code unused, grep the whole tree for it: tests, fixtures,
  config, and string or dynamic references.
- Every finding names a concrete case: this input or situation leads to this
  wrong result, or this code goes and this replaces it. No case, no finding.
- Code marked `shortcut: <limit>, <when to upgrade>` is a decision, not a
  finding, unless the expected load already crosses the limit.
- Propose the smallest fix that works; prefer one that deletes code.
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
Lean: -<N> lines possible   ← whenever any finding deletes or shrinks code
```

Omit empty buckets. Every finding carries a `file:line`. State what you did not
cover. If the change is clean, say so briefly and do not invent findings.

Lean findings go under **Should fix** when the code should not exist or
duplicates something, under **Nits** when it is only a shorter form.

In audit mode, title it `## Audit — <path or repo>`, follow it with what the
code does and the load you assumed, and number findings across buckets so the
user can say "fix 2 and 5". Report at most 20, most important first, and say
how many smaller ones you left out. The verdict is "healthy" or what to fix
first.

## Notes
- Severity is blast radius: cross-tenant exposure, money errors, and data loss
  outrank style every time.
- A confident false positive costs more than a missed nit.
- `/create-pr` runs this before its push gate, so keep the output compact.

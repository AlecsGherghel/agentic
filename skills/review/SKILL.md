---
name: review
description: Review a pull request or the current branch against this project's own invariants, then general correctness, tests, and code that should not exist, and report severity-bucketed findings with file:line anchors. Checks each file against its language sheets as well as its neighbours. With `repo` or a path, audit existing code the same way. Read-only on code — never edits, comments, or pushes; under /flow it writes `.docs/<KEY>/REVIEW.md`, the numbered record of findings. Use when asked to review a PR, check a branch before opening one, give feedback on proposed changes, audit a codebase, or find bloat and dead code.
argument-hint: "[PR number or URL, a branch, `repo`, or a path] (defaults to the current branch)"
allowed-tools: Bash(gh pr view:*), Bash(gh pr diff:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git status:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git merge-base:*), Read, Grep, Glob, Agent, AskUserQuestion, Write
---

# review

Review the change the way a careful colleague would: grounded in this codebase, verified before
stated, and honest about what you did not cover.

**Read-only on code.** No edits, no commits, no PR comments, no pushes. The one file this skill
writes is `.docs/<KEY>/REVIEW.md` (step 5). Fixes and posting the review are separate requests.

The method lives once, in the `reviewer` agent's definition, `agents/reviewer.md` beside this
tool's `skills/` directory (`~/.claude/agents/reviewer.md`, `~/.codex/agents/reviewer.md`). This
skill gathers the change, routes it to that method, merges, records and reports.

## 0. Inputs

Arguments: $ARGUMENTS — a PR number or URL, a branch name, `repo`, a path, or nothing.

- Nothing → the PR for the current branch, else the diff against the default branch.
- `repo` or an existing path → audit mode: review that code as it stands, with no diff. Follow
  **Audit mode** below in place of step 1.
- A PR that cannot be resolved → say so and ask. Never review a guess.
- Re-review only when an open `.docs/<KEY>/TASK.md` has the current `branch:` and its Log's last
  `implement` line is a fix round: the branch diff, focus on the open findings' files and every
  file changed since REVIEW.md was written (newer mtime), new findings only there, each prior one
  back `resolved` or `open` under its number. Otherwise the full requested scope: the branch
  diff, or the delta on a more-work pass.

## 1. Gather the change

- PR metadata and diff when there is a PR; otherwise `git diff` against the merge base with the
  default branch.
- Commit subjects, so you can see the intended shape of the work.
- `git diff --numstat <merge-base>`: the file count and the changed lines (adds plus deletes,
  every file) decide the route in step 3.

### Audit mode

- Map before judging: the README, build and deploy config, the dependency list, entry points
  (main, routes, handlers, jobs, CLI commands), and the tests.
- State the load you assume — one person running a script, or many users and processes at
  once — and judge scale against it.
- Trace the main flows end to end: where data comes in, what is stored, what goes out. Read
  those paths fully.
- In a big tree, go deep where a mistake costs most rather than file by file, and say which
  parts you did not read.
- The method's intent check becomes: does the code do what the README claims?

## 2. Ground

- The two grounding paths: `.agentic/context.md` (its **Review invariants**) and the path named
  by `review:` in `.agentic/harness.yml` when set. They outrank generic advice. If neither
  exists, say so once, review on general grounds, and offer `/init-context` to record them.
- The language sheets, `references/<lang>.md` in this skill's directory, by the extensions in the
  diff: `.sh .bash` → bash; `.py` → python; `.js .mjs .cjs .jsx .ts .tsx` → javascript; `.go` → go.
  Any other extension: no sheet, practice from general knowledge, and the `Sheets:` line says
  `none for .<ext>`.
- `flow.models` from `.agentic/harness.yml`: `scout` (default `haiku`) and `reviewer` (default
  `opus`).

## 3. Route

The reviewer prompt is: the scope (a base ref for `git diff`, or the area's files and its
dependents outside the diff), the two grounding paths, the sheet paths for its languages, on a
re-review the prior findings copied from REVIEW.md and the focus files, and "report in the
record grammar". Nothing else: no steps, no checklist; its definition is the method.

- No `Agent` tool (Codex), in or outside `/flow` → read `agents/reviewer.md` and follow it
  yourself, area by area when wide.
- **Not wide** (at most 8 files and 400 changed lines) → one `reviewer` on
  `flow.models.reviewer` with that prompt. Under `/flow` always: the driver never reviews a diff
  it wrote while it can spawn a reviewer.
- **Wide** (more than 8 files or more than 400 changed lines) → the built-in `Explore` agent on
  `flow.models.scout` maps the diff into areas by concern in risk order (access control and
  tenancy, money, migrations and data, guards and hooks, parsers, then the rest), each with its
  files, one line why, and dependents outside the diff. Then one `reviewer` per area, at most 3
  per message, the rest in the next. Audit mode takes its areas from its map the same way.

## 4. Merge

Dedupe by `path:line`, keeping the highest severity. Number in severity order, blocking first;
prior numbers stay and new findings take the next. The verdict is the worst of the parts, Lean
is the sum, Invariants and Not covered are unions.

## 5. Record

If step 0 found an open TASK.md, write the whole file `.docs/<KEY>/REVIEW.md` in this grammar.
If not, print the report only.

```
# Review — <KEY> · round <R> · <ISO>
Scope: <branch diff vs <base>: N files +A −D | re-review of round R-1: focus <files> | audit <path>>
Invariants: <each invariant the diff touches: "<short name> — held" or "<short name> — #n"; "none recorded" when neither file exists>
Sheets: <languages whose sheet was loaded; "none for .<ext>" for the rest>
Verdict: <Approve | Approve with comments | Request changes> — blocking B · should-fix S · nits N · questions Q · Lean: -L lines possible
Not covered: <files skipped, behaviour not verifiable without running; or "nothing">

- 1. blocking · open · `path:line` — what is wrong → why it matters → smallest fix
- 2. should-fix · resolved · `path:line` — …
- 3. nit · declined · `path:line` — … (declined: <reason>)
- 4. question · open · `path:line` — …
```

- Severity exactly `blocking`, `should-fix`, `nit`, `question`; status exactly `open`,
  `resolved`, `declined`; separators ` · `.
- If REVIEW.md exists, the new file is round R+1. Keep every prior finding under its number.
  Carry its status, or update the status on a re-review.
- The driver that runs `/review` writes the file. A reviewer never writes it. An implementer never writes it.
- A `declined` finding carries its reason.
  - For a Blocking finding, decline only on the user's word.
  - For a should-fix or a nit, use the reason the implementer left in its status log.
- `guard-git` refuses a commit while the file holds a `blocking · open` finding and `flow.stages` includes `review`.
  A `declined` finding passes.

## 6. Report

```
## <PR #n or branch> — <title>
<one sentence: what this change does, in project terms>
<the Scope, Invariants, Sheets and Not covered lines>

### Blocking
- 1. `path:line` — what is wrong → why it matters → suggested fix

### Should fix
### Nits
### Questions

### Verdict
<Approve | Approve with comments | Request changes> — one or two sentences
Lean: -<N> lines possible   (add this line when a finding deletes or shrinks code)
```

Omit empty buckets. Give every finding its record number and a `file:line`. The user can then
say "fix 2 and 5". On a re-review, list the resolved findings by number in one line. If the
change is clean, say so briefly. Do not invent findings.

In audit mode, title the report `## Audit — <path or repo>`. Follow the title with what the code
does and the load you assumed. Report 20 findings at most, the most important first. Say how many
smaller ones you left out. The verdict is "healthy" or what to fix first.

## Notes
- Severity is blast radius: cross-tenant exposure, money errors, and data loss outrank style
  every time.
- A confident false positive costs more than a missed nit.
- `/create-pr` runs this before its push gate, so keep the output compact.

---
name: flow
description: Entry point for any request that changes files in a repo (code, config, docs or tests), from a one-line fix to a multi-PR goal. Prints a short brief and waits for one yes, runs each stage (plan, implement, check, review, commit, sync, PR) showing one line per stage, and ends with a report and the exact push or PR proposal. Use whenever the user asks to fix, change, add, remove, rename, refactor or configure something, or runs /flow; with no argument it resumes this branch's task. Not for questions, explanations or reviews that change nothing.
argument-hint: "[ticket | \"description\"] (none resumes this branch's task)"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git remote:*), Bash(git merge-base:*), Bash(git switch:*), Bash(git fetch:*), Bash(git add:*), Bash(gh pr view:*), Bash(gh pr checks:*), Bash(which:*), Bash(date:*), Bash(bin/agentic debt:*), Bash(agentic debt:*), Read, Write, Edit, Grep, Glob, Agent
---

# flow

## 0. Inputs

Arguments: $ARGUMENTS — empty → re-entry (section 9). Otherwise a new task, unless an open
`TASK.md` (stage not `merged` or `abandoned`) has the current branch as `branch:`: then offer to
resume it.

## 1. Read the project

Read `.agentic/harness.yml` (`flow:`, `check:`), `.agentic/context.md` and
`.agentic/create-pr.local.yml`. `flow:` merges over these defaults per field; without it the
brief says "config: defaults":
```yaml
flow:
  tracks: [BE, FE, INFRA, QA]
  models: { implementer: sonnet, implementer_high: opus, reviewer: opus, scout: haiku }
  stages: [implement, check, review, commit, sync, pr, ci, comments, merge]
```

A model the Agent tool rejects → that role's default, plus an Open item. `<remote>` is
`create-pr.local.yml`'s `remote`, else `origin`.

## 2. Detect the setup

A stage that cannot apply goes in the brief's `skipped:` list with why:
- no `git remote`, or work stays on the default branch (section 7) → `sync pr ci comments merge`
- neither `which gh` nor `which glab` succeeds → `pr ci comments merge`
- no CI config (`.github/workflows/`, `.gitlab-ci.yml`, `.circleci/`, `Jenkinsfile`, Azure or
  Bitbucket pipelines) → `ci`

So their questions land at the front gate: no `.agentic/harness.yml` → run `/init-context` now;
`pr` will run without `create-pr.local.yml` → ask `/create-pr --reconfigure`'s Configure
questions now. No `Agent` tool (Codex) → tracks run in turn here via `/implement` in flow mode.

## 3. Size the task

Spawn the built-in `Explore` agent with `model: <flow.models.scout>` over the areas the task
names: files likely touched, rough line count, new dependencies, dependents of anything deleted
or renamed, any design choice. Its result, or a declared skip, is the brief's `Sized:` line.
- **quick**: one concern, no design choice, under ~5 files and ~150 lines, no new dependency.
- **steps**: more than one PR's worth (an epic, step tickets, a free-text goal too big for one
  PR). The scout maps the importers of every file a step deletes or moves; that feeds `files:`.
- **standard**: everything else that fits one PR.

`KEY` is the ticket key, or a 3–5 word kebab slug. The commit key follows `/commit`'s step 2;
whatever it would ask goes into the brief.

## 4. Plan (standard, steps)

Run `/workon $ARGUMENTS` proposing `KEY` as its slug, and adopt the key it settles on; its
questions are part of the front gate. It writes `files:` and `complexity:` per HANDOVER from
`flow.tracks`, launches nothing, and for steps (epic mode, also from free text) writes one
`.docs/<STEP_KEY>/` per step (`<KEY>-step-<N>` without a ticket). Quick writes no plan docs. A
standard plan needing several PRs becomes steps here; found after the gate, it is an Open item:
finish what is safe, and the report proposes continuing as steps.

## 5. Front gate

Write `.docs/<KEY>/TASK.md` with `stage: sized` (quick) or `stage: planned`, print the brief,
then **end the turn**. The brief carries this content, in this order:
```
## /flow brief — <KEY>
Tier: <quick|standard|steps> — <one sentence: why>
Sized: <scout — N files, M lines, dependents of anything deleted or renamed | from this session, scout skipped: <why>>
Plan: <3 to 6 short lines, or "no plan docs: quick tier">
Tracks: <one line for each track: TRACK → model, files it owns>   (standard/steps)
Steps: <N steps, one PR each. This run does step K: <key> — why>   (steps)
Stages: <the stages that will run>
Skipped: <stage — why, for example no remote>
I do not ask again until the report. I commit as I go.
Permission mode: <mode>. In default mode, tool prompts can still appear. Mode acceptEdits or auto gives an uninterrupted run. I never change settings.
Say go, or change anything above.
```

The quick brief carries this content, in this order, one line each:
```
## /flow brief — <KEY> · quick — <the change, in one line> (<files>; branch <branch>; key <commit key|none>)
Sized: <scout — N files, M lines, dependents of anything deleted or renamed | from this session, scout skipped: <why>>
Stages: <the stages that will run>. Skipped: <stage — why>. Config: <harness.yml|defaults>.
I ask nothing until the report. I commit as I go.
Permission mode: <mode>. In default mode, tool prompts can still appear. I never change settings. Say go, or change anything above.
```

- `Plan` also carries the branch, the commit key and "config: defaults"; `Tracks` marks those run
  in turn because their `files:` overlap; permission mode is the session context's, else `unknown`.
- Steps: the goal's `TASK.md` has `tier: steps`, `branch: null`, `step:` and `## Steps`; the
  step's `.docs/<STEP_KEY>/TASK.md` (`tier: standard`, `parent: <KEY>`) gives the brief its key
  and tracks. Take the first step neither merged nor in a PR; if its `Requires:` names an unmerged
  step, offer to stack on its branch (PR based on it) or wait, the default, ending "re-run `/flow`
  after #<n> merges".
- A step without the issue key `create-pr` config requires: ask for a key per step, or offer to
  file tickets, each title and body in the brief (outbound, so it needs this yes).

Edits → apply, reprint the brief, wait again. A no → `stage: abandoned`. "go" or any clear yes
→ every tier sets `stage: implementing`, before any edit, and enters the middle.

`TASK.md` holds plain values, no inline comments. `sized_files` is the scout's file count; omit
the key when the scout was skipped. Every `<ISO>`, and every timestamp this skill
writes, is `date -u +%Y-%m-%dT%H:%M:%SZ` taken at that moment. Stages (in Claude, on-stop blocks
any other value, and a Log out of order):
`sized planned implementing checked reviewed committed in-pr ci-red ci-green review-requested merged abandoned`
```
---
key: <KEY>
tier: <quick|standard|steps>
stage: <stage>
branch: <branch>
pr: null
parent: null
step: null
sized_files: <N>
updated_at: <ISO>
---
## Log
- <ISO> <stage> — <one line>
```

The goal's table sits before `## Log`; the goal stays `planned` until every row is `merged`,
then becomes `merged`:
```
## Steps
| key | stage | branch | pr |
|---|---|---|---|
| <KEY>-step-1 | in-pr | feat/<KEY>-step-1 | 12 |
| <KEY>-step-2 | planned | null | null |
```

`## Log` stays last: in Claude the skill-run hook appends `ran /<skill>` and
`spawned <type> (<model>)` lines there. On each stage change, re-read `TASK.md`, Edit `stage:`
and `updated_at:` and append one Log line; the file is never rewritten whole.

## 6. The middle rule

From the yes to the report: no questions, no weakened tests, no settings or permission edits,
nothing outbound; a skill's or subagent's question takes the plan's default or becomes an Open
item. In Claude, guard-ask refuses questions while the stage is implementing, checked or
reviewed, protect-files holds settings and guard-outbound holds outbound; elsewhere the skill
does. Print one line per stage, raw output only for a failure and only in `REPORT.md`. Commits
are allowed, and a blocked track does not stop the others.

## 7. Stage loop

Branch first: stay on a non-default branch; on the default branch, `git switch -c feat/<KEY>`,
unless `.agentic/context.md` or `create-pr.local.yml` names a branch convention (use it) or says
to commit to the default branch (stay). A step gets its own `feat/<STEP_KEY>` from the fetched
default branch, or from the required step's branch when stacking.

Walk `flow.stages` in order, minus skipped ones, up to `pr`'s proposal (`ci`, `comments` and
`merge` belong to re-entry). Each stage ends with one line, printed and logged as
`- <ISO> step K/N <stage> — <result>`, K/N counting this run's stages (`step 3/6 check — pass`).
- `implement`, quick: edit here, smallest change, tests for new branching logic. Past the quick
  limits or at a design choice → finish what is safe, Open item "continue as standard via
  /workon".
- `implement`, standard: a `.docs/<KEY>/HANDOVER_*.md` track is ready when not `done` and every
  `depends_on` is `done`. Spawn one `implementer` per ready track **in a single message**, same
  tree, `model: flow.models.implementer_high` for `complexity: high`, else
  `flow.models.implementer`; prompt = the HANDOVER path plus "flow mode: edit and write tests
  only; never ask; blocked with blocked_reason instead". Overlapping `files:` go in separate
  rounds; after each round re-read the HANDOVERs and spawn the newly ready. A track on
  `implementer` that comes back blocked for a reason other than a missing dependency is
  re-spawned once on `flow.models.implementer_high` with the same HANDOVER and "escalation:
  narrow to the blocked part; never ask"; the driver logs `- <ISO> implement — escalated <TRACK>
  to <model>` and never edits the track's HANDOVER. At most one escalation per track per run.
  Blocked tracks (again, after escalation), and those stuck behind them, are Open items with the
  reason. Each subagent's final message is its deliverable: wait for every spawned agent's result
  before moving on, never end the turn on "waiting", and a subagent never spawns subagents.
- `check`: run `/check`. Pass → `stage: checked`. Still red → record the command and a real
  output excerpt, skip to the end gate.
- `review`, on every tier: the driver never reviews a diff it wrote while it can spawn a reviewer;
  without the `Agent` tool (Codex) `/review` follows the reviewer method itself. Run `/review` on
  the branch diff; it writes `.docs/<KEY>/REVIEW.md`. Apply comment-only Lean findings (docstrings,
  restating comments, banners, narration) in place. Blocking and should-fix findings go back as a
  fix round: Log `- <ISO> implement — fix round R: <findings, one line>`. Standard spawns the
  `implementer` whose track's `files:` cover the finding, prompt = its HANDOVER path and "fix round:
  findings n, m in .docs/<KEY>/REVIEW.md; edit only your files; never edit REVIEW.md; never ask";
  the driver fixes findings in files no track owns, every finding on the quick tier and in the
  more-work pass. Then `/check`, and `/review` again, which re-reads REVIEW.md and marks each
  finding `resolved` or `open`. Two fix rounds at most per pass; findings still open after that are
  Open items, and an open Blocking one skips to the end gate like a red check, with `On yes:`
  `nothing`. `stage: reviewed` once REVIEW.md has no open Blocking finding. Nits and structural Lean
  go in the report.
- `commit`: per done track (quick: once) `git add` its changed files inside its `files:` and
  `/commit "<summary>"`, then one `/commit` for the rest outside blocked tracks (shared review
  fixes); the uncommittable and a blocked track's edits are Open items. `stage: committed`. In
  Claude, guard-git refuses a commit until a hook-written check run (`ran /check` or `check.full`)
  and a review (`ran /review` or a spawned reviewer) follow the last implement line, and while
  `REVIEW.md` holds an open Blocking finding.
- `sync`: `git fetch <remote> <base>`; `git merge-base --is-ancestor <remote>/<base> HEAD` →
  `up to date`, else `/sync-branch`, which at a conflict takes its stop path: Open item "run
  /sync-branch", `On yes: nothing`. `stage:` stays `committed`.
- `pr`: do not run `/create-pr` yet; its preview is the end-gate proposal.
- `{ skill: <name> }`: run `/<name>`; its result line goes in the report, `stage:` unchanged, Log
  `ran /<name> — <result>`. Not installed → Open item.

Steps tier: one step per run, a standard run in `.docs/<STEP_KEY>/`, never one PR for the goal;
at the end update the step's row and the goal's `step:`.

## 8. End gate

Write `.docs/<KEY>/REPORT.md` (overwrite), print it as the reply, append its one-line summary to
the Log, then **end the turn**. REPORT.md carries this content, in this order:
```
# /flow report — <KEY> · <tier> · <stage>
What you asked: <one sentence>
What changed:
- <one line for each track: files touched, +N −M>
Checks: <pass|fail>
- <command → pass|fail; real output excerpt for a failure>
Review: <REVIEW.md verdict>
- Rounds: <R>
- Findings: <resolved, open and declined counts>
- Lean: <"−N lines possible">
Agents:
- <one line for each spawned Log line: type (model)>   (or "none")
Growth: <lines added/removed, new files, new dependencies with the reason given, new `shortcut:` markers on the changed paths>
Open items:
- <one item for each blocked track (with reason), default taken, or anything skipped>
On yes: <push <branch> to <remote>, open PR against <base> | push <default> | merge #<n> | nothing>
        <each commit to push>
        <PR title and full body>
        <draft, labels and reviewers, when set>
```

- `What changed`: `git diff --numstat <merge-base>`, grouped by `files:`.
- `Growth`: `/check`'s Growth line plus `bin/agentic debt` markers (else `agentic debt` when on
  PATH, else none), only rows whose file is in `git diff --name-only <merge-base>`.
- PR title, body and flags: `create-pr.local.yml` as `/create-pr` section 5 builds them. `<base>`:
  the required step's branch when stacking, else `pr.base_branch` per `/create-pr` section 3.
- `On yes` is `nothing` when checks are red, a Blocking finding is unfixed, `sync` hit a
  conflict, there is no remote, or `pr` is skipped for a reason other than the default branch.

On yes: run `/create-pr "<summary>"`; on the default branch, push `<default>` to `<remote>`
instead (not pre-granted), then `stage: merged`. Say `guard-outbound` still prompts at the push,
as the backstop for this decision. More work on this task is the front-gate yes for that delta:
set `stage: implementing`, Log `more work — <one line>`, add it to `What you asked`, walk
`flow.stages` from `implement` to `pr` again, minus skipped ones, over the delta only
(`implement` as quick does, `/review` on the delta, K/N counting the re-walk), then write and
print this gate again; with `pr:` set its `On yes:` is `push <branch>`, a merge waits for the
next gate. A question → answer and wait here. Unrelated work → its own `/flow` run. A plain no
→ nothing outbound; a drop → `stage: abandoned`; record either in the Log.

After a yes, a no or a drop, and after every re-entry, run `/handoff` so `SESSION.md` points at
`REPORT.md`, and `/journal` only when `HISTORY.md`, `JOURNAL.md` or `CHANGELOG.local.md` exists
at the repo root.

## 9. Re-entry

`/flow` with no argument, or `/loop 10m /flow`: find the open `TASK.md` whose `branch:` is the
current branch, never a goal's.
- None, but an open goal → refresh its `## Steps` rows (`gh pr view <pr> --json state`) and run
  section 5 for the next step.
- None at all → list the open ones (path, key, stage) and stop.
- `pr: null`, stage before `committed` → the front gate, offering to continue from `stage:`.
- `pr: null` otherwise → on the default branch, `git fetch <remote> <default>` and
  `git merge-base --is-ancestor HEAD <remote>/<default>` holding → `stage: merged`. Else the
  end-gate proposal when it can offer a push, or say there is nothing to do.
- `pr:` set → from `gh pr checks <pr>` and `gh pr view <pr> --json
  reviewDecision,reviews,comments,state`, set `stage:` to `ci-red`, `ci-green`, `review-requested`
  or `merged`.

Front gate: the same brief, its Plan giving CI and comment state and what will run, the
`flow.stages` entries after `pr` that are present, in order: `ci` → `/fix-ci` when red; `comments`
→ `/address-review`'s triage plan when comments are open (its confirmation, moved here);
`{ skill: x }` → `/x`; `merge` → a merge proposal when green and approved. Nothing to do →
say so.

After "go": `stage: implementing` and the middle rule; those stages in order (`/address-review`
through its commit), then
`/check`, then `/commit` for anything uncommitted; then the end gate with `On yes:`
`push <branch>` or `merge #<n>`. A merge → `stage: merged`; a drop → `stage: abandoned`.

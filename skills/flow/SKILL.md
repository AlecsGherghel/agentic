---
name: flow
description: Entry point for any request that changes files in a repo (code, config, docs or tests), from a one-line fix to a multi-PR goal. Prints a short brief and waits for one yes, runs each stage (plan, implement, check, review, commit, sync, PR) showing one line per stage, and ends with a report and the exact push or PR proposal. Use whenever the user asks to fix, change, add, remove, rename, refactor or configure something, or runs /flow; with no argument it resumes this branch's task. Not for questions, explanations or reviews that change nothing.
argument-hint: "[ticket | \"description\"] (none resumes this branch's task)"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git remote:*), Bash(git merge-base:*), Bash(git switch:*), Bash(git fetch:*), Bash(git add:*), Bash(gh pr view:*), Bash(gh pr checks:*), Bash(which:*), Bash(date:*), Bash(bin/agentic debt:*), Bash(agentic debt:*), Read, Write, Edit, Grep, Glob, Agent
---

# flow

Drive one change from request to PR proposal. Ask once at the front and once
at the end; in between, print one line per stage and nothing else (raw output
only for a failure, only in `REPORT.md`).

## 0. Inputs

Arguments: $ARGUMENTS

Empty → re-entry (section 9). A ticket shape or a description → a new task;
if an open `TASK.md` (stage not `merged` or `abandoned`) already has `branch:`
equal to the current branch, say so and offer to resume it instead.

## 1. Read the project

Read `.agentic/harness.yml` (`flow:`, `check:`), `.agentic/context.md` and
`.agentic/create-pr.local.yml`. Without a `flow:` key or the file, use these
defaults and say "config: defaults" in the brief:

```yaml
flow:
  tracks: [BE, FE, INFRA, QA]
  models: { implementer: sonnet, implementer_high: opus, reviewer: opus, scout: haiku }
  stages: [implement, check, review, commit, sync, pr, ci, comments, merge]
```

A partial `flow:` key merges over the defaults per field. A model the Agent
tool does not accept → that role's default, plus an Open item. `<remote>` is
`remote` from `create-pr.local.yml`, else `origin`.

## 2. Detect the setup

Each stage that cannot apply goes in the brief's `skipped:` list with why:
- `git remote` empty ("no remote"), or work stays on the default branch
  (section 7, "default branch") → skip `sync`, `pr`, `ci`, `comments`,
  `merge`.
- `which gh` and `which glab` both fail → skip `pr`, `ci`, `comments`,
  `merge` ("no gh or glab").
- No CI config file (Glob `.github/workflows/*.y*ml`, `.gitlab-ci.yml`,
  `.circleci/config.yml`, `Jenkinsfile`, `azure-pipelines.yml`,
  `bitbucket-pipelines.yml`) → skip `ci` ("no CI config file").

No `.agentic/harness.yml` → run `/init-context` now, before the brief, so its
questions land at the front gate. `pr` will run and `create-pr.local.yml` is
missing → run `/create-pr --reconfigure`'s Configure questions now too. No
`Agent` tool (Codex) → tracks run one after another in this session through
`/implement` in flow mode; say so.

## 3. Size the task

Spawn the built-in `Explore` agent with `model: <flow.models.scout>` over the
areas the task names: files likely touched, rough line count, new
dependencies, whether a design choice exists. Then:
- **quick**: one concern, no design choice, under ~5 files and ~150 lines, no
  new dependency.
- **steps**: more than one PR's worth, whatever the source: an epic ticket, a
  plan split into step tickets, or a free-text goal too big for one PR.
- **standard**: everything else that fits one PR.

`KEY` is the ticket key, or a 3–5 word kebab slug. The commit key follows
`/commit`'s step 2; anything that would need asking goes into the brief.

## 4. Plan (standard, steps)

Run `/workon $ARGUMENTS` now, proposing `KEY` as its slug, and adopt the key
it settles on; its clarifying questions are part of the front gate. It reads
`flow.tracks`, writes `files:` and `complexity:` per HANDOVER, and launches
nothing. Quick writes no plan docs. Steps: `/workon` epic mode, also from a
free-text goal, writes one `.docs/<STEP_KEY>/` per step; a step with no
ticket is `<KEY>-step-<N>`.

A standard plan that needs more than one PR becomes steps here, before the
brief. Found after the gate, it is escalation: Open item, finish what is safe,
and the report proposes continuing as steps.

## 5. Front gate

Write `.docs/<KEY>/TASK.md` with `stage: sized` (quick) or `stage: planned`,
print the brief in exactly this template, then **end the turn**.

```
## /flow brief — <KEY>
Tier: <quick|standard|steps> — <one line why>
Plan: <3–6 lines, or "no plan docs: quick tier">
Tracks: <TRACK → model, files it owns> …   (standard/steps)
Steps: <N steps, one PR each; this run does step K: <key> — why> (steps)
Stages: <the ones that will run> · skipped: <stage — why, e.g. no remote>
Will not ask again until the report. Commits as it goes.
Permission mode: <mode>; <in default mode tool prompts may still appear;
acceptEdits or auto gives an uninterrupted run. I never change settings.>
Say go, or change anything above.
```

Quick prints exactly three lines instead:

```
## /flow brief — <KEY> · quick — <the change, in one line> (<files>; branch <branch>; key <commit key|none>)
Stages: <the ones that will run> · skipped: <stage — why> · config: <harness.yml|defaults>. Asks nothing until the report; commits as it goes.
Permission mode: <mode> (in default mode tool prompts may still appear; I never change settings). Say go, or change anything above.
```

- `Plan` also carries the branch, the commit key and "config: defaults".
  `Tracks` names those that run one after another because their `files:`
  overlap. Permission mode is the one the session context names, else
  `unknown`.
- Steps: write the goal's `TASK.md` (`tier: steps`, `branch: null`, `step:`,
  `## Steps` table) and the step's `.docs/<STEP_KEY>/TASK.md` (`tier:
  standard`, `parent: <KEY>`); the brief's key and tracks are the step's.
  `Steps` picks the first step neither merged nor in a PR. If its `Requires:`
  names an unmerged step, offer to stack on that step's branch (PR based on
  it) or to wait; default wait, and the run ends with "re-run `/flow` after
  #<n> merges".
- A step with no issue key where `create-pr` config requires one: ask for a
  key per step, or offer to file tickets for the steps, listing each ticket's
  title and body in the brief (outbound, so it needs this yes).

Edits → apply, reprint the brief, wait again. "go" or any clear yes → the
middle.

`TASK.md`, plain values, no inline comments. Every `<ISO>` below, and every
timestamp this skill writes anywhere, is the output of
`date -u +%Y-%m-%dT%H:%M:%SZ` taken at that moment, never typed from memory:

```
---
key: <KEY>
tier: <quick|standard|steps>
stage: <stage>
branch: <branch>
pr: null
parent: null
step: null
updated_at: <ISO>
---
## Log
- <ISO> <stage> — <one line>
```

`parent:` is set on a step's `TASK.md`, `step:` on the goal's. The goal's has
`branch: null` and, before `## Log`, a table:

```
## Steps
| key | stage | branch | pr |
|---|---|---|---|
| <KEY>-step-1 | in-pr | feat/<KEY>-step-1 | 12 |
| <KEY>-step-2 | planned | null | null |
```

The goal stays `planned` while any step is open and becomes `merged` when
every row is. `## Log` stays last: the skill-run hook appends at the end of
the file. Every stage change re-reads `TASK.md` and uses Edit to update
`stage:` and `updated_at:` (a fresh `date -u` value) and append one Log line;
never rewrite it whole.

## 6. The middle rule

From the yes until the report: no questions, no AskUserQuestion, no weakened
tests, no settings or permission edits, no push, no merge, no PR. Anything a
composed skill or subagent would ask is answered by the plan's default or
becomes an Open item. A blocked track does not stop the others. Commits are
allowed: the front-gate yes covered them.

## 7. Stage loop

Branch first. Stay on a non-default branch. On the default branch,
`git switch -c feat/<KEY>`, unless `.agentic/context.md` or
`create-pr.local.yml` names a branch convention (use it) or says to commit to
the default branch (stay). A step always gets its own `feat/<STEP_KEY>`, from
the fetched default branch, or from the required step's branch when stacking.

Then walk `flow.stages` in order, minus skipped ones, up to `pr`'s proposal;
`ci`, `comments` and `merge` belong to re-entry. Each stage ends with one
line, `step K/N <stage> — <result>` (K/N counts this run's stages), e.g.
`step 3/6 check — pass, 2 fix rounds`, printed and appended to the Log as
`- <ISO> step K/N <stage> — <result>`.

- `implement`, quick: edit here, smallest change, tests for new branching
  logic. Past the quick limits or at a design choice → finish what is safe,
  Open item "continue as standard via /workon".
- `implement`, standard: `stage: implementing`. Read every
  `.docs/<KEY>/HANDOVER_*.md`; a track is ready when not `done` and every
  `depends_on` is `done`. Spawn one `implementer` subagent per ready track
  **in a single message**, same tree: `subagent_type: implementer`, `model:`
  `flow.models.implementer_high` for `complexity: high`, else
  `flow.models.implementer`; prompt = the HANDOVER path plus "flow mode: edit
  and write tests only; never ask; blocked with blocked_reason instead".
  Tracks whose `files:` overlap go in separate rounds. After each round
  re-read the HANDOVERs and spawn the newly ready; stop when none is. Blocked
  tracks → Open items with their `blocked_reason`, plus the tracks left
  unstarted behind them.
- `check`: run `/check`. Pass → `stage: checked`. Still red → record the
  command and a real output excerpt, skip to the end gate.
- `review`: run `/review` on the branch diff, fan-out on the `reviewer`
  subagent with `model: flow.models.reviewer`. Fix every Blocking finding,
  re-run `/check` if code changed, `stage: reviewed`. Should-fix and Lean
  go in the report.
- `commit`: per done track (quick: once), `git add` its changed files inside
  its `files:`, then `/commit "<summary>"`. Then one more `/commit` for any
  remaining change outside a blocked track (review fixes in shared files);
  what cannot be committed is an Open item, as are a blocked track's
  uncommitted edits. `stage: committed`.
- `sync`: `git fetch <remote> <base>`, then `git merge-base --is-ancestor
  <remote>/<base> HEAD`. Ancestor → `up to date`. Behind → `/sync-branch`;
  at a conflict it takes its stop path instead of asking; Open item "run
  /sync-branch", `On yes:` becomes `nothing`. `stage:` stays `committed`.
- `pr`: do not run `/create-pr` yet; its preview is the end-gate proposal.
- `{ skill: <name> }`: run `/<name>` under the middle rule; its one-line
  result goes in the report, `stage:` unchanged, Log `ran /<name> —
  <result>`. Not installed → Open item, continue.

Steps tier: one step per run, a standard run in `.docs/<STEP_KEY>/`; never
one PR for the goal. When the run ends, update the step's row and the goal's
`step:`.

## 8. End gate

Write `.docs/<KEY>/REPORT.md` (overwrite) in exactly this template, print it
as the reply, append its one-line summary to the Log, then **end the turn**.

```
# /flow report — <KEY> · <tier> · <stage>
What you asked: <one line>
What changed: <per track: files touched, +N −M, one line each>
Checks: <command → pass|fail; real output excerpt for any failure>
Review: <verdict; blocking findings fixed; "Lean: −N lines possible">
Growth: <lines added/removed, new files, new dependencies with the reason given,
        new `shortcut:` markers from `bin/agentic debt` on the changed paths>
Open items: <blocked tracks with reason; defaults taken; anything skipped>
On yes: <push <branch> to <remote>, open PR against <base> | push <default> | merge #<n> | nothing>
        <each commit to push; PR title and full body; draft, labels, reviewers when set>
```

- `What changed`: `git diff --numstat <merge-base>`, grouped by `files:`.
- `Growth`: `/check`'s Growth line plus debt markers: `bin/agentic debt` when
  that file exists at the repo root, else `agentic debt` when `which agentic`
  succeeds, else omit. It lists every marker, so keep only rows whose file is
  in `git diff --name-only <merge-base>`.
- PR title, body and flags come from `create-pr.local.yml` as `/create-pr`
  section 5 builds them; `<base>` is the required step's branch when
  stacking, else `pr.base_branch` as `/create-pr` section 3 resolves it.
- `On yes` is `nothing` when checks are red, a Blocking finding is unfixed,
  `sync` hit a conflict, there is no remote, or `pr` is skipped for a reason
  other than the default branch.

On yes: run `/create-pr "<summary>"`; on the default branch, push `<default>`
to `<remote>` instead (not pre-granted), then `stage: merged`. Say that
`guard-outbound` still prompts at the push, as the backstop for this same
decision. An answer asking for more work on this task is the front-gate yes
for that delta: Log `more work — <one line>`, add it to `What you asked`,
walk `flow.stages` from `implement` to `pr` again, minus skipped ones, over
the delta only (`implement` as quick does, `/review` on the delta, K/N
counting the re-walk), nothing outbound, then write and print this gate
again; with `pr:` set its `On yes:` is `push <branch>`, a merge waits for
the next gate. A question → answer it and wait here. Unrelated work → say
so; it is its own `/flow` run. A plain no → nothing outbound; a drop →
`stage: abandoned`; record either in the Log.

After a yes, a no or a drop, run `/handoff` so `SESSION.md` points at
`REPORT.md`, and `/journal` only when `HISTORY.md`, `JOURNAL.md` or
`CHANGELOG.local.md` exists at the repo root. Same after every re-entry.

## 9. Re-entry

`/flow` with no argument, or `/loop 10m /flow`. Find the open `TASK.md` whose
`branch:` equals the current branch, never a goal's.
- None, but an open goal → refresh its `## Steps` rows (`gh pr view <pr>
  --json state`) and run section 5 for the next step.
- None at all → list the open ones (path, key, stage) and stop.
- Found with `pr: null`, stage before `committed` → the front gate, offering
  to continue the stage loop from `stage:`.
- Found with `pr: null` otherwise → on the default branch, `git fetch
  <remote> <default>`, and `git merge-base --is-ancestor HEAD
  <remote>/<default>` holding → `stage: merged`. Else the end-gate proposal
  again when it can offer a push; otherwise say there is nothing to do.
- Found → read `pr:`, CI state (`gh pr checks <pr>`) and review state
  (`gh pr view <pr> --json reviewDecision,reviews,comments,state`); set
  `stage:` to `ci-red`, `ci-green`, `review-requested` or `merged`.

Front gate: the same brief, its Plan lines giving CI and comment state and
what will run: the `flow.stages` entries after `pr`, in order, only those
present: `ci` → `/fix-ci` when red; `comments` → `/address-review`'s triage
plan when comments are open (its plan confirmation, moved here);
`{ skill: x }` → `/x`; `merge` → a merge proposal when green and approved.
Nothing to do → say so, no gate.

After "go": the middle rule; those stages in order, `/address-review` up to
and including its commit, then `/check`, then `/commit` for anything still
uncommitted (a `/fix-ci` fix, a `/check` fix); then the end gate with
`On yes:` = `push <branch>` or `merge #<n>`. After a merge, `stage: merged`.
Told to drop the task → `stage: abandoned`.

## Notes
- State is the file, never the conversation; a new session resumes from it.

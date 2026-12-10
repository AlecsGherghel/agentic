---
name: flow
description: Entry point for any request that changes files in a repo (code, config, docs or tests), from a one-line fix to a multi-PR goal. Prints a short brief and waits for one yes, runs each stage (plan, implement, check, review, commit, sync, PR) showing one line per stage, and ends with a report and the exact push or PR proposal. Use whenever the user asks to fix, change, add, remove, rename, refactor or configure something, or runs /flow; with no argument it resumes this branch's task. Not for questions, explanations or reviews that change nothing.
argument-hint: "[ticket | \"description\"] (none resumes this branch's task)"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git remote:*), Bash(git merge-base:*), Bash(git switch:*), Bash(git fetch:*), Bash(git add:*), Bash(gh pr view:*), Bash(gh pr checks:*), Bash(which:*), Bash(date:*), Bash(bin/agentic debt:*), Bash(agentic debt:*), Read, Write, Edit, Grep, Glob, Agent
---

# flow

## 0. Inputs

Arguments: $ARGUMENTS — empty → re-entry (section 9).

Other arguments start a new task. An open `TASK.md` (stage not `merged` or `abandoned`) can have
the current branch as `branch:`. Then offer to resume that task.

## 1. Read the project

Read `.agentic/harness.yml` (`flow:`, `check:`), `.agentic/context.md` and
`.agentic/create-pr.local.yml`. `flow:` merges over this default, field by field. Without
`flow:`, the brief says "config: defaults":
```yaml
flow:
  stages: [implement, check, review, commit, sync, pr, ci, comments, merge]
```

`flow.tracks` and `flow.models` have no default. When the project sets one, use it: the project
knows its own parts and its own budget. The keys of `flow.models` are `implementer`,
`implementer_high` (for `complexity: high`), `reviewer`, `reviewer_high` (for a risk area) and
`scout`. Otherwise you select the tracks (section 4) and the model
of each subagent (section 7).

A model that the Agent tool rejects → the model of the agent's definition, plus an Open item.
`<remote>` is `create-pr.local.yml`'s `remote`, else `origin`.

Read the gate modes of `push`, `pr` and `comment`. Use the `gates:` line of
`bin/agentic doctor --projects`, else the `gates:` block of `.agentic/harness.yml`. A mode is
`ask`, `task` or `off`. An absent block, action or mode is `ask`. The hooks read the trusted copy,
so their decision wins. Only Claude has the hooks. In other tools, every mode is `ask`.

## 2. Detect the setup

Put each stage that cannot apply on the brief's `Skipped:` line, with the reason:
- no `git remote`, or work stays on the default branch (section 7) → `sync pr ci comments merge`
- neither `which gh` nor `which glab` succeeds → `pr ci comments merge`
- no CI config (`.github/workflows/`, `.gitlab-ci.yml`, `.circleci/`, `Jenkinsfile`, Azure or
  Bitbucket pipelines) → `ci`

Ask these questions now, so that they come at the front gate:
- no `.agentic/harness.yml` → run `/init-context` now.
- `pr` will run without `create-pr.local.yml` → ask the Configure questions of
  `/create-pr --reconfigure` now.

No `Agent` tool (Codex) → every track runs here, in turn, through `/implement` in flow mode.

## 3. Size the task

The brief needs these items, because they set the tier and the `files:` of each track:
- the files that the task will likely touch, and a rough line count
- new dependencies
- the dependents of anything that the task deletes or renames
- any design choice

Find them yourself when a few reads and greps are enough. A small task needs no scout. Spawn the
built-in `Explore` agent as a scout when the search is wide, for example many folders or the
importers of a moved file. The scout keeps the file dumps out of your context, but its summary
can drop detail. Read each file again before you edit it.

The result is the brief's `Sized:` line. It says who sized the task.
- **quick**: one concern, no design choice, under ~5 files and ~150 lines, no new dependency.
- **steps**: more work than one PR holds (an epic, step tickets, a free-text goal too big for
  one PR). The scout maps the importers of every file that a step deletes or moves. That map
  feeds `files:`.
- **standard**: all other work that fits one PR.

`KEY` is the ticket key, or a 3–5 word kebab slug. The commit key follows `/commit`'s step 2.
Put in the brief each question that step 2 would ask.

## 4. Plan (standard, steps)

Run `/workon $ARGUMENTS`. Propose `KEY` as its slug. Use the key that `/workon` settles on. Its
questions are part of the front gate.

A track is a part of the work that one writer can do with its own context: its files, its
contracts and its tests. A layer name is not a reason for a track. One track is correct when
the parts share their context. `flow.tracks`, when set, gives the names.

`/workon` does these things:
- It writes `files:` and `complexity:` in each HANDOVER.
- It launches nothing.
- For steps (epic mode, also from free text), it writes one `.docs/<STEP_KEY>/` for each
  step. A step without a ticket uses `<KEY>-step-<N>`.

The quick tier writes no plan docs. A standard plan that needs more than one PR becomes steps
here. If you find this after the gate, it is an Open item. Finish what is safe. The report then
proposes to continue as steps.

## 5. Front gate

Write `.docs/<KEY>/TASK.md` with `stage: sized` (quick) or `stage: planned`. Print the brief.
Then **end the turn**. The brief carries this content, in this order:
```
ASK: say go, or change the brief
## /flow brief — <KEY>
Tier: <quick|standard|steps> — <one sentence: why>
Sized: <scout — N files, M lines, dependents of anything deleted or renamed | from this session, scout skipped: <why>>
Plan: <3 to 6 short lines, or "no plan docs: quick tier">
Tracks: <one line for each track: TRACK → main session | implementer on <model>, files it owns>   (standard/steps)
Steps: <N steps, one PR each. This run does step K: <key> — why>   (steps)
Stages: <the stages that will run>
Skipped: <stage — why, for example no remote>
Gates: push <mode>, pr <mode>, comment <mode>
I do not ask again until the report. I commit as I go.
Permission mode: <mode>. In default mode, tool prompts can still appear. Mode acceptEdits or auto gives an uninterrupted run. I never change settings.
```

The ask line is one sentence of 160 characters at most. The brief always starts with it. Another reply starts with it only when it needs an answer.

The quick brief carries this content, in this order, one line each:
```
ASK: say go, or change the brief
## /flow brief — <KEY> · quick — <the change, in one line> (<files>; branch <branch>; key <commit key|none>)
Sized: <scout — N files, M lines, dependents of anything deleted or renamed | from this session, scout skipped: <why>>
Stages: <the stages that will run>. Skipped: <stage — why>. Config: <harness.yml|defaults>.
Gates: push <mode>, pr <mode>, comment <mode>
I ask nothing until the report. I commit as I go.
Permission mode: <mode>. In default mode, tool prompts can still appear. I never change settings.
```

- `Plan` also carries the branch, the commit key and "config: defaults".
- `Tracks` marks the tracks that run in turn because their `files:` overlap.
- The permission mode comes from the newest `Permission mode:` line that a hook put in the
  context, else `unknown`.
- `Gates` shows the modes from section 1. With `task` or `off`, the run sends that action
  without its own yes. The go approves this. In other tools, print `Gates: ask (no hook)`.
- Steps: the goal's `TASK.md` has `tier: steps`, `branch: null`, `step:` and `## Steps`.
  The step's `.docs/<STEP_KEY>/TASK.md` (`tier: standard`, `parent: <KEY>`) gives the brief its
  key and tracks.
- Take the first step that is not merged and not in a PR. Its `Requires:` can name a step that
  is not merged yet.
  Then offer two choices: stack on the branch of that step (a PR based on it), or wait. Wait is
  the default, and it ends with "re-run `/flow` after #<n> merges".
- A step can lack the issue key that the `create-pr` config needs. Then ask for a key for each
  step. Or offer to file tickets, with each title and body in the brief. Tickets are outbound,
  so they need this yes.

Read the reply:
- "go" or any clear yes is a go.
- A yes with a small change ("go, but change X") is also a go. Apply the change. Log
  `go — with change: <one line>`. Continue.
- Changes and no yes → apply them, print the brief again, and wait again.
- A no → `stage: abandoned`.

At the go, write `go: <actions>` into the frontmatter, with each action whose mode is `task`
(`go: push pr`). Omit the line when no mode is `task`. Then every tier sets
`stage: implementing` before any edit. Then it enters the middle.

`TASK.md` holds plain values and no inline comments. `sized_files` is the scout's file count.
Omit that key when you skip the scout. `go:` holds action names only, separated by spaces. Every `<ISO>`, and every timestamp that this skill
writes, is `date -u +%Y-%m-%dT%H:%M:%SZ` at that moment. These are the stages. In Claude, on-stop
blocks any other value:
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
go: <actions>
updated_at: <ISO>
---
## Log
- <ISO> <stage> — <one line>
```

The goal's table comes before `## Log`. The goal stays `planned` until every row is `merged`.
Then the goal becomes `merged`:
```
## Steps
| key | stage | branch | pr |
|---|---|---|---|
| <KEY>-step-1 | in-pr | feat/<KEY>-step-1 | 12 |
| <KEY>-step-2 | planned | null | null |
```

`## Log` stays last. In Claude, the skill-run hook appends `ran /<skill>` and
`spawned <type> (<model>)` lines there. On each stage change, read `TASK.md` again. Edit
`stage:` and `updated_at:`. Append one Log line. Never write the whole file again. End that
line with `(session ${CLAUDE_SESSION_ID})`, so `claude --resume <id>` can reopen it. Where that
text is not a real session id, leave the suffix out.

## 6. The middle rule

From the yes to the report, these rules apply:
- Ask no questions. The user approved the brief so that the run needs no person.
- Do not weaken tests. A weaker test hides the failure that it was written to find.
- Do not edit settings or permissions. They are the user's limits on this run.
- Send only what a gate mode of `task` or `off` covers. The hooks decide.
- Never answer a hook ask for the user. That action waits for the end gate, because an ask
  is a decision that the user kept.
- A question from a skill or a subagent takes the plan's default, or it becomes an Open item.

In Claude, hooks enforce these rules:
- guard-ask refuses questions while the stage is implementing, checked or reviewed.
- protect-files holds settings.
- guard-outbound holds outbound actions. A gate that passes writes a `gate —` line to the Log.

In other tools, the skill enforces them. No hook decides a gate there, so every outbound action
waits for the end gate. Print one line for each stage. Show raw output only for
a failure, and only in `REPORT.md`. Commits are allowed. A blocked track does not stop the
others.

## 7. Stage loop

Set the branch first:
- On a non-default branch, stay there.
- On the default branch, run `git switch -c feat/<KEY>`.
- But `.agentic/context.md` or `create-pr.local.yml` can name a branch convention. Then use it.
- One of them can also say to commit to the default branch. Then stay.
- A step gets its own `feat/<STEP_KEY>` from the fetched default branch. When it stacks, it
  starts from the branch of the required step.

Walk `flow.stages` in order, without the skipped stages, up to the proposal of `pr`. `ci`,
`comments` and `merge` belong to re-entry. Each stage ends with one line. Print that line and
log it as `- <ISO> step K/N <stage> — <result> (session <id>)`. K/N counts the stages of this run
(`step 3/6 check — pass`).
- `implement`, quick: edit here, in the main session, with no implementer. Make the smallest
  change. Add tests for new branch logic.
  Past the quick limits, or at a design choice → finish what is safe. Add the Open item
  "continue as standard via /workon".
- `implement`, standard: a `.docs/<KEY>/HANDOVER_*.md` track is ready when it is not `done` and
  every `depends_on` is `done`. You select who does each track:
  - Do a track here when you already hold its context, or when the tracks depend on each
    other. A handover to a subagent costs a brief and a summary, and each of them can drop detail.
  - Spawn an `implementer` when a track is large and its HANDOVER is enough to do it. Its
    work then stays out of your context.
  - Spawn one `implementer` for each ready track **in a single message** when two or more
    tracks are independent. They run at the same time, in the same tree.
  - Two writers never own the same file, because the second write removes the first. Tracks
    with overlapping `files:` go in separate rounds. After each round, read the HANDOVERs
    again. Start the tracks that are now ready.
  - Select the `model` of each subagent from `haiku`, `sonnet`, `opus` and `fable`. The build
    accepts only these. Give no `model` to use the default of the agent's definition, which
    fits most tracks. Use a stronger model where an error costs most: `complexity: high`, a
    guard, auth, money, a migration, concurrency. Use a cheaper model for a map of the code.
  - For a model that is not the default, log `- <ISO> implement — <TRACK> on <model>: <reason>`.
  - The prompt is the HANDOVER path plus "flow mode: edit, write tests and run the checks;
    never ask; blocked with blocked_reason instead".
  - The implementer runs `test.one`, `check.quick` and `check.full` on its own work. The
    `check` stage still runs after it, because the writer of a change does not judge it.
  - The commit gate cannot tell who ran a check, so an implementer's run also counts there.
    Always run the `check` stage yourself after the last track returns.
  - A track can come back blocked for a reason other than a missing dependency. Do the
    blocked part here, or spawn it again, once, on a stronger model with the same HANDOVER
    and "escalation: narrow to the blocked part; never ask".
  - For an escalation, log `- <ISO> implement — escalated <TRACK> to <model>`. The driver
    never edits the HANDOVER of a track that an implementer owns.
  - Do at most one escalation for each track in each run, so a run always ends.
  - Blocked tracks (again, after escalation) and the tracks that wait on them are Open items,
    with the reason.
  - The final message of each subagent is its deliverable. Wait for the result of every spawned
    agent before you continue. Read the diff, because the message is a claim.
  - Never end the turn on "waiting". A subagent never spawns subagents, because you cannot
    follow them.
- `check`: run `/check`. Pass → `stage: checked`. Still red → record the command and a real
  output excerpt. Go to the end gate.
- `review`, on every tier: the driver never reviews a diff that it wrote while it can spawn a
  reviewer. This is mandatory, because the writer of a diff does not see its own errors.
  Without the `Agent` tool (Codex), `/review` follows the reviewer method itself.
  - Run `/review` on the branch diff. It writes `.docs/<KEY>/REVIEW.md` and prints one line.
    Print that line as the stage line. Read the findings from REVIEW.md.
  - Apply comment-only Lean findings in place. These are docstrings, comments that restate the
    code, banners and narration.
  - Send Blocking and should-fix findings back as a fix round.
    Log `- <ISO> implement — fix round R: <findings, one line>`.
  - A finding goes to the writer of the track whose `files:` cover it. For an `implementer`,
    the prompt is its HANDOVER path and "fix round: findings n, m in .docs/<KEY>/REVIEW.md;
    edit only your files; never edit REVIEW.md; never ask".
  - The driver fixes findings in its own tracks and in files that no track owns. It also
    fixes every finding on the quick tier and in the more-work pass.
  - Then run `/check` and `/review` again. `/review` reads REVIEW.md again and marks each
    finding `resolved` or `open`.
  - Do two fix rounds at most in each pass. A finding that survives two rounds needs the user.
  - Do four fix rounds at most in the task, across all passes. Count the
    `implement — fix round` lines in the Log.
  - Findings that stay open after that are Open items.
  - An open Blocking finding goes to the end gate like a red check, with `On yes:`
    `nothing`.
  - Set `stage: reviewed` when REVIEW.md has no open Blocking finding. Put nits and structural
    Lean findings in the report.
- `commit`: for each done track (quick: once), `git add` its changed files inside its `files:`.
  Run `/commit "<summary>"` for that track.
  - Then run one `/commit` for the rest, outside blocked tracks (shared review fixes).
  - Changes that you cannot commit, and the edits of a blocked track, are Open items.
  - Set `stage: committed`.
  - In Claude, guard-git refuses a commit until two lines follow the last implement line. One
    is a check run that a hook wrote (`ran /check` or `check.full`). The other is a review
    (`ran /review` or a spawned reviewer).
  - guard-git also refuses a commit while `REVIEW.md` holds an open Blocking finding.
- `sync`: run `git fetch <remote> <base>`.
  - `git merge-base --is-ancestor <remote>/<base> HEAD` → `up to date`.
  - Else run `/sync-branch`. At a conflict, it takes its stop path. Add the Open item "run
    /sync-branch", and set `On yes: nothing`.
  - `stage:` stays `committed`.
- The push, after `commit` and `sync` (no stage of its own): in Claude, do it only when the mode
  of `push` is `task` or `off`, and `sync` hit no conflict. In other tools, skip it.
  - On a task branch, run `git push -u <remote> <branch>`. On the default branch, run
    `git push <remote> <default>`.
  - Ask nothing. The hook decides. If the hook asks, do not retry. The push goes to the end gate.
  - Print and log `push — <ran|waits for the end gate>`. Do not change `stage:` yet.
- `pr`: in Claude, the push ran, and the mode of `pr` is `task` or `off` → run `/create-pr "<summary>"`.
  The hook decides. If the hook asks, the PR goes to the end gate. Otherwise do not run
  `/create-pr` yet. Its preview is the end-gate proposal.
- `{ skill: <name> }`: run `/<name>`. Put its result line in the report. Do not change
  `stage:`. Log `ran /<name> — <result>`. Not installed → Open item.

Steps tier: do one step in each run, as a standard run in `.docs/<STEP_KEY>/`. Never make one PR
for the goal. At the end, update the step's row and the goal's `step:`.

## 8. End gate

Write `.docs/<KEY>/REPORT.md` (overwrite). Print it as the reply. Append its one-line summary to
the Log. Then **end the turn**. REPORT.md carries this content, in this order:
```
ASK: <the On yes decision, in one sentence>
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
Outbound without its own yes:
- <one line for each `gate —` Log line: action, mode, command>   (or "none")
Growth: <lines added/removed, new files, new dependencies with the reason given, new `shortcut:` markers on the changed paths>
Open items:
- <one item for each blocked track (with reason), default taken, or anything skipped>
On yes: <push <branch> to <remote>, open PR against <base> | push <default> | post <n> comments | merge #<n> | nothing>
        <each commit to push>
        <each comment to post: thread and exact text>
        <PR title and full body>
        <draft, labels and reviewers, when set>
```

- Leave out the ask line when `On yes` is `nothing` and no Open item needs an answer.
- `On yes` holds only what is still to send. A gate that passed removes its action from it.
  When nothing is left, it is `nothing`.
- The push ran in the run → set `stage: merged` on the default branch. On a task branch,
  `/create-pr` sets `stage: in-pr`. Without a PR, the stage stays `committed`.
- `What changed`: `git diff --numstat <merge-base>`, grouped by `files:`.
- `Growth`: `/check`'s Growth line plus the `bin/agentic debt` markers. Without `bin/agentic`,
  use `agentic debt` when it is on PATH. Else use none. Keep only rows whose file is in
  `git diff --name-only <merge-base>`.
- PR title, body and flags: `create-pr.local.yml`, as `/create-pr` section 5 builds them.
- `<base>`: the required step's branch when it stacks, else `pr.base_branch` per `/create-pr`
  section 3.
- `On yes` is `nothing` in these cases: the checks are red, or a Blocking finding is still open.
  Also when `sync` hit a conflict, or there is no remote.
  Also when `pr` is skipped for a reason other than the default branch.

On yes: run `/create-pr "<summary>"`. On the default branch, push `<default>` to `<remote>`
instead (not pre-granted). Then set `stage: merged`. Say that `guard-outbound` still prompts at
the push, as the backstop for this decision, when no gate mode covers it. For
`post <n> comments`, run `gh pr comment <n> --body <text>` for each comment, after the push.

A request for more work on this task is the front-gate yes for that delta:
- Set `stage: implementing`. Log `more work — <one line>`. Add it to `What you asked`.
- Walk `flow.stages` from `implement` to `pr` again, without the skipped stages, over the delta
  only.
- `implement` works as the quick tier does. `/review` reads the delta. K/N counts the new walk.
- Then write and print this gate again.
- With `pr:` set, its `On yes:` is `push <branch>`. A merge waits for the next gate.

A question → answer it and wait here. Unrelated work → its own `/flow` run. A plain no → nothing
outbound. A drop → `stage: abandoned`. Record the no or the drop in the Log.

After a yes, a no or a drop, and after every re-entry, run `/handoff`. Then `SESSION.md` points
at `REPORT.md`.

## 9. Re-entry

`/flow` with no argument, or `/loop 10m /flow`: find the open `TASK.md` whose `branch:` is the
current branch. Never pick the `TASK.md` of a goal.
- None, but an open goal → refresh its `## Steps` rows (`gh pr view <pr> --json state`). Run
  section 5 for the next step.
- None at all → list the open ones (path, key, stage). Stop.
- `pr: null`, stage before `committed` → the front gate. Offer to continue from `stage:`.
- `pr: null` otherwise → on the default branch, run `git fetch <remote> <default>`.
  If `git merge-base --is-ancestor HEAD <remote>/<default>` holds → `stage: merged`.
  Else give the end-gate proposal when it can offer a push. Or say that there is nothing to do.
- `pr:` set → read `gh pr checks <pr>` and `gh pr view <pr> --json
  reviewDecision,reviews,comments,state`. Set `stage:` to `ci-red`, `ci-green`, `review-requested`
  or `merged`.

Front gate: print the same brief. Its Plan gives the CI and comment state and what will run.
What will run is the `flow.stages` entries after `pr` that are present, in order:
- `ci` → `/watch` section 3 when red.
- `comments` → `/watch` section 4, its triage plan, when comments are open. Its confirmation
  moves here.
- `{ skill: x }` → `/x`.
- `merge` → a merge proposal when green and approved.

Nothing to do → say so.

After "go":
- Set `stage: implementing`. The middle rule applies.
- When `/watch` will change files, first log `- <ISO> implement — re-entry: <one line>`. The
  gates then need a new check and a new review, not the lines of the first run.
- Run those stages in order. `/watch` stops before its `/commit` step.
- Then run `/check`. After an implement line, also run `/review` on the new changes, with its
  fix rounds. Then run `/commit` for anything not committed.
- Then set `stage: committed`, or `stage: in-pr` when `pr:` is set. The gate passes only from
  these stages.
- Then push as section 7 does, by the mode of `push`.
- Then post the replies that the triage plan holds, only after the push ran. In Claude, with
  the mode of `comment` at `task` or `off`, run `gh pr comment <n> --body <text>`.
  Use no `-R` and no URL, because the hook asks for those. If the hook asks, do not retry.
- Then go to the end gate with `On yes:` `push <branch>`, `post <n> comments`, `merge #<n>` or
  `nothing`. A held comment goes in `post <n> comments`. A merge always waits for this yes.
- A merge → `stage: merged`. A drop → `stage: abandoned`.

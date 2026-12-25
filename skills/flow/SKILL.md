---
name: flow
description: Drive a change to files in a repo (code, config, docs or tests), from a one-line fix to a multi-PR goal. Use only when the user types /flow or asks for it by name. Prints a short brief and waits for one yes, does the work (plan, implement, check, review, commit, sync, PR) with no further question, and ends with a report and the exact push or PR proposal. With no argument it resumes this branch's task.
argument-hint: "[ticket | \"description\"] (none resumes this branch's task)"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git remote:*), Bash(git merge-base:*), Bash(git switch:*), Bash(git fetch:*), Bash(git add:*), Bash(gh pr view:*), Bash(gh pr checks:*), Bash(which:*), Bash(date:*), Bash(bin/agentic debt:*), Bash(agentic debt:*), Read, Write, Edit, Grep, Glob, Agent
---

# flow

Arguments: $ARGUMENTS

## 1. Goal

One run takes a request from a brief to a report. Print the brief and wait for one yes. Then do
the work and ask nothing. End with a report and the exact proposal of what to send.

You select the plan, the order of the work, the subagents and their models. The hooks hold the
limits. `/check` and the reviewer judge the result. The Log in `TASK.md` records the run.

No argument → re-entry (section 8). An argument starts a new task. When an open `TASK.md` (stage
not `merged` or `abandoned`) has the current branch as `branch:`, offer to resume that task.

## 2. Read first

- Read `.agentic/harness.yml` (`flow:`, `check:`), `.agentic/context.md` and
  `.agentic/create-pr.local.yml`. `<remote>` is that file's `remote`, else `origin`.
- `flow.stages` defaults to `[implement, check, review, commit, sync, pr, ci, comments, merge]`.
  Without `flow:`, the brief says "config: defaults". A `{ skill: <name> }` entry runs `/<name>`
  at its position. Not installed → Open item.
- `flow.tracks` and `flow.models` have no default. When the project sets one, use it: the project
  knows its own parts and its own budget. The keys of `flow.models` are `implementer`,
  `implementer_high` (for `complexity: high`), `reviewer`, `reviewer_high` (for a risk area) and
  `scout`. A model that the Agent tool rejects → the default of the agent, plus an Open item.
- Read the gate modes of `push` and `pr` from the `gates:` line of
  `bin/agentic doctor --projects`, else from `.agentic/harness.yml`. A mode is `ask` or `task`.
  For a `/flow` task, `push: direct` is the same as `task`. An absent mode is `ask`. The hooks read
  the trusted copy, so their decision wins. Only Claude has the hooks. In other tools, every mode is `ask`.

Some stages cannot apply. Put each one on the brief's `Skipped:` line, with the reason:
- no `git remote`, or the work stays on the default branch → `sync pr ci comments merge`
- neither `which gh` nor `which glab` succeeds → `pr ci comments merge`
- no CI config (`.github/workflows/`, `.gitlab-ci.yml`, `.circleci/`, `Jenkinsfile`) → `ci`

Ask now, because the brief is the only gate before the work. No `.agentic/harness.yml` → run
`/init-context`. `pr` will run without `create-pr.local.yml` → ask the Configure questions of
`/create-pr --reconfigure`.

## 3. The brief and the one yes

The user approves the brief one time. So the brief must show the size, the plan and each action
that the run will take.

Size the task. Find the files that it will touch, a rough line count and each new dependency.
Find the dependents of anything that it deletes or renames, and each design choice. Do this
yourself when a few reads are enough. Spawn the built-in `Explore` agent as a scout when the
search is wide.
The summary of a scout can drop detail, so read each file again before you edit it.

- **quick**: one concern, no design choice, under ~5 files and ~150 lines, no new dependency.
  No plan docs. You edit in the main session.
- **standard**: all other work that fits one PR. Run `/workon $ARGUMENTS` for the plan.
- **steps**: more work than one PR holds. `/workon` in epic mode writes one `.docs/<STEP_KEY>/`
  for each step. Each run does one step, as a standard run with its own PR. Never make one PR
  for the goal.

`KEY` is the ticket key, or a 3–5 word kebab slug. Propose it to `/workon`, and use the key that
`/workon` settles on. The questions of `/workon` and of `/commit`'s step 2 belong in the brief.
A track is a part of the work that one writer can do with its own context. One track is correct
when the parts share their context. `flow.tracks`, when set, gives the names.

Write `.docs/<KEY>/TASK.md` (section 4) with `stage: sized` (quick) or `stage: planned`. Print
the brief. Then **end the turn**. The brief carries this content, in this order:
```
ASK: say go, or change the brief
## /flow brief — <KEY>
Tier: <quick|standard|steps> — <one sentence: why>
Risk: <each risk area that the task touches, with one reason | none>
Terms: scope <paths>; budget <weighted lines>; deps <new dependencies | none>; waive <tests | none>
Sized: <scout — N files, M lines, dependents of anything deleted or renamed | from this session, scout skipped: <why>>
Plan: <3 to 6 short lines, or "no plan docs: quick tier">
Tracks: <one line for each track: TRACK → main session | implementer on <model>, files it owns>   (standard/steps)
Steps: <N steps, one PR each. This run does step K: <key> — why>   (steps)
Stages: <the stages that will run>
Skipped: <stage — why, for example no remote>
Gates: push <mode>, pr <mode>
I do not ask again until the report. I commit as I go.
Permission mode: <mode>. In default mode, tool prompts can still appear. Mode acceptEdits or auto gives an uninterrupted run. I never change settings.
```

The ask line is one sentence of 160 characters at most. The brief always starts with it. Another reply starts with it only when it needs an answer.

The quick brief carries this content, in this order, one line each:
```
ASK: say go, or change the brief
## /flow brief — <KEY> · quick — <the change, in one line> (<files>; branch <branch>; key <commit key|none>)
Risk: <each risk area that the task touches, with one reason | none>
Terms: scope <paths>; budget <weighted lines>; deps <new dependencies | none>; waive <tests | none>
Sized: <scout — N files, M lines, dependents of anything deleted or renamed | from this session, scout skipped: <why>>
Stages: <the stages that will run>. Skipped: <stage — why>. Config: <harness.yml|defaults>.
Gates: push <mode>, pr <mode>
I ask nothing until the report. I commit as I go.
Permission mode: <mode>. In default mode, tool prompts can still appear. I never change settings.
```

- `Plan` also carries the branch, the commit key and "config: defaults".
- `Tracks` marks the tracks that run in turn because their `files:` overlap.
- The permission mode comes from the newest `Permission mode:` line in the context, else `unknown`.
- With a gate mode of `task`, the run sends that action without its own yes when the
  evidence gate holds. The go approves this. A comment always asks. In other tools, print
  `Gates: ask (no hook)`.
- Steps: take the first step that is not merged and not in a PR. When it needs a step that is
  not merged, offer to stack on that branch or to wait. Wait is the default.
- A step that lacks the issue key of the `create-pr` config: ask for the key, or offer to file
  tickets. Tickets are outbound, so the brief shows each title and body.

Read the reply:
- "go" or any clear yes is a go. A yes with a small change is also a go. Apply the change.
- Changes and no yes → apply them, print the brief again, and wait again.
- A no → `stage: abandoned`.

At the go, set `stage: implementing` before any edit. In Claude, a hook then records each
action whose mode is `task` in the trusted copy.

## 4. State

`TASK.md` holds the place of the run in the graph. A new session reads it and continues from
there. The hooks read it to decide a commit, a question and an outbound action.
```
---
key: <KEY>
tier: <quick|standard|steps>
stage: <stage>
branch: <branch>
pr: null
parent: null
step: null
scope: <paths>
deps: <names>
budget: <N>
waive: <tests>
risk: <areas>
updated_at: <ISO>
---
## Log
```

- The file holds plain values and no inline comments.
- `pr` holds the full URL of the PR, because the PR can be in another repo.
- `scope`, `deps`, `budget`, `waive` and `risk` are the terms of the brief, each a line of words
  with spaces between them. Omit a key that has no value. A `scope` word is a path or a glob,
  and a word that ends in `/` is a folder. `budget` is a number of weighted lines.
- `risk` holds each area that the task touches: `auth`, `money`, `data`, `hooks`, `ci`, `infra`,
  `agent`, `deps`. A changed file in a risk area stops the push, and the reason says whether
  the brief declared the area. When no area applies, omit `risk` or write `risk: none`.
- In Claude, a hook freezes the terms when `stage:` becomes `implementing`. Write them before
  that edit. The task base is the merge base on a task branch, or the commit of that moment on
  the default branch. A later change of them changes no
  gate. A later go of the same key widens nothing: the gates keep the `scope`, `deps` and
  `waive` of the first go, and the lowest `budget`. Wider terms need a new brief with a new key.
  The actions and `risk` come from the newest go.
- `updated_at` is `date -u +%Y-%m-%dT%H:%M:%SZ` at that moment.
- Set `stage:` when its condition becomes true, and set `updated_at:` with it. Use Edit, because
  the hook logs the change only then. Read the file again first, because the hooks append to
  it. Never write the whole file again.

| `stage:` | It is true when |
|---|---|
| `sized`, `planned` | The brief is ready and waits for the go. |
| `implementing` | The go came. Also at more work and at re-entry. It makes the commit gate need a new check and a new review. |
| `checked` | `/check` passed on the present tree. |
| `reviewed` | `REVIEW.md` holds no open Blocking finding. |
| `committed` | The finished work has commits. |
| `in-pr` | The PR is open. `/create-pr` sets it. |
| `ci-red`, `ci-green`, `review-requested` | Re-entry read this state from the PR. |
| `merged` | The PR merged, or the push of the default branch ran. |
| `abandoned` | The user dropped the task. |

In Claude, on-stop blocks any other value.

A steps goal has its own `TASK.md` with `tier: steps`, `branch: null`, `step:` and this table
before `## Log`. The `TASK.md` of a step has `tier: standard` and `parent: <KEY>`. A step with no
ticket uses `<KEY>-step-<N>`. Update the row of the step and the goal's `step:` at the end of
each run. The goal stays `planned` until every row is `merged`:
```
## Steps
| key | stage | branch | pr |
|---|---|---|---|
| <KEY>-step-1 | in-pr | feat/<KEY>-step-1 | 12 |
| <KEY>-step-2 | planned | null | null |
```

In Claude, the hooks write the Log. Do not write these lines: a stage change with the session
id, a skill run, a spawned agent, a check run that passed, a gate that passed. You write only
what a hook cannot know:
- `- <ISO> implement — done` when the last edit of a pass ends, by you or by a writer, before
  `/check`. This includes a fix round. The commit gate then needs a check and a review of the
  whole change.
- `- <ISO> implement — fix round R: <findings, one line>` before each fix round. `/review` and
  the round cap read this line.
- `- <ISO> note — <one line>` for a decision that the record needs: a change at the go, a model
  that is not the default and why, an escalation, a no.

In other tools, also append `- <ISO> <stage>` yourself at each stage change.

## 5. Limits during the run

From the go to the report, these limits apply. In Claude, hooks enforce the first three:
- Ask no questions. The user approved the brief so that the run needs no person. A question
  from a skill or a subagent takes the plan's default, or it becomes an Open item.
- Do not edit settings or permissions. They are the user's limits on this run.
- Send only what a gate mode of `task` covers. The hook decides. In other tools, every
  outbound action waits for the report.
- Never answer a hook ask for the user, and do not retry the command. An ask is a decision that
  the user kept. That action goes to the report.
- Do not weaken tests. A weaker test hides the failure that it was written to find.
- On every tier, the driver never reviews a diff that it wrote while it can spawn a reviewer.
  The writer of a diff does not see its own errors.
- Run `/check` yourself after the last writer returns. The writer of a change does not judge it.
- Two writers never own the same file, because the second write removes the first. Tracks with
  overlapping `files:` go in separate rounds.
- A subagent never spawns subagents, because you cannot follow them. Wait for the result of
  each spawned agent. Then read its diff, because its message is a claim.
- Do one escalation at most for each track, two fix rounds in a pass and four in the task, so
  a run always ends. Count the `implement — fix round` lines in the Log.
- Past the quick limits, or at a design choice on the quick tier → finish what is safe. Add the
  Open item "continue as standard via /workon".

Print one short line when a part of the work ends. Show raw output only for a failure, and only
in `REPORT.md`. A blocked track does not stop the other tracks.

## 6. Done

The work is done when each item holds, or is an Open item with its reason. Leave out the items
whose stage is skipped.

1. **Implemented**, on the correct branch, with tests for new branch logic. Stay on a
   non-default branch. On the default branch, run `git switch -c feat/<KEY>`, unless
   `.agentic/context.md` or `create-pr.local.yml` says another name or says to stay. A step
   starts from `<remote>/<default>` after a fetch, or from the branch of the step that it
   stacks on.
   You select who does each track that is ready:
   - Do a track here when you hold its context, or when the tracks depend on each other. A
     handover costs a brief and a summary, and each of them can drop detail.
   - Spawn an `implementer` when a track is large and its HANDOVER is enough to do it. Spawn
     independent tracks in a single message. The prompt is the HANDOVER path plus "flow mode:
     edit, write tests and run the checks; never ask; blocked with blocked_reason instead".
   - Give no `model` to use the default of the agent. Select a stronger one from `haiku`,
     `sonnet`, `opus` and `fable` where an error costs most: `complexity: high`, a guard, auth,
     money, a migration.
   - For a blocked track, do the blocked part here, or spawn it again on a stronger model with
     "escalation: narrow to the blocked part; never ask". Never edit the HANDOVER of another
     writer.
   - Without the `Agent` tool, each track runs here through `/implement` in flow mode.
2. **Checked.** `/check` passes. Still red → stop the work here. Write the report with the
   command, a real output excerpt and `On yes: nothing`.
3. **Reviewed.** `/review` on the branch diff writes `.docs/<KEY>/REVIEW.md`, with no open
   Blocking finding. Apply comment-only Lean findings in place. Blocking and should-fix
   findings start a fix round:
   - Write the fix round line. The writer of the track whose `files:` cover a finding fixes
     it. For an `implementer`, the prompt is its HANDOVER path and "fix round: findings n, m
     in .docs/<KEY>/REVIEW.md; edit only your files; never edit REVIEW.md; never ask". You
     fix each other finding.
   - Fix each finding, or decline a should-fix with a reason. Give each declined number and
     its reason in the prompt of the re-review. Decline a Blocking finding only on the user's word, and never at `review: enforce`.
   - Then run `/check` and `/review` again. A finding that is open at a cap is an Open item.
4. **Committed.** `/commit "<summary>"` for each done track, inside its `files:`, then for the
   rest. Leave out the edits of a blocked track. In Claude, guard-git refuses a commit until
   the Log shows a passed `agentic check full` and a spawned `reviewer` after the last implement
   line. A `ran /check` or `ran /review` line counts for nothing. It also refuses one while
   `REVIEW.md` holds an open Blocking finding. With `evidence.review: enforce`, it wants a clean
   `review` record for the tree in place of both: no open Blocking, no open should-fix and no declined Blocking finding.
   With `evidence.measures: enforce`, it also refuses a clean-code measure over its limit,
   counted from the task base. A new ad-hoc doc and a file outside the scope count too. Bring the measure inside its limit. If you cannot, stop and
   report with `ASK:`. Never get around the gate.
5. **In sync.** After `git fetch <remote> <base>`, `<remote>/<base>` is an ancestor of `HEAD`.
   Else run `/sync-branch`. A conflict is the Open item "run /sync-branch".
6. **Sent, where a gate covers it.** Only when items 2 to 5 hold, and in Claude, with the mode
   of `push` at `task`, push the branch. Then, when the push ran and the mode of `pr`
   is `task`, run `/create-pr "<summary>"`. Each other action waits for the report.
   Run each push alone as `git push -u <remote> <branch>`, with no pipe and no redirect.
   The hook passes a push or a PR only when the evidence gate holds for the tree of `HEAD`:
   a passed `check.full` record, a clean review record with no open should-fix and no
   declined finding, the measures, no changed assertion, the scope, and no risk area.
   `bin/agentic gate` prints each item and changes nothing. If the hook denies or asks, do not retry,
   unless the reason says to run the plain command alone. Put the push or PR proposal and the reason in the report.

## 7. The report and each yes

Write `.docs/<KEY>/REPORT.md` (overwrite). Print it as the reply. Then **end the turn**. It is
the only place where the user sees the result, so each field shows a fact, not a claim.
REPORT.md carries this content, in this order:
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
- <each `gate —` Log line and the values line under it, copied>   (or "none")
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
- `On yes` holds only what is still to send. It is `nothing` when the checks are red, a
  Blocking finding is open, `sync` hit a conflict, or no remote exists. Also on a task branch
  with no forge CLI.
- `What changed`: `git diff --numstat <merge-base>`, grouped by `files:`.
- `Growth`: `/check`'s Growth line plus the markers of `bin/agentic debt`, for the changed files.
- PR title, body and flags: as `/create-pr` section 5 builds them. `<base>` is the branch of
  the required step when the step stacks, else `pr.base_branch`.

A push, a merge and a message each need a yes, because other people see them:
- On yes: run `/create-pr "<summary>"`. On the default branch, push `<default>` to `<remote>`
  and set `stage: merged`. `guard-outbound` still prompts at a push that no gate mode covers.
  Post comments with `gh pr comment <n> --body <text>`, after the push.
- More work on this task is the yes for that delta. Set `stage: implementing`. Do section 6
  again for the delta, as the quick tier does. Then write this report again.
- A question → answer it and wait. Unrelated work → do it directly, or in its own
  `/flow` run when the user asks for `/flow` by name. A plain no → nothing outbound. A drop → `stage: abandoned`.

After a yes, a no or a drop, and after each re-entry, run `/handoff`. Then `SESSION.md` points
at `REPORT.md`.

## 8. Re-entry

`/flow` with no argument, or `/loop 10m /flow`: find the open `TASK.md` whose `branch:` is the
current branch. Never pick the `TASK.md` of a goal.
- None, but an open goal → refresh its `## Steps` rows (`gh pr view <pr> --json state`). Do
  section 3 for the next step.
- None at all → list the open ones (path, key, stage). Stop.
- `pr: null`, stage before `committed` → print the brief again. Offer to continue from `stage:`.
- `pr: null` otherwise → on the default branch, fetch it. When `HEAD` is an ancestor of
  `<remote>/<default>`, set `stage: merged`. Else print the report again when a push is open.
- `pr:` set → read `gh pr checks <pr>` and `gh pr view <pr> --json
  reviewDecision,reviews,comments,state`. Set `stage:` to `ci-red`, `ci-green`,
  `review-requested` or `merged`.

Print the same brief. Its Plan gives the CI and comment state and what will run: `/watch`
section 3 for red CI, `/watch` section 4 for open comments, a merge proposal when CI is green
and the PR is approved. Nothing to do → say so. After the go:
- Set `stage: implementing`. `/watch` stops before its `/commit` step.
- Then do items 2 to 5 of section 6 for the new changes. Set `stage: committed`, or
  `stage: in-pr` when `pr:` is set. The gate passes only from these stages. Then push by the
  mode of `push`.
- Then write the report. Each reply of the triage plan goes in `post <n> comments`: a comment
  always needs its own yes. A merge always waits for
  its own yes. After the merge, set `stage: merged`.

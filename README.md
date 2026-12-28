# agentic

[![CI](https://github.com/AlecsGherghel/agentic/actions/workflows/ci.yml/badge.svg)](https://github.com/AlecsGherghel/agentic/actions/workflows/ci.yml)

One repo holds how your AI coding agents work: the skills they run, the rules
they follow and the hooks that stop them. `./install.sh` links it into
**Claude Code**, **Codex CLI** and, opt-in, **Gemini CLI**.

The main loop is `/flow`. It starts only when you type it or ask for it by name.
Other work is direct: no brief and no reviewer. In `/flow`, you describe a
change. The agent prints a brief and waits for one yes. Then it writes, checks,
reviews and commits with no more questions. It stops at a report. A push or a PR
waits for your second yes, unless you set a [gate mode](#gate-modes) that covers
it. A comment and a merge always wait.

In Claude Code, hooks hold those rules in every permission mode. The agent
cannot skip a step because it forgot the prompt. Nothing that the harness
keeps in a project is tracked by git.

## Install

```sh
git clone git@github.com:AlecsGherghel/agentic.git ~/agentic
cd ~/agentic && ./install.sh && bin/agentic doctor
```

- It needs `git`, `bash`, `node` and `python3`. `jq` is optional.
- `gh` serves the skills that talk to GitHub.
- The clone stays in place, because the tools link into it.
- Install also sets the `ste` output style in each Claude config dir.

[INSTALL.md](INSTALL.md) lists each file that the installer touches, and
explains update, project setup and uninstall.

## The graph

Read the two charts with this key:

- A yellow hexagon is a human gate. The run waits there for your yes.
- A red box is a hook. It sits on the edge that it holds.
- A dotted line is a failure edge.

### The first run

```mermaid
flowchart TD
  start(["/flow 'the change'"]) --> plan["size, then plan<br/>/workon, when the change needs a plan"]
  plan --> brief{{"BRIEF<br/>you say go"}}
  brief --> gask[/"guard-ask<br/>no question until the report"/]
  gask --> impl["implement<br/>here, or an implementer for a track"]
  impl --> check["check<br/>/check"]
  check --> review["review<br/>reviewer subagent"]
  review --> ggit[/"guard-git<br/>a check and a review ran,<br/>no open Blocking finding"/]
  ggit --> commit["commit<br/>/commit"]
  commit --> sync["sync<br/>/sync-branch, when behind"]
  sync --> report{{"REPORT<br/>you say yes"}}
  report -- "yes" --> gout[/"guard-outbound<br/>asks at the push"/]
  gout --> out(["push, open the PR"])

  review -- "findings: fix round,<br/>2 at most" --> impl

  impl -. "blocked track" .-> open["open item<br/>the REPORT lists it"]
  check -. "still red" .-> open
  review -. "Blocking still open" .-> open
  sync -. "conflict" .-> open

  classDef human fill:#f2c744,stroke:#7a5c00,color:#1b1b1b,stroke-width:2px
  classDef hook fill:#d9485f,stroke:#7d1128,color:#ffffff
  classDef fail stroke-dasharray:4 3
  class brief,report human
  class gask,ggit,gout hook
  class open fail
```

- **Fix rounds.** Blocking and should-fix findings go back to implement. The
  fix gets a new check and a new review. A should-fix can be declined with a
  reason in the re-review instead. A pass has two rounds at most, and a
  task has four.
- **Red check.** `/check` tries to fix a failure three times. A check that is
  still red goes to the report, and the report proposes nothing to send.
- **Open Blocking finding, sync conflict.** Same as a red check.
- **Blocked track.** `/flow` does the blocked part itself, or starts it one more
  time on a stronger model.
  A track that is blocked again becomes an open item. The other tracks
  continue.
- **Small change.** The quick tier writes no plan and edits in the main
  session. It still gets the check, the reviewer and both gates.

### The re-entry

Run `/flow` with no argument after the PR is open. `/loop 10m /flow` repeats it.

```mermaid
flowchart TD
  again(["/flow, with no argument"]) --> read["read the PR<br/>CI and review state"]
  read --> brief{{"BRIEF<br/>you say go"}}
  brief -- "CI red, or<br/>comments open" --> watch["/watch<br/>fix CI, triage comments"]
  watch --> redo["check, review, commit<br/>same guards as the first run"]
  redo --> report{{"REPORT<br/>you say yes"}}
  brief -- "green and approved" --> report
  report -- "yes" --> gout[/"guard-outbound<br/>a merge always asks"/]
  gout --> push["push, post replies"]
  gout --> merge(["merge"])
  push -. "later" .-> again

  classDef human fill:#f2c744,stroke:#7a5c00,color:#1b1b1b,stroke-width:2px
  classDef hook fill:#d9485f,stroke:#7d1128,color:#ffffff
  class brief,report human
  class gout hook
```

A change that `/watch` makes needs a new check and a new review before
`guard-git` lets the commit pass. The first run's check and review do not count.

### What holds each edge

| Hook | Edge | What it does there |
|---|---|---|
| `guard-ask` | brief to report | Refuses a question while the task stage is `implementing`, `checked` or `reviewed`. |
| `guard-git` | review to commit | Refuses a commit until the task Log shows a passed `agentic check full` and a `reviewer` agent run after the last implement line. Loading `/check` or `/review` does not count. Refuses it while `REVIEW.md` holds an open Blocking finding. |
| `guard-outbound` | report to push, PR, comment, merge | Asks before each one. A push or a PR passes without the question only when its [gate mode](#gate-modes) covers it and the evidence gate holds. A comment and a merge always ask. |
| `on-stop` | each turn end | Blocks the turn end for a stage that is not a `/flow` stage and for a red check of the tree. |

The stage of a task is in `.docs/<KEY>/TASK.md`. The hooks read it there, and
a new session, or a different tool, resumes from it. The hooks also write the
Log of the task. The model adds only `implement —` lines and notes.

Only Claude Code has the hooks. In Codex and Gemini, the skill text holds the
same rules, and each outbound action waits for the report.

## What you get

**Skills.** Start each one as `/<name>` in any tool. Each one also runs alone.
[SKILLS.md](SKILLS.md) describes them.

| Job | Skills |
|---|---|
| Drive a change | `flow`, `workon`, `implement` |
| Prove it | `check`, `review` |
| Send it | `commit`, `sync-branch`, `create-pr`, `watch` |
| Keep the context | `init-context`, `harness`, `handoff` |

**Subagents.** Both default to `sonnet`. `/flow` selects a stronger model
for a high-complexity track or a risk area. A subagent is optional, but the
reviewer is not: the writer of a diff never reviews it.

| Agent | Job | Limit |
|---|---|---|
| `reviewer` | Reviews a diff, a branch or a PR. It holds the only copy of the review method. | Read-only. |
| `implementer` | Does one track of a plan and runs the checks on its own work. | Never reviews, commits or asks. |

**Conventions.** `context/AGENTS.md` loads into every tool. It holds the commit
and PR shape, the outbound rule, the lean-code ladder, a never-cut list, the
comment rules and the writing rules. The build fails when the file passes 120
lines or loses a never-cut phrase.

**Project files.** `agentic init` registers a repo. It hides these paths
through `.git/info/exclude`, never through the tracked ignore file.

| Path | Holds | Written by |
|---|---|---|
| `.agentic/harness.yml` | The verified build, test and lint commands, and the harness options. | `/init-context` |
| `.agentic/context.md` | One screen about the project, each line with its source. | `/init-context` |
| `.docs/<KEY>/` | `TASK.md`, `REVIEW.md` and `REPORT.md` of a `/flow` task. | `/flow`, `/review` |
| `.docs/SESSION.md` | The handoff note for the next session. | `/handoff` |

Without these files, the skills and the hooks use defaults.

**Lean code, measured.**

- Growth is the code lines plus half of the test lines, against
  `budget.lines`. Docs, lock files and generated files do not count. `bin/agentic growth` prints it, and `/check` reports it.
- A session in a managed repo starts with a map of the definitions that exist.
- `bin/agentic debt` lists the `shortcut:` markers.
- These checks read the diff, so an edit through the shell counts.

## Trusted harness

The hooks do not read the live `harness.yml`. They read a trusted copy in
`~/.agentic/trusted/`.

- `agentic init` and `agentic update` make the copy when none exists.
- After a change to the file, run `agentic trust`. It shows the diff and
  accepts it.
- Until then, the hooks use the old copy and tell you.
- A linked worktree (`git worktree add`) uses the trusted copy, the live `harness.yml` and the
  check records of its main checkout. The check still runs in the worktree.
- `init`, `update` and `trust` write an allow rule for each `check.quick`,
  `check.full` and `test.one` command into `.claude/settings.local.json`.
  `unmanage` takes them back. A command with `$`, a pipe or a redirect gets no rule.
  A tracked `harness.yml` gives no rule. A `test.one` with an interpreter before `{path}`
  (`bash {path}`) gives no rule. A check command with a rule also gives `Bash(agentic check:*)`.
- `agentic check [quick|full]` runs the check command of the trusted copy in `bash -o pipefail -c`.
  With no trusted copy, it runs the command with no shell. It writes a check record to
  `~/.agentic/records/`: the exit code and the hash of the tree. A bare run of the command writes none.
- `evidence:` with `check: enforce` in the trusted copy makes `guard-git` refuse a commit under
  an open task when the tree has no passed check record. A commit with no open task at stage
  `implementing` or later needs a passed `check.quick` or `check.full` record of the tree. The default is `observe`: the commit
  passes by the Log rule, and `~/.agentic/skill-runs.jsonl` gets a `would_deny` line.
- `review: enforce` in the same block makes it refuse a commit when the tree has no clean review
  record. A clean record has no open Blocking, no open should-fix and no declined Blocking finding. A declined should-fix passes. `skill-run` writes the record at the stop of each `reviewer` agent, from its reply. A
  narrow review from a clean tree and a docs-only difference to a clean tree also pass.
- `measures: enforce` in the same block makes it refuse a commit of the session that owns the
  task when a clean-code measure is over its limit. The measures count from the task base:
  growth over the `budget` of the go, a duplicate definition, a removed name that is still
  called, a dependency that `deps` does not name, a comment-share jump, a debug line, an added
  skip in a test, fewer assertion lines in the changed tests (`waive: tests` lifts that one),
  a new ad-hoc `.md` doc outside `.docs/`, and a file outside the `scope` of the go.
  The measures apply only to an open `/flow` task. A commit with no task gets none and no review.
  At `check: enforce` it needs only a passed check record.
  An unknown task base asks you. `agentic stats` counts the `would_deny` and `deny` lines by reason.
- `stop_check: true` runs `check.quick` when a session stops, once for each tree. `check: enforce`
  runs it with any `stop_check`. With no trusted copy, put a command with pipes,
  a `cd` or an env prefix in a script.

## Levels

Two settings in `harness.yml` decide how much the agent does with no yes:

- `gates:` answers "must the agent get my yes before it sends work out". It covers a push and a PR.
- `evidence:` answers "does a failed quality test stop the agent or only write a log line".

A level sets both. `agentic config` prints the level of each registered project:

| Level | In your words | `gates:` | `evidence:` |
|---|---|---|---|
| 1 | Ask me for everything, and only log quality faults. This is the default. | `ask` | `observe` |
| 2 | Ask me for everything, and stop bad commits. | `ask` | `enforce` |
| 3 | Send approved work with no yes when the evidence is clean. | `task` | `enforce` |

```
agentic config                      # one table for all projects
agentic config shop-api level=3     # write the keys in that harness.yml
agentic trust ~/work/shop-api       # you put the change in force
```

- The table shows what is in force, from the trusted copy. Another mix of modes prints as `custom`.
- `quick` and `full` show if the check runner can start each check command: `ok`, `refused` or `none`.
  Only a command with no trusted copy can be `refused`.
- `pending` shows that `harness.yml` differs from the trusted copy.
- A write changes only the `gates:` and `evidence:` keys. Each other line and comment stays.
- A single key works too: `agentic config shop-api push=task review=enforce`.
- `push=direct` lets a clean push of a feature branch go out with no `/flow` task. No level sets it.
  See [Direct push](#direct-push).
- `pr=direct` does the same for a PR of a pushed feature branch. See [Direct PR](#direct-pr).
- `default=gate` lets a push of the default branch go through the evidence gate. The `main` column shows it.
  A level leaves it as it is.
- The command prints the `agentic trust` line and never runs it. It writes no trusted copy and no settings file.
- It warns when a level cannot work: `check.full` is refused or absent, or the current branch
  is the default branch while `default` is `ask`. The warning does not stop the write.
- `/harness` shows the table and asks you for the level in these words.

## Gate modes

A `gates:` block in `harness.yml` sets a mode for each outbound action of a
`/flow` task:

```yaml
gates:
  push: task      # ask | task | direct
  pr: task        # ask | task | direct
  default: ask    # ask | gate: a push of the default branch asks, or goes through the evidence gate
```

| Mode | `guard-outbound` does this |
|---|---|
| `ask` | Asks. This is the default. |
| `task` | The owner's go on the `/flow` brief covers this action of that task. At the go, a hook writes the `go` record with each action whose mode is `task` in the trusted copy. The newest `go` record of the task names the actions, so a later change of the mode counts at the next go. |
| `direct` | A `/flow` task gets the same gate as with `task`. A branch with no open task uses [Direct push](#direct-push) or [Direct PR](#direct-pr). |

`task` passes a push or a PR only when the evidence gate holds. The first miss for an action
and `HEAD` in a session denies, starts with the reason, and sends a desktop notice. The agent
puts the proposal in its report. The next miss of that action and `HEAD` asks. The line in `~/.agentic/skill-runs.jsonl`
holds a fixed `gate` tag, which `agentic stats` and `agentic retro` count. Run a push alone, as
`git push -u <remote> <branch>`. You can add `-q`, a `git -C <path>` into the same repo, a last `2>&1`, or a pipe into `cat`, `tail` or `head`.
Each other pipe, redirect or second command is a miss.
One leading `cd <absolute repo root> &&` is allowed. Give a PR body as `--body-file <path>`. First, all of these are true:

- The session is bound to a `/flow` task on the branch, at stage `committed` or later.
- The branch is not the default branch, or `default` is `gate`.
- `evidence:` has `enforce` for `check`, `review` and `measures` in the trusted copy.
- The work tree is the tree of `HEAD`.
- The task has a `go` record. For `task`, that record names the action.
- For a push, the remote branch holds the task base, so the push sends no commit from before the task. A new branch passes.

Then six items hold for the tree of `HEAD`:

| Item | True when |
|---|---|
| Check | The newest record of the trusted `check.full` for the tree has exit 0. |
| Review | The `reviewer` agent left a clean record for the tree: no open Blocking or should-fix finding, and no declined one. |
| Measures | Each commit measure holds. Growth is inside the lower of the go budget and the project `budget.lines`. No new `shortcut:` marker and no ad-hoc doc. |
| Tests | No added skip. No changed or removed assertion line in a test file that the task base holds. `waive` does not help. |
| Scope | Each changed file matches the `scope` of the go. |
| Risk | No changed file is in a risk area, and the go declares none. |

The risk areas are `auth`, `money`, `data`, `hooks`, `ci`, `infra`, `agent` and `deps`.
`auth` includes key files such as `*.pem` and `id_rsa*`.
`risk:` with `paths: [<glob>, ...]` in the trusted copy adds paths.

Each pass adds two lines to the task Log: the `gate —` line with the commit range and the
tree, then the six values. The `/flow` report copies them. The hook also writes a `gate`
record and sends a desktop notice. `agentic gate` prints each item for the current tree
and changes nothing.

These rules are fixed:

- A merge, a comment and an MCP message always ask.
- A force push, a tag push, `--all`, `--mirror`, a delete, or a push of
  another branch always asks or is denied.
- A tracked `harness.yml` or a missing trusted copy gives `ask`.
- A mode change counts only after `agentic trust`.
- Only Claude has the hooks. In other tools, every mode is `ask`.

`agentic doctor --projects` prints the modes of each project. It also flags a check command
that the runner refuses because no trusted copy gives it a shell. It also flags a `>-` or `|`
block scalar under `check:`, which reads as its marker. It also flags a gate command (`check.full`,
else `check.quick`) that runs none of the linters that the repo configures, such as eslint, ruff or shellcheck.

### Direct push

With `push: direct`, you ask for a push of a feature branch one time, and the hook asks for no
second yes. The push goes out when all of these are true:

- The branch has no open `/flow` task. An open task at any stage uses the gate of that task only.
- The branch is not shared. The shared branches are the default branch, `main`, `master`, `develop`,
  `staging`, `prod`, `production` and `release*`.
- The command is `git push -u <remote> <branch>` for the present branch, run alone.
- The work tree is the tree of `HEAD`, and the newest trusted `check.full` record of that tree passed.
  A `check.quick` record does not count.
- The push adds no skip to a test, and it changes or removes no assertion line.
- No commit of the push touches a risk area, also when a later commit removes the file. The files of a merge count.
- The remote has a fetched ref, so the hook knows which commits the push sends.
- `push.followTags` is not on.
- `push.default` is not `upstream` or `matching`, and no remote has a `push` refspec or `mirror`. The `task` gate needs this too.
- The push sends no commit made since the go of a `/flow` task on this branch. This holds after you drop the task too.

The hook reads no line count, and no reviewer reads the change. Keep `ask` when your feature branches
deploy. A miss gives the reason. The first miss for a `HEAD` in a session denies, and the next one asks.
A pass writes a `gate` record and sends a desktop notice. The `gate` tag of a miss starts with `direct-`,
such as `direct-check`, `direct-tests` or `direct-risk`.
An older release reads `direct` as `ask`.

### Direct PR

With `pr: direct`, you ask for a PR of a pushed feature branch one time, and the hook asks for no
second yes. The value of `push` does not matter. The PR goes out when all of these are true:

- The branch has no open `/flow` task. An open task at any stage uses the gate of that task only.
- The branch is not shared. The list is the same as for a direct push.
- The command is `gh pr create` or `glab mr create` for the present branch, run alone.
- The work tree is the tree of `HEAD`, and the newest trusted `check.full` record of that tree passed.
- The branch is on the remote at `HEAD`. The hook reads the local remote-tracking ref and makes no network call.
- `origin` has a fetched ref of the base. The base is the branch that `--base` or `--target-branch` names, else the default branch.
  With `gh` and no `--base`, a git config `branch.<name>.gh-merge-base` is a miss.
  The hook judges each commit that this ref lacks.
- The PR adds no skip to a test, and it changes or removes no assertion line.
- No commit of the PR touches a risk area, also when a later commit removes the file.
- The PR holds no commit made since the go of a `/flow` task on this branch.

The hook does not read the title or the body of the PR. Two base flags or two PR commands are a miss, and so is a comment, a `$` or a `{` outside quotes.
A base flag after a flag that takes a value, or that the hook does not know, is a miss too.
A miss and a pass work as for a direct push.
The tag of a branch that is not on the remote is `direct-pr-remote`. The tag of a base that the hook cannot read is `direct-pr-base`.
An older release reads `pr: direct` as `ask`.

## Guardrails

The installer registers these hooks in every Claude config dir. Switch one
off for a machine with `AGENTIC_HOOKS`, or for a repo with `hooks.disable` in
`harness.yml`. A repo cannot switch off `guard-git` or `guard-outbound`.
When `guard-git`, `guard-outbound` or `protect-files` cannot start, it blocks Bash, edits and MCP calls. Repair it with `agentic rollback` in a separate terminal.

| Hook | Runs on | What it does |
|---|---|---|
| `guard-outbound` | before Bash, MCP, `CodeHost` | Asks before each `CodeHost` call, and before a push, a writing `gh`/`glab` call, data sent to a non-local host, `scp`, `sftp` or `rsync` to another machine, `nc` to a host, a package publish, a `docker push`, or a non-read MCP tool. `ssh` alone passes. A push or a PR passes when its gate mode allows it and the evidence gate holds. |
| `guard-git` | before Bash | Refuses destructive git, a checkout or restore of a named path with uncommitted changes (`--ours` and `--theirs` pass during a merge or rebase), `git stash drop` and `git stash clear`, `commit --no-verify`/`-n`, `core.hooksPath` set through `-c`, `--config-env` or `GIT_CONFIG_*`, commit messages with trailers or over one 72-column line, each `git pull` other than `git pull --ff-only [-q] [<remote> [<branch>]]`, and under `/flow` a commit before the check command passed and the `reviewer` agent ran, or while REVIEW.md holds an open Blocking finding. With `evidence.check: enforce`, also a commit of a tree with no passed check record. With `evidence.review: enforce`, a commit needs a clean review record for the tree, with no open Blocking or should-fix finding and no declined Blocking finding, written by a hook from the reply of the `reviewer` agent, and REVIEW.md is not read. With `evidence.measures: enforce`, also a commit with a clean-code measure over its limit, counted from the task base. Asks before a command that names `~/.agentic/records`, a `git config` of `core.hooksPath`, a one-shot `git -c alias.`, and a `git fetch` that is not plain, because such a fetch can run a command or overwrite a local branch. Two refspec forms pass, with `-q` as the one option and a configured remote: `<remote> X:Y` to a plain local branch name, where git refuses a non-fast-forward, and `<remote> [+]X:refs/remotes/<remote>/X`. |
| `guard-ask` | before a question | Refuses questions in the middle of a `/flow` run. |
| `protect-files` | before Edit, Write | Refuses edits to `.env*` (not the examples), lockfiles, `.git/` except `info/exclude`, Claude `settings*.json` files, existing linter and formatter configs, every file below `~/.agentic` (the record store, the trusted copies, the release folder), and the repo's `protected` globs. Shell writes bypass it. |
| `format-on-edit` | after Edit, Write | Runs the repo's formatter when it is installed. |
| `watch-deps` | after Edit, Write | A new manifest dependency must be justified, once each. Never blocks. |
| `skill-run` | after Skill, Agent, Bash, their failures, a file edit, compaction, the start and the stop of a `reviewer` agent | Appends `ran /<skill>`, `spawned <type>`, `compacted`, `<stage> (session <id>)` after an edit that changes the `stage:` of a `TASK.md`, `resumed (session <id>)` at the first edit of it by another session, and, on a passing foreground, unpiped run of the repo's check command, `ran check.full\|quick` to the open task's Log, also for an `agentic check` call; notes once a session that a bare run writes no check record; `ended-red` after 3 identical failing check runs. At the start and the stop of a `reviewer` agent, writes the `review` record of the tree and one Log line. At the stage `implementing`, writes the `go` record with the terms of the brief and each action whose trusted mode is `task` to `~/.agentic/records/`. Warns once at 5 identical Bash runs in a row, and logs every skill run to `~/.agentic/skill-runs.jsonl`. Every guard ask goes to the same file. |
| `session-context` | session start, cwd change | Injects branch, uncommitted work, recent commits, the last handoff, open tasks and handovers, and the codebase map; after a compaction, the task's stage and last Log lines. |
| `on-stop` | turn end | Blocks the turn end for a bad task stage. Once a session, it says that `harness.yml` changed since the trust. While the newest check record of the tree is red, it blocks, also with `stop_hook_active`. A session with a `/flow` task gets up to 3 blocks for each tree; then the hook writes `stop — red check (3 attempts)` to the Log. A session with no task gets one block for each red tree, because a red result can be the finding of a debug session. `stop_check`, or `check: enforce` with a `check.quick`, writes such a record. |
| `ask-status` | turn end, prompt submit | Under Rex (`REX_BLOCK` set), shows the `ASK:` line of the final message as a Rex question record, and clears it on the next prompt. |
| `permission-mode` | prompt submit | Adds the line `Permission mode: <mode>` to the context, so the `/flow` brief can show the mode. |

## Measure it

| Command | Prints |
|---|---|
| `agentic gate` | Prints the gate modes, the evidence modes and each item of the evidence gate for the tree of the open task. Exit 1 on a miss. It writes nothing. |
| `agentic stats` | Counts for each project: model messages, tokens, tools, skills, subagents, Stop hook messages by type and "check again" prompts. Then the typed commands, the hook failures by hook and exit code, and the cost for each project with the count of sessions that have no cost value. The cost is an estimate that Claude Code computes at list price; it is not a bill, and its transcript entry is not documented. Then the top five improvement areas, as a rate per 100 sessions, the top hook asks by hook and reason, and the commits that the evidence gate refused or would refuse, by reason. Last, the count of pushes and PRs that the evidence gate passed with no yes, and the last 10 of them: time, project, action and branch. Numbers only, never prompt text or tool output. |
| `agentic history <key\|PR URL\|task>` | Each indexed session for a ticket key, a PR URL or a `/flow` task, oldest first, with the resume command, the PRs, and the token and cost totals. |
| `agentic status [--all] [--offline] [--project <substr>]` | Each open `/flow` task of each registered project: stage, age, cost and what it waits for. A task with no change in 14 days shows only with `--all`. A task at `committed` or later whose branch is in the default branch counts as merged and does not show: by its commits, or by its content after a squash merge. Then each session of the last 24 hours with no task: branch, short id, age and cost. The cost is as new as the last Stop of a session. A last line counts the faults of the last 7 days. It prints no title and no prompt text. For a task with a PR, it reads the live state with one `gh` call for each GitHub repo, and keeps the answer for 2 minutes. `waits for` then names the CI, the review or the merge. When the PR merged, it sets `stage: merged` in `TASK.md` and prints a `closed:` line. It does so only from stage `committed` on, and only when the PR branch is the `branch:` of the task. A local commit after the head of the merged PR keeps the task open, and so does a head that is not in the local repo. The row says so. Before `committed`, the row shows that the PR merged, and the file does not change. A task with no `branch:` needs the full PR URL. A `?` marks a PR of another branch, or a PR with no answer from GitHub in 3 seconds. That row shows only what `TASK.md` says. `--offline` makes no call and changes no file. |
| `agentic faults [--since <date>] [--project <substr>]` | What failed with no notice: hook failures in sessions by hook and exit code, `fault` lines that a harness hook logged when one of its helpers failed, a check command that the runner refused, or a review that wrote no review record, asks because a hook could not read its input, and registered projects with a missing root or a `harness.yml` that differs from the trusted copy. A plain guard refusal writes a `block` line to `~/.agentic/skill-runs.jsonl`, with the hook name and a fixed tag of the rule, and without the reason. |
| `agentic corrections` | The typed prompts that look like corrections, cut to 300 characters and grouped by count and project count. |
| `agentic retro [--since <date>] [--min <n>] [--project <substr>]` | What repeats in the run log of the last 30 days: guard refusals (3 lines on 2 days), asks (5 lines; a merge and a message are left out), faults and hook failures (2), and red checks (3 `ended-red` lines of a project). Each line gives the count and a target. `--min` changes each threshold. It prints proposals only: it writes no file and edits no skill, hook, `harness.yml` or `context/AGENTS.md`. |
| `agentic find <query>` | The indexed sessions that match, each with its resume command. |
| `agentic sessions index --rebuild` | Nothing. It recreates the index from the transcripts. |

`stats` and `corrections` accept `--since <date>` and `--project <substr>`.
History, stats and corrections cover only the transcripts that Claude Code
still keeps: 30 days, unless you raise `cleanupPeriodDays`.

Two benchmarks spend money:

- `bench/run.sh` measures one section of `context/AGENTS.md` on six small
  tasks. It costs about $6 and spends as soon as it runs.
- `bench/flow/run.sh` runs the full `/flow` loop on a fixture repo for two
  versions of the harness. It costs about $2 for each run and refuses to
  spend without `--yes`.

## Commands

```
agentic install [--dev] | uninstall [--purge] | doctor [--projects] | build | test
agentic release <version> | rollback [version] | version
agentic init [path] | update [path...] | projects | unmanage <path> | trust [path]
agentic config [<project> [level=<1-3>] [<key>=<mode>...]]
agentic check [quick|full] | growth [base] | debt [path]
agentic sessions index [--rebuild] | find <query> | stats [--since <date>] [--project <substr>]
agentic corrections [--since <date>] [--project <substr>]
agentic history <key|PR URL|task>
agentic ste <file>... | -    # STE pass rate; a .jsonl is read as a transcript
```

CI runs `bin/agentic build` and `bin/agentic test` on Ubuntu and macOS for each
push to `main` and each pull request. It also runs this shellcheck command:

```
shellcheck -S warning hooks/*.sh install.sh bin/agentic lib/*.sh
```

The `shellcheck` area of `bin/agentic test` runs the same command, so a local
full check fails where CI fails. With no `shellcheck` on PATH, the area prints a skip line.

A third job runs `bin/agentic test` on Ubuntu with jq removed from PATH.
`bin/agentic test --no-jq` does the same on your machine.

`bin/agentic test` runs the areas in parallel, at most `AGENTIC_TEST_JOBS` at a time (default: the CPU count, at most 8).
`bin/agentic test <area>` runs one area of the suite in its own throwaway HOME.
An area is a group of sections that share a fixture. `bin/agentic test --list`
prints the areas. Use an area while you fix a failure. Run the full suite
before a commit, because only the full suite is the check.

## Versions

- `agentic release v1.2.0` tags HEAD, moves the release folder
  `~/.agentic/release` to that tag and installs from it.
- After the first release, every link points at the release folder. An edit
  in the clone is not live until the next release.
- `agentic rollback` moves the release folder to the version before. Name a
  version to go to a different one. It discards hand changes to tracked files in that folder.
- `agentic version` prints the live version, with ` (changed)` when a file in the release folder
  differs from its tag. `agentic doctor` flags that change too.
- `agentic doctor` from a checkout that is not live runs the doctor of the live
  checkout, and its first line says so.
- `agentic install --dev` links every config folder to the work tree, for a
  test. The next release moves them back.

A release and a rollback are local. A push of a tag needs your yes. The
CHANGELOG has the version rule.

A rollback does not do these steps for you:

- `agentic update`, for the `.agentic/` files of each project.
- A restart of the sessions that run now.

## Environment

| Variable | Default | Meaning |
|---|---|---|
| `AGENTIC_CLAUDE_DIRS` | auto-discover | Claude config dirs to install into, separated by `:`; discovery finds `~/.claude` and every `~/.claude-*`. |
| `AGENTIC_BIN_DIR` | `~/.local/bin` | Folder that receives the `agentic` CLI link. |
| `AGENTIC_TOOLS` | `claude,codex` | Tools to install for; add `gemini`. |
| `AGENTIC_HOOKS` | all | Hook scripts to register, without `.sh`. |

## Layout

| Path | What it is |
|---|---|
| `skills/<name>/SKILL.md` | Source of truth for each skill. |
| `context/AGENTS.md` | Shared conventions, loaded by every tool. |
| `hooks/` | The guardrails above, bash with python helpers. |
| `agents/` | The three subagents. |
| `output-styles/` | The `ste` output style. |
| `lib/` | Build and lint, settings merge, project registry, releases, session index. |
| `install.sh`, `bin/agentic` | Installer and CLI. |
| `config/` | Template for `~/.agentic/create-pr.defaults.yml`. |
| `bench/`, `bench/flow/` | The two benchmarks. |
| `tests/smoke.sh` | Install, doctor, uninstall and every hook, in a throwaway HOME. |
| `dist/` | Generated Gemini artifacts, gitignored. |

## How it maps to each tool

| Tool | Skills and agents | Conventions | Hooks |
|---|---|---|---|
| Claude Code | Linked into every config dir. | Imported from each `CLAUDE.md`. | Merged into each `settings.json` with a permission baseline and empty attribution. The baseline allows reads and `git add`, `switch`, `fetch`, `pull --ff-only`, `merge-base` and `stash list`. It denies a read of `.env`, `.env.local`, `.env.*.local`, `~/.ssh` and `~/.aws`. Other keys stay. |
| Codex CLI | Skills linked into `~/.codex/skills/`. | Linked as `~/.codex/AGENTS.md`. | None. |
| Gemini CLI, opt-in | Generated commands linked into `~/.gemini/commands/`. | Imported into `~/.gemini/GEMINI.md`. | None. |

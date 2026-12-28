# Changelog

Version rule:
- Major: changes how a session behaves, or what the user must do.
- Minor: adds a skill or a command.
- Patch: fixes a fault.

## v6.2.0
A checked PR can go out with no task:
- New gate value `pr: direct`, off by default. Set it with `agentic config <project> pr=direct`, then run `agentic trust`.
- A plain `gh pr create` or `glab mr create` of a feature branch with no task then needs no second yes.
- It needs a clean tree, a passed `check.full` record, and the branch on the remote at `HEAD`.
- It needs no weaker test and no risk file in a commit that the base lacks. The base is the branch that `--base` names, else the default branch.
- A base in doubt asks: two base flags, two PR commands, a base with no fetched ref, or a git config `branch.<name>.gh-merge-base`.
- A shared branch always asks with no task, as for a direct push.
- A branch with an open `/flow` task keeps the gate of that task.

## v6.1.1
Two texts of `agentic status` are true now:
- `waits for` says `the merge` only for an approved PR. A PR with no review decision shows `review or the merge`.
- The `?` line no longer blames GitHub for a PR of another branch.

## v6.1.0
`agentic status` shows the live state of each PR:
- For a task with a PR, it makes one `gh` call for each GitHub repo, all in parallel. It keeps the answer for 2 minutes. Twenty tasks take about one second.
- `waits for` names the CI, the review or the merge.
- When the PR merged, it sets `stage: merged` in `TASK.md` and prints a `closed:` line. It does so only from stage `committed` on, and only when the PR branch is the `branch:` of the task.
- A task stays open when its local branch has commits after the merged PR. `waits for` then names the push.
- A `?` marks a PR of another branch, or a PR with no answer from GitHub in 3 seconds.
- New flag `--offline`: no call, and no file changes.
- `/flow` and `/create-pr` write the full PR URL to `pr:`, so a PR in another repo resolves.

## v6.0.1
The guards ask less for harmless forms:
- A push passes as the plain push with `-q`, with `git -C <path>` into the same repo, with a trailing `2>&1`, or with a pipe into `cat`, `tail` or `head`. With a pipe, read the output: the exit code is that of the pipe.
- More reads of `~/.agentic/records` and `~/.agentic/trusted` pass: `rg`, `tr`, `echo`, `cd` and `sed -n N[,M]p`. A write there still asks.
- `gh project item-list` and `gh project field-list` pass as reads.
- The scope refusal of the commit gate no longer names "new terms" for the same task. The scope of a go cannot change: commit by hand, or close the task and start a new one.

## v6.0.0
`/flow` starts by name only, and a checked push can go out with no task:
- The agent starts `/flow` only when you type it or ask for it by name. In all other work it works directly. It ends with the changed files, and it says so when no reviewer read them.
- With no bound task, a red check record blocks the stop once for each red tree. A debug session can stop on a red tree and report it.
- `git pull --ff-only [-q] [<remote> [<branch>]]` passes with no prompt. `guard-git` denies each other pull and names the safe command.
- Two fetch refspec forms pass: `<remote> X:Y` to a plain local branch, and `<remote> [+]X:refs/remotes/<remote>/X`.
- New gate value `push: direct`, off by default. Set it with `agentic config <project> push=direct`, then run `agentic trust`. A plain push of a feature branch with no task then needs no second yes. It needs a clean tree, a passed `check.full` record, no weaker test and no risk file in a commit that the remote lacks.
- A shared branch always asks with no task: the default branch, `main`, `master`, `develop`, `staging`, `production`, `prod` and `release*`. A tag push asks.
- A push asks when `push.default` or `remote.<name>.push` can send it to another branch. This closes a gap in the task gate too.
- Key files such as `*.pem` and `id_rsa*` are a risk area.
- `guard-git`, `guard-outbound` and `protect-files` block when they cannot start or cannot load `_common.sh`. `agentic rollback` repairs a damaged release folder, and it discards hand changes there.
- The review record reads the hand-back of the reviewer together with its closing text. The worst verdict holds.
- `guard-outbound` asks before each call of the built-in `CodeHost` tool.

## v5.2.0
"Done" has a check outside a `/flow` task, at `check: enforce`:
- The Stop check runs `check.quick` once for each changed tree, whatever `stop_check` says. A failed check blocks the stop, 3 times at most. A project with no `check.quick` gets no Stop check. A check that changes the tree runs once and blocks one time only.
- A commit with no open task at stage `implementing` or later needs a passed check record for its tree. `check.quick` or `check.full` both count. Run `agentic check quick` alone, then commit again.
- At `observe` nothing changes: `stop_check: true` still turns the Stop check on.

## v5.1.0
The evidence gate opens for the common honest forms:
- `/create-pr` writes the PR body to a file below `.docs/` and passes `--body-file`, so a body of many lines is one plain command.
- One leading `cd <absolute path of the repo root> &&` before a push or a PR create no longer asks.
- The newest `go` record of a task names the push and PR actions, so a task that started before a level change can pass. Each risk area that one `go` record declared stays.
- In mode `task`, the first gate miss for an action and a HEAD denies with its reason and sends a desktop notice. Put the proposal in the report. The same command asks when you run it again after the user's yes.

## v5.0.1
Faults that the second council found:
- The push gate asks when a push sends a commit older than the task base, because no record judged that commit. A new branch is compared with the default branch of the remote.
- At `review: enforce`, a declined Blocking finding stops the commit. Fix the finding. At `observe`, only the user's word declines one.
- `guard-git` denies a `checkout` or `restore` of a named path that has changes, and it denies `git stash drop`. Keep a copy first with `git stash push -- <path>`.
- `git checkout --ours` and `--theirs` pass while a merge, rebase, cherry-pick or revert is open.
- The installer adds read deny rules for `.env`, `.env.local`, `~/.ssh` and `~/.aws`.

## v5.0.0
Removed. Each part went with its code, tests and docs:
- The knowledge base, the `/kb-tend` skill and `agentic find --kb`. A project's `.agentic/kb/` folder stays on disk, and nothing reads it.
- Level 4 and the gate mode `off`. A trusted `off` reads as `ask`, and `doctor` prints the fix.
- The `/test` skill and the `investigator` agent. The next install removes their links.
- The "Project config may be stale" notice and the `sources:` hashes in `harness.yml`.
- The Stop nudges that only gave advice: duplicate, callers, growth, comments, docs, debug lines, scope and handoff. The Stop blocks for a failed check and an unknown stage stay.
- `agentic lessons` and the lesson part of `agentic retro`.

Changed:
- At `review: enforce`, an open should-fix finding stops a commit. Fix it, or decline it with a reason in a re-review. Only the user's word declines a Blocking finding.
- At `measures: enforce`, a task commit is refused for a new ad-hoc doc and for a file outside the scope of the go.
- A re-review ends the round of a narrow review.
- `doctor --projects` prints a `todo` when the gate command of a project runs no linter that the repo configures.
- The suite has an area `shellcheck`, which runs the same line as CI.
- The README names `agentic test --no-jq`.

## v4.3.0
- The hook writes the push and PR actions of a `go` record from the trusted modes. `/flow` no longer writes a `go:` line in `TASK.md`. The first `go` record of a task decides.
- The word `none` in the `risk` field of a task is no risk area, so a task with no risk can pass the gate.
- A review record names the tree that the reviewer read. A report with `at commit <sha>` in its Scope line gives a record for that commit, not for the work tree.
- `protect-files` denies an Edit or Write below `~/.agentic`, but not `create-pr.defaults.yml`. A project's own `.agentic/` folder stays open.
- `doctor` fails when a file in the release folder changed, and `version` then adds `(changed)`.
- `doctor` from a checkout that is not the live install runs the live `doctor`.
- `guard-git` asks on `git -c alias.` and on a write of `core.hooksPath`.
- `guard-outbound` asks on `scp`, `rsync` and `sftp` to a remote, `nc` to a host, a package publish and `docker push`. A package publish with `--dry-run` passes.
- `status` hides a task when its branch is in the default branch. A task on the default branch stays until `origin` holds it.
- `stats` counts the pushes and PRs that the evidence gate passed with no yes, and lists the last 10.
- `faults` shows a refused check command and a review that ended with no record.
- The installer keeps a user's hook whose command has arguments, such as `bash <path>`.

## v4.2.0
- A read of the record store or the trusted copies passes `guard-git` with no ask. A write, and a program that the guard cannot judge, still ask.
- A linked worktree uses the trusted copy, the modes and the records of its main checkout. `agentic trust` from a worktree trusts the main checkout.
- A check command from the trusted copy runs in `bash` with `pipefail`, so a `cd`, an env prefix or a pipe works. An untrusted command keeps the strict rule.
- A check that leaves a detached child no longer hangs the runner after a timeout.
- At the commit gate, `ran /check` and `ran /review` no longer count: a skill load is not evidence. A real check run and a spawned `reviewer` count.
- A project with no check command needs only the review at the commit gate.
- The commit deny names `agentic check full` and the reviewer. It names no way around the gate.
- Add the owner key `gates: default: gate`: a push of the default branch then uses the evidence gate. Set it with `agentic config <project> default=gate`.
- In mode `task` or `off`, each push or PR ask says why the gate did not open. The ask line holds a fixed `gate` tag, and `stats` and `retro` count the tags.
- The skills run a push alone as `git push -u <remote> <branch>`.
- `agentic test` runs the suite areas in parallel. `AGENTIC_TEST_JOBS` sets the count.

## v4.1.0
- Add `agentic config`: a table of the `gates:` and `evidence:` modes of each project, as one level from 1 to 4.
- `agentic config <project> level=<1-4>` writes the modes to `harness.yml` and prints the `agentic trust` line to run.
- Add the `/harness` skill: it shows the levels and changes them through `agentic config`. It never runs `agentic trust`.
- `agentic doctor --projects` flags a check command that the runner refuses, and a block scalar.
- `harness_cmd` removes quotes from a check command only as one matched pair.
- The review record comes from the hand-back of the `reviewer` agent when its last message has no `Verdict:` line.
- With no check line in the Log, the commit gate counts a passed check record of the tree.
- The hook writes `ran check.quick` or `ran check.full` only for the whole check command.
- An argument, an env prefix, a pipe or a mention of the command gives no line. Use `agentic check full`.
- `agentic test --no-jq` runs the suite with `jq` hidden.

## v4.0.0
- `guard-git` tests each commit of a `/flow` task against records for the exact tree: a passed check, a clean review and the clean-code measures.
- These tests start in `observe` mode: they log `would_deny` and stop nothing. Set `check:`, `review:` or `measures:` under `evidence:` to `enforce` in `harness.yml`.
- `guard-outbound` lets a push or a PR pass with no yes only with a `gates:` mode of `task` or `off`, all three `evidence:` keys at `enforce`, and six evidence items for the tree.
- A changed risk path always asks at the push. A pass writes a `gate` record and two Log lines, and sends a desktop notice.
- A comment always asks. The `comment` gate mode is gone.
- The go of a `/flow` task freezes its scope, budget, deps and waive terms. Wider terms need a new task key.
- Growth and the other Stop measures count from the task base, not from the session start.
- `/flow` is a shorter contract. The hooks write the stage Log.
- Add `agentic check [quick|full]`: it runs the trusted check command and writes the check record.
- The `reviewer` agent writes a review record through two new hook entries, `SubagentStart` and `SubagentStop`.
- Add `agentic gate`: it prints each evidence item for the tree and writes nothing.
- Add `agentic status`: the open tasks of each project, their cost and what each waits for.
- Add `agentic faults`: hook failures, `fault` lines, fail-closed asks and stale config.
- Add `agentic retro`: proposals from repeated findings, refusals, asks, faults and red checks. It changes no file.
- `agentic stats` and `agentic history` print the cost of each session. The cost is an estimate at list price, not a bill.
- `agentic stats` prints the typed commands, the hook failures and an "Evidence gate" table.
- Each guard deny writes a `block` line with a rule tag. A hook helper that fails writes a `fault` line.
- `guard-git` asks on a linked `.agentic`, on `--output`, on a forced branch move and on a default push.
- `agentic test <area>` runs one area of the suite, and `--list` prints the areas. The suite puts the real `python3` first on `PATH`.
- `jstr` writes the same JSON bytes with and without `jq`.
- The `/flow` bench has a standard-tier VAT task.

## v3.1.0
- The implementer runs `test.one`, `check.quick` and `check.full` on its own work. The check stage of `/flow` still runs after it.
- A scout and an implementer are a choice in `/flow`. The separate reviewer stays mandatory.
- `/flow` has no default track list and no default model table. `flow.tracks` and `flow.models` stay as project settings.
- The implementer has no reply limit of ten lines.
- Each rule in `/flow`, the agents and `context/AGENTS.md` has its reason.
- The reviewer has more read grants. The build fails on an agent grant of `git diff:*`, `git branch:*` or `find`.

## v3.0.0
- `python3` is a hard requirement. `jq` is optional.
- A guard that cannot parse its input asks or denies. It no longer lets the command through.
- The separator of `AGENTIC_CLAUDE_DIRS` is a colon, not a space.
- `agentic init`, `agentic update` and `agentic trust` write allow rules for the check and test commands into the project `.claude/settings.local.json`. The rules come from the trusted copy of `harness.yml`.
- The permission baseline allows `git add`, `git switch`, `git fetch`, `git merge-base` and `git stash list`.
- `guard-git` denies a forced `git switch` on a dirty tree. It asks on `git switch -C` and on a `git fetch` that is not plain.
- `guard-outbound` honours an allow rule when the last settings file is absent.
- Each hook ask goes into `~/.agentic/skill-runs.jsonl`. `agentic stats` prints a "Hook asks" table.
- Settings and JSONL writes are atomic. The formatter hook stays inside the project.
- Add CI on Ubuntu and macOS: the build, the suite, shellcheck, and one job with no `jq`.
- The README shows `/flow` as two top-down graphs.

## v2.0.2
- A final message starts with `ASK:` only when the session needs an answer from the user. `ASK: none` is gone.

## v2.0.1
- Add the `permission-mode` hook: the `/flow` brief shows the permission mode, not `unknown`.

## v2.0.0
- Each final message starts with `ASK: <what the session needs>`, or `ASK: none`. The `/flow` brief and report start with it.
- Add the `ask-status` hook: in Rex, a session shows its ask as a `blocked` status record until the next prompt.
- The hooks read a trusted copy of `.agentic/harness.yml`. Run `agentic trust` after a change to the file.
- Add `gates:` modes (`ask`, `task`, `off`) for push, PR and comment: `/flow` sends them in the run, and the report lists each one.

## v1.1.0
- Add `agentic release <version>`: tag HEAD, move `~/.agentic/release` to the tag, install from it.
- Add `agentic rollback [version]`: move `~/.agentic/release` to the version before, or to the one you name, and install from it.
- Add `agentic version`: print the live version. `agentic doctor` prints it on a `Version:` line.
- Add `install --dev`: link every config folder to the work tree for a test.
- Install links point at `~/.agentic/release` after the first release.

## v1.0.0
- The first stable version, commit `e1d0de6`.

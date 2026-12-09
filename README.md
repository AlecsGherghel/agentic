# agentic

A harness for AI coding agents, kept in one repo and installed into **Claude
Code**, **Codex CLI** and, opt-in, **Gemini CLI**. It holds the skills an
agent runs, the conventions it follows, the hooks that enforce them whatever
the permission mode, three subagents, and a loop that takes a change from a
one-line brief to a pull request with a human saying yes exactly twice.

Write a rule once here and every repo on every laptop gets it. Nothing the
harness keeps in a project is tracked by git.

## Install

```sh
git clone git@github.com:AlecsGherghel/agentic.git ~/agentic
cd ~/agentic && ./install.sh && bin/agentic doctor
```

The clone stays in place: tools link into it. Needs `git`, `bash`, `node`
and `python3`. `jq` is optional: without it, the hooks use `python3`. `gh` serves
the GitHub skills. What gets touched, updating and uninstall are in
[INSTALL.md](INSTALL.md).
Install also sets the `ste` output style in each Claude config dir.

## What you get

**Skills**, invoked as `/<name>` in any tool: `flow`, `workon`, `implement`,
`check`, `test`, `review`, `commit`, `sync-branch`, `create-pr`, `watch`,
`init-context`, `handoff`. Each one
runs alone; [SKILLS.md](SKILLS.md) has the details.

**The loop.** `/flow` drives any change: it prints a brief and waits for one
yes, runs plan, implement, check, review, commit and sync showing one line
per stage. Review findings are recorded in `.docs/<KEY>/REVIEW.md` and go
back to implement, at most twice, and the fix is reviewed again. Then it
stops at a report whose only question is whether to push. Run again later,
it picks the task up at CI, review comments and merge, each behind the same
two gates. State lives in `.docs/<KEY>/TASK.md`, so any session or tool can
resume it.

```mermaid
flowchart LR
  workon["/workon"] --> brief(["brief: yes"])
  brief --> implement["/implement ×N"] --> check["/check"]
  check --> review["/review"] --> commit["/commit"]
  review -- "findings, ≤2 rounds" --> implement
  commit --> report(["report: yes → push or PR"])
  report -. "later: /flow again" .-> pr["PR: CI + reviews"]
  pr -- "red or comments" --> watch["/watch"] --> pr
  pr -- "green, approved" --> merge(["merge"])
```

**Conventions** in `context/AGENTS.md`, loaded by every tool: commit and PR
shape, outbound actions confirmed (or covered by a gate mode), the lean-code ladder (needed at
all, already here, stdlib, installed dependency, minimum code), a never-cut
list, and comment rules. The build fails if it grows past 120 lines or loses
a never-cut phrase.

**Subagents**: `reviewer`, read-only on `sonnet` (`opus` for risk areas) and the one copy of the
review method, and `implementer`, which executes one track of a plan and
never checks, reviews or commits, and `investigator`, a read-only
query runner that reports measured facts and the queries that worked.

**Per-project context.** `/init-context` writes a repo's verified build,
test and lint commands to `.agentic/harness.yml` and a one-screen
`.agentic/context.md`; `agentic init` registers the repo and keeps them,
with `.docs/` and `CLAUDE.local.md`, out of git through `.git/info/exclude`.
The skills and hooks read them; without them the harness uses defaults.
`/init-context` also creates a local knowledge base in `.agentic/kb/`: one
sourced, dated fact per line in `services`, `queries`, `runbooks`,
`decisions`, `lessons` and `inbox`. No command overwrites or deletes it.

**Trusted harness.** The hooks read a trusted copy of `harness.yml` in
`~/.agentic/trusted/`, not the live file. `agentic init` and `update` make
the copy once. After you or `/init-context` change the file, run
`agentic trust` to see the diff and accept it. Until then the hooks use the
old copy and say so. `stop_check` runs `check.quick` without a shell, so put
a command with pipes or `&&` in a script.

**Gate modes.** A `gates:` block in `harness.yml` sets a mode for each
outbound action of a `/flow` task:

```yaml
gates:
  push: task      # ask | task | off
  pr: task
  comment: ask
```

- `ask` is the default. The hook asks, as before.
- `task`: the hook passes the action when the `go:` line of `TASK.md` names it.
  `/flow` writes that line at the go.
- `off`: the hook passes the action with no `go:` line.
- Only Claude has the hooks. In other tools, every mode is `ask`.

Both `task` and `off` pass only in an open `/flow` task, with a check and a
review after the last implement, and no open Blocking finding. Each pass adds
a `gate —` line to the task Log, and the `/flow` report lists it. These rules
are fixed:
- A merge and an MCP message always ask.
- A force push, a tag push, `--all`, `--mirror`, a delete, or a push of
  another branch always asks or is denied.
- A tracked `harness.yml` or a missing trusted copy gives `ask`.

A mode change counts only after `agentic trust`. `agentic doctor --projects`
prints the modes of each project.

**Lean code, measured.** Growth is counted as code plus tests at half weight
against `budget.lines`; `bin/agentic growth` prints it and `/check` reports
it. Sessions in a managed repo start with a map of the definitions that
exist, a new definition whose name exists elsewhere or a removed definition
still called blocks the turn end once, and `shortcut:` markers are listed by
`bin/agentic debt`. Those two checks read the diff, so edits made through the
shell count.

## Guardrails

Hooks registered in every Claude config dir. Switch any off per machine with
`AGENTIC_HOOKS` or per repo with `hooks.disable` in `harness.yml`, except the
two guards, which a repo's own files cannot disable.

| Hook | Runs on | What it does |
|---|---|---|
| `guard-outbound` | before Bash, MCP | Asks before a push, a writing `gh`/`glab` call, data sent to a non-local host, or a non-read MCP tool. A push, a PR or a comment passes when its gate mode allows it. |
| `guard-git` | before Bash | Refuses destructive git, `commit --no-verify`/`-n`, `core.hooksPath` set through `-c`, `--config-env` or `GIT_CONFIG_*`, commit messages with trailers or over one 72-column line, and under `/flow` a commit before the check command and a review ran, or while REVIEW.md holds an open Blocking finding. |
| `guard-ask` | before a question | Refuses questions in the middle of a `/flow` run. |
| `protect-files` | before Edit, Write | Refuses edits to `.env*` (not the examples), lockfiles, `.git/` except `info/exclude`, Claude `settings*.json` files, existing linter and formatter configs, and the repo's `protected` globs. Shell writes bypass it. |
| `format-on-edit` | after Edit, Write | Runs the repo's formatter when it is installed. |
| `watch-deps` | after Edit, Write | A new manifest dependency must be justified, once each. Never blocks. |
| `skill-run` | after Skill, Agent, Bash, their failures, compaction | Appends `ran /<skill>`, `spawned <type>`, `compacted` and, on a passing foreground, unpiped run of the repo's check command, `ran check.full\|quick` to the open task's Log; `ended-red` after 3 identical failing check runs. Warns once at 5 identical Bash runs in a row, and logs every skill run to `~/.agentic/skill-runs.jsonl`. |
| `session-context` | session start, cwd change | Injects branch, uncommitted work, recent commits, the last handoff, open tasks and handovers, a stale-config warning, the topics and fact counts of the repo's kb and the nearest parent kb below `$HOME`, and the codebase map; after a compaction, the task's stage and last Log lines. |
| `on-stop` | turn end | Blocks the turn end, each at most once a session, for growth over budget, a comment-share jump, new ad-hoc `.md` docs, debugger calls on added lines, files past the brief's `sized_files`, or a missing handoff; and for a new definition whose name exists elsewhere, a removed name still called, a bad task stage, or a failed `stop_check`. |
| `ask-status` | turn end, prompt submit | Under Rex (`REX_BLOCK` set), shows the `ASK:` line of the final message as a Rex question record, and clears it on the next prompt. |
| `permission-mode` | prompt submit | Adds the line `Permission mode: <mode>` to the context, so the `/flow` brief can show the mode. |

## Measuring it

`agentic stats [--since <date>] [--project <substr>]` reads the session
index and prints counts per project: model messages, tokens, tools, skills,
subagents, Stop hook messages by type and "check again" prompts. It ends with
the top five improvement areas as a rate per 100 sessions. It adds subagent
transcripts to their session and counts a worktree under its repo. The
metrics hold numbers only, never tool output or prompt text.
`agentic sessions index --rebuild` recreates the index from the transcripts.
Copies of one session in several config dirs count once.

`agentic find --kb <query>` searches the facts in the kb of every project in
`~/.agentic/projects.json` and in each one's nearest parent kb below `$HOME`. It prints
project, topic, fact, source and verified date. Facts from `inbox.md` are marked
unreviewed. A full `agentic sessions index` reads a kb again only when a kb file changed.
The index never writes to a kb file.

`agentic history <key|PR URL|task>` lists every indexed session for a ticket key,
a PR URL or a /flow task folder name, oldest first, with the resume command,
the PRs and the total output and cache tokens. Task links come from the
`(session <id>)` Log lines in each repo's `.docs/*/TASK.md`.
History, stats and corrections cover only the transcripts that Claude Code
still keeps: 30 days, unless `cleanupPeriodDays` is raised.

`agentic corrections [--since <date>] [--project <substr>]` lists the typed
prompts that look like corrections ("don't", "stop", "I told you"), cut to
300 characters. It groups similar ones by count and project count, and
`agentic lessons` proposes the groups seen in 2 or more projects.

`bench/run.sh` measures one section of `context/AGENTS.md` with paired
headless runs on six small tasks, about $6, and spends as soon as it runs.
`bench/flow/run.sh` runs the whole `/flow` loop headless on a fixture repo
for two versions of the harness and reports pass rate, trace, growth, cost
and time per task, about $2 per run; it refuses to spend without `--yes`.

## Layout

| Path | What it is |
|---|---|
| `skills/<name>/SKILL.md` | Source of truth for each skill. |
| `context/AGENTS.md` | Shared conventions, loaded by every tool. |
| `hooks/` | The guardrails above, bash with python helpers. |
| `agents/` | The three subagents. |
| `lib/` | Build and lint, settings merge, project registry, debt. |
| `install.sh`, `bin/agentic` | Installer and CLI. |
| `config/` | Template for `~/.agentic/create-pr.defaults.yml`. |
| `bench/`, `bench/flow/` | The two measurements. |
| `tests/smoke.sh` | Install, doctor, uninstall and every hook, in a throwaway HOME. |
| `dist/` | Generated Gemini artifacts, gitignored. |

## Commands

```
agentic install [--dev] | uninstall [--purge] | doctor [--projects] | build | test
agentic release <version> | rollback [version] | version
agentic init [path] | update [path...] | projects | unmanage <path> | trust [path]
agentic growth [base] | debt [path]
agentic sessions index [--rebuild] | find [--kb] <query> | stats [--since <date>] [--project <substr>]
agentic corrections [--since <date>] [--project <substr>]
agentic history <key|PR URL|task>
agentic lessons              # proposals: lessons in 2+ projects, findings seen 3+ times
agentic ste <file>... | -    # STE pass rate; a .jsonl is read as a transcript
```

## Versions

`agentic release v1.2.0` tags HEAD, moves the release folder
`~/.agentic/release` to that tag and installs from it. After the first
release, every link points at the release folder. An edit in the clone is not
live until the next release. The CHANGELOG has the version rule.

`agentic rollback` moves the release folder to the version before and installs
from it. Name a version to go to another one. `agentic version` prints the
live version.

A rollback does not cover these steps:
- `agentic update`, for the `.agentic/` files of each project.
- A restart of the sessions that run now.

A release and a rollback are local. A push of a tag needs a yes from the user.

To test a change in the work tree, run `agentic install --dev`. It links every
config folder to the work tree. The next release moves them back.

## Environment

| Variable | Default | Meaning |
|---|---|---|
| `AGENTIC_CLAUDE_DIRS` | auto-discover | Claude config dirs to install into, separated by `:`; discovery finds `~/.claude` and every `~/.claude-*`. |
| `AGENTIC_BIN_DIR` | `~/.local/bin` | Folder that receives the `agentic` CLI link. |
| `AGENTIC_TOOLS` | `claude,codex` | Tools to install for; add `gemini`. |
| `AGENTIC_HOOKS` | all | Hook scripts to register, without `.sh`. |

## How it maps to each tool

- **Claude Code**: skills and agents symlinked into every config dir, the
  conventions imported from each `CLAUDE.md`; hooks, a permission baseline
  and hidden attribution merged into each `settings.json`, other keys kept.
- **Codex CLI**: skills symlinked into `~/.codex/skills/`, the conventions
  linked as `~/.codex/AGENTS.md`. No hooks yet.
- **Gemini CLI**: opt-in; the generated commands linked into
  `~/.gemini/commands/`, conventions imported into `~/.gemini/GEMINI.md`.

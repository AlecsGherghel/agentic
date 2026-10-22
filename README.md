# agentic

One source of truth for agent skills, shared context, and **guardrails**,
installed across **Claude Code**, **Codex CLI**, and **Gemini CLI**, on any
machine. See **[ROADMAP.md](ROADMAP.md)** for where this is heading.

Stop re-typing the same instructions ("use the issue key, no co-author trailer,
this PR template…") in every repo and on every laptop. Write a skill once here,
run `./install.sh`, and it shows up as `/<skill>` in all three tools.

## Install

```sh
git clone git@github.com:AlecsGherghel/agentic.git ~/agentic   # keep it in place
cd ~/agentic && ./install.sh && bin/agentic doctor
```

Prerequisites, what gets touched, updating, roles and uninstall are in
**[INSTALL.md](INSTALL.md)**.

## Layout

| Path | What it is |
|------|------------|
| `skills/<name>/SKILL.md` | Source of truth for a skill (Claude SKILL.md format). |
| `context/AGENTS.md` | Shared global conventions, loaded by all three tools. |
| `config/create-pr.defaults.yml` | Template copied to `~/.agentic/create-pr.defaults.yml`. |
| `hooks/<name>.sh` | Guardrails the tools run themselves — see the table below. |
| `lib/build.mjs` | Zero-dep generator + skill linter. `build` (lint all, emit Gemini artifacts) and `compile <skill> <project>`. |
| `lib/settings.mjs` | Merges our hooks, a permission baseline and `attribution` into each Claude `settings.json` without touching anything else. |
| `lib/projects.mjs`, `lib/debt.mjs` | The per-project commands and `agentic debt`. |
| `agents/<name>.md` | Subagents linked into every Claude config dir. |
| `bench/run.sh` | Measures one section of `context/AGENTS.md` with paired headless runs on six small tasks. Costs about $6 a run. |
| `bench/flow/` | Headless eval of `/flow` on the demo-shop fixture: two arms, real cost. About $2 per run per arm; refuses to spend without `--yes`. |
| `tests/smoke.sh` | Install → doctor → uninstall → reinstall against a throwaway HOME, plus hook behaviour. |
| `install.sh`, `bin/agentic` | Installer + CLI (`build` / `install` / `uninstall` / `doctor` / `test`). |
| `SKILLS.md`, `INSTALL.md` | Per-skill reference and install guide. |
| `dist/` | Generated artifacts (gitignored). |

## How it maps to each tool

- **Claude Code** — skills symlinked into every config dir found on the
  machine: `~/.claude` plus any `~/.claude-*` (separate work/client logins).
  Shared context via an `@…/context/AGENTS.md` import in each `CLAUDE.md`;
  hooks and `attribution` merged into each `settings.json`.
- **Codex CLI** — `skills/<name>` symlinked into `~/.codex/skills/` (0.134+
  reads `SKILL.md` natively). Reads `~/.codex/AGENTS.md` natively too.
- **Gemini CLI** — opt-in. `dist/gemini/<name>.toml` symlinked into
  `~/.gemini/commands/`, context imported into `~/.gemini/GEMINI.md`.

### Environment

| Variable | Default | Meaning |
|---|---|---|
| `AGENTIC_CLAUDE_DIRS` | auto-discover | Space-separated Claude config dirs. Discovery finds `~/.claude` and every `~/.claude-*` holding a `settings.json`, `.claude.json`, `sessions/` or `projects/`. Drop an `.agentic-ignore` file in one to skip it. |
| `AGENTIC_TOOLS` | `claude,codex` | Which tools to install for. Add `gemini` if you use it. |
| `AGENTIC_HOOKS` | all | Comma list of hook scripts to register, without `.sh`. Unset or empty means all. |

A config dir whose `skills/` is already a symlink (pointing at another dir's
skills) is left exactly as it is — the installer reports it as inherited.

## Guardrails

Hooks registered in every Claude config dir. They run whatever the permission
mode, so they hold in auto mode too. Turn any of them off per machine with
`AGENTIC_HOOKS`, or per repo with `hooks.disable` in `.agentic/harness.yml` —
except `guard-outbound` and `guard-git`, which a repo's own files cannot
switch off.

| Hook | Runs on | What it does |
|---|---|---|
| `guard-outbound.sh` | before Bash / MCP | Asks first for `git push`, any `gh`/`glab` command that is not a read, writing `gh api` calls, `git send-email`, data sent to a non-local host with `curl`/`wget`/`httpie`, and MCP tools that are not reads. Matches each command as it would run, so `bash -c`, `git -C`, `timeout`, `$(…)` and `&&` chains are caught. |
| `guard-git.sh` | before Bash | Refuses `reset --hard`, forced `clean`, force-deleting a branch, discarding the whole tree with `checkout` or `restore` on a dirty tree, force-pushing the default branch, and commit messages carrying a co-author or "Generated with" trailer, or a claude.ai session link, or a message longer than one line of 72 characters. While the branch's `/flow` task is at implementing, checked, reviewed or committed, it also refuses a `git commit` whose Log lacks hook-written `ran /check` and `ran /review` lines (typed lines do not count) since the last implement stage (a stage the project's `flow.stages` leaves out is not required); the repo is the `-C` or `cd` target when the command names one. |
| `guard-ask.sh` | before AskUserQuestion | Refuses a question while the branch's open `/flow` task is at implementing, checked or reviewed and was advanced this session; the run takes the plan's default or records an open item. Silent otherwise, and for a task an earlier session left mid-run. |
| `protect-files.sh` | before Edit / Write | Refuses edits to `.env*` and `.envrc` (but not `.env.example`), lockfiles, anything inside `.git/` other than `info/exclude`, `.claude/settings*.json` in a repo or any Claude config dir, and globs listed under `protected` in the repo's harness config. |
| `format-on-edit.sh` | after Edit / Write | Formats the edited file with the project's own formatter (prettier, biome, ruff, black, gofmt, rustfmt). Silent when none is configured; never blocks. |
| `watch-deps.sh` | after Edit / Write | When a dependency manifest gains an entry compared with `HEAD`, asks the agent to justify it against the lean-code ladder. Once per dependency per session; never blocks. |
| `watch-defs.sh` | after Edit / Write | In repos with `.agentic/`, when an edit adds a definition whose name was indexed at session start in another file, asks the agent once per name per session to reuse it, naming the file and line; generic names never nudge. Definitions an edit removes are remembered for the stop hook, and any edit of a project file resets its quick-check-once flag, so disabling this hook also disables that reset. Never blocks. |
| `session-context.sh` | session start, directory change | Injects branch, uncommitted work, recent commits, the previous handoff note, any in-progress track handovers, and open `/flow` tasks with their stage and next step. In repos with `.agentic/` it adds a codebase map of the definitions that exist, capped at 2000 characters and 3 seconds. Records a session baseline outside the repo. |
| `skill-run.sh` | after Skill / Agent | Appends `ran /<skill>` or `spawned <type> (<model>)` to the Log of the open `.docs/<KEY>/TASK.md` whose `branch:` is the current branch. Silent otherwise. |
| `on-stop.sh` | every turn end (Stop) | Asks once a session when the diff grows past `budget.lines` (300 by default, `0` to switch off), counting code lines in full and test lines at half, and once when the session changed files without a handoff note, naming the branch's `/flow` task and its stage in that nudge, and holding it while a `/flow` run this session advanced is between its brief and its end gate, since `/flow` runs `/handoff` after the gate. Never twice, never when nothing changed. Once a session it also warns when the comment share of added lines jumps. When a definition removed this session still has callers, it blocks once per name and lists them. It also blocks, naming the line, when the branch's `/flow` task has a stage outside the `/flow` list or Log timestamps out of order. With `stop_check: true` in harness.yml, it also runs the quick check at the session's first turn end, changed or not, and blocks on failure. |

## Skills

Invoked as `/<name>` in any tool after install. See **[SKILLS.md](SKILLS.md)** for
full details — config, scope, and behavior.

Skills cover the loop from `/workon` planning through `/create-pr`, then CI fixes
(`/fix-ci`) and review comments (`/address-review`). `/flow` drives that loop for
any change: one brief to approve, one line per stage, a report at the end, and a
push, PR or merge only on an explicit yes there. Every skill still runs alone. The
table and details are in [SKILLS.md](SKILLS.md).

### Subagents

Linked into every config dir as `agents/`. `reviewer` reviews read-only, on `opus`.
`implementer` executes one `/workon` track under `/flow`: it edits code and
writes the track's tests, runs no checks, and inherits the session's tools. The
build lints agent tool grants the same way it lints skills.

### Per-project commands

| Command | What it does |
|---|---|
| `agentic init [path]` | Register a project and set up its local harness files. |
| `agentic update [path…]` | Refresh what the harness owns in registered projects. `--dry-run` previews. |
| `agentic projects` | List registered projects and whether each has a harness config. |
| `agentic unmanage <path>` | Stop managing a project, leaving its files in place. |
| `agentic growth [base]` | Print the diff's size split into code and tests, against `budget.lines`; exits 2 over budget. |
| `agentic debt [path]` | List `shortcut:` markers in code, tagging any that name no upgrade trigger. |
| `agentic doctor --projects` | Verify the install, then every registered project. |

What `init` and `update` write, and what they never touch, is in
[INSTALL.md](INSTALL.md#per-project-setup).

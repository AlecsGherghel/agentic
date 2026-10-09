# agentic

One source of truth for agent skills, shared context, and **guardrails**,
installed across **Claude Code**, **Codex CLI**, and **Gemini CLI**, on any
machine. See **[ROADMAP.md](ROADMAP.md)** for where this is heading.

Stop re-typing the same instructions ("use the issue key, no co-author trailer,
this PR template…") in every repo and on every laptop. Write a skill once here,
run `./install.sh`, and it shows up as `/<skill>` in all three tools.

## Two roles

This repo is **maintained on one machine** (where skills are written/edited) and
**installed for use on others**. Same `install.sh` either way. Full details —
prerequisites, what gets touched, updating, uninstall, troubleshooting — are in
**[INSTALL.md](INSTALL.md)**.

**Maintainer machine** (edit skills here):
```sh
cd /path/to/agentic
./install.sh          # build + symlink into ~/.claude, ~/.codex, ~/.gemini
bin/agentic doctor    # verify
```
Edits go live: Claude reads the symlinked source dir directly; Gemini/Codex read
the rebuilt `dist/` (also symlinked). Re-run `./install.sh` after adding/removing
a skill; `bin/agentic build` is enough after editing an existing one.

**Consumer machines** (use only — don't edit here):
```sh
git clone git@github.com:AlecsGherghel/agentic.git ~/agentic
cd ~/agentic && ./install.sh
```
Keep the clone in place — installs are symlinks pointing back into it. To pick up
new skills, just `git pull && ./install.sh`.

## Layout

| Path | What it is |
|------|------------|
| `skills/<name>/SKILL.md` | Source of truth for a skill (Claude SKILL.md format). |
| `context/AGENTS.md` | Shared global conventions, loaded by all three tools. |
| `config/create-pr.defaults.yml` | Template copied to `~/.agentic/create-pr.defaults.yml`. |
| `hooks/<name>.sh` | Guardrails the tools run themselves — see the table below. |
| `lib/build.mjs` | Zero-dep generator + skill linter. `build` (lint all, emit Gemini artifacts) and `compile <skill> <project>`. |
| `lib/settings.mjs` | Merges our hooks block and `attribution` into each Claude `settings.json` without touching anything else. |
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
| `AGENTIC_HOOKS` | all | Comma list of hook scripts to register, without `.sh`. |

A config dir whose `skills/` is already a symlink (pointing at another dir's
skills) is left exactly as it is — the installer reports it as inherited.

## Guardrails

Hooks registered in every Claude config dir. They run whatever the permission
mode, so they hold in auto mode too. Turn any of them off per machine with
`AGENTIC_HOOKS`, or per repo with `hooks.disable` in `.agentic/harness.yml`.

| Hook | Runs on | What it does |
|---|---|---|
| `guard-outbound.sh` | before Bash / MCP | Asks first for GitHub or GitLab writes, `git push`, writing API calls, and chat or email sends. Matches the whole command, so `bash -c "…"` and `… && git push` are caught. |
| `guard-git.sh` | before Bash | Refuses `reset --hard`, `clean -f`, `branch -D`, wholesale `checkout -- .` on a dirty tree, force-pushing the default branch, and commit messages carrying a co-author or "Generated with" trailer. `--force-with-lease` on your own branch is fine. |
| `protect-files.sh` | before Edit / Write | Refuses edits to `.env*` (but not `.env.example`), lockfiles, anything inside `.git/`, and globs listed under `protected` in the repo's harness config. |
| `format-on-edit.sh` | after Edit / Write | Formats the edited file with the project's own formatter (prettier, biome, ruff, black, gofmt, rustfmt). Silent when none is configured; never blocks. |
| `watch-deps.sh` | after Edit / Write | When a dependency manifest gains an entry compared with `HEAD`, asks the agent to justify it against the lean-code ladder. Once per dependency per session; never blocks. |
| `session-context.sh` | session start, directory change | Injects branch, uncommitted work, recent commits, the previous handoff note, and any in-progress track handovers. Records a session baseline outside the repo. |
| `on-stop.sh` | session end | If the session changed files and no handoff note was written, says so once. Never twice, never when nothing changed. |

## Skills

Invoked as `/<name>` in any tool after install. See **[SKILLS.md](SKILLS.md)** for
full details — config, scope, and behavior.

| Skill | What it does |
|-------|--------------|
| `/workon` | Scope a ticket (GitHub/Jira/Linear) or a plain feature description into a local plan + per-track handover docs; plans only, never executes. |
| `/create-pr` | Create a PR following the repo's conventions; self-configures per repo, asks before pushing. |
| `/new-skill` | Scaffold a new skill from a questionnaire (project or global scope). |
| `/init-context` | Generate/refresh the repo's `AGENTS.md` so all three tools understand the project. |
| `/address-review` | Apply a PR's review comments — confirms the plan before editing, asks before pushing. |
| `/handoff` | Write `.docs/SESSION.md` so the next session resumes where this one stopped. |
| `/check` | Run the project's own lint, type, and test commands; fix what fails within limits; report honestly. |
| `/test` | Add tests covering the current diff, in the project's own idiom. |
| `/implement` | Execute one track of a `/workon` plan, verify it, and update its handover. |
| `/review` | Read-only review of a PR or branch against the project's invariants, or `/review repo` to audit existing code. |
| `/commit` | One clean commit following the repo's conventions; refuses on red checks unless overridden. |
| `/sync-branch` | Rebase onto the default branch, resolving conflicts with confirmation. |
| `/fix-ci` | Reproduce a failing CI job locally, fix it, stop before pushing. |
| `/journal` | Append a dated entry to the repo's journal — decisions, not the diff. |

### Subagents

Linked into every config dir as `agents/`. `reviewer` reviews read-only. The
build lints its tool grants the same way it lints skills.

### Per-project commands

| Command | What it does |
|---|---|
| `agentic init [path]` | Register a project and set up its local harness files. |
| `agentic update [path…]` | Refresh what the harness owns in registered projects. `--dry-run` previews. |
| `agentic projects` | List registered projects and whether each has a harness config. |
| `agentic unmanage <path>` | Stop managing a project, leaving its files in place. |
| `agentic debt [path]` | List `shortcut:` markers in code, tagging any that name no upgrade trigger. |
| `agentic doctor --projects` | Verify the install, then every registered project. |

An update **adds** what is missing and never rewrites what you edited. Files we
wrote are tracked by hash, so a file you changed by hand is reported and left
alone. Project skills, MCP config, permission lists, and anything git tracks are
never touched.

Add one with `/new-skill`, or by hand: drop `skills/<name>/SKILL.md` and run
`bin/agentic build` (then `./install.sh` to link it into Gemini/Codex). Skills find
this repo via `~/.agentic/repo`, written at install time.

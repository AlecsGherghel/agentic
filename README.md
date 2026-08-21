# agentic

One source of truth for agent skills + shared context, installed across
**Claude Code**, **Codex CLI**, and **Gemini CLI**, on any machine.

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
git clone <remote> ~/agentic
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
| `lib/build.mjs` | Zero-dep generator. `build` (all skills → `dist/`) and `compile <skill> <project>` (one skill → a project's `.claude`/`.gemini`). |
| `install.sh`, `bin/agentic` | Installer + CLI (`build` / `install` / `uninstall` / `doctor`). |
| `SKILLS.md`, `INSTALL.md` | Per-skill reference and install guide. |
| `dist/` | Generated artifacts (gitignored). |

## How it maps to each tool

- **Claude Code** — `~/.claude/skills/<name>` is symlinked to the source dir.
  Shared context via an `@…/context/AGENTS.md` import in `~/.claude/CLAUDE.md`.
- **Gemini CLI** — `dist/gemini/<name>.toml` symlinked into `~/.gemini/commands/`.
  Shared context imported into `~/.gemini/GEMINI.md`.
- **Codex CLI** — `dist/codex/<name>.md` symlinked into `~/.codex/prompts/`.
  Reads `~/.codex/AGENTS.md` (symlinked to `context/AGENTS.md`) natively.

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

Add one with `/new-skill`, or by hand: drop `skills/<name>/SKILL.md` and run
`bin/agentic build` (then `./install.sh` to link it into Gemini/Codex). Skills find
this repo via `~/.agentic/repo`, written at install time.

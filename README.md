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
| `install.sh`, `bin/agentic` | Installer + CLI (`build` / `install` / `doctor`). |
| `dist/` | Generated artifacts (gitignored). |

## How it maps to each tool

- **Claude Code** — `~/.claude/skills/<name>` is symlinked to the source dir.
  Shared context via an `@…/context/AGENTS.md` import in `~/.claude/CLAUDE.md`.
- **Gemini CLI** — `dist/gemini/<name>.toml` symlinked into `~/.gemini/commands/`.
  Shared context imported into `~/.gemini/GEMINI.md`.
- **Codex CLI** — `dist/codex/<name>.md` symlinked into `~/.codex/prompts/`.
  Reads `~/.codex/AGENTS.md` (symlinked to `context/AGENTS.md`) natively.

## The `/create-pr` skill

Configures itself on first use per repo and remembers the answers.

- First run in a repo: asks setup questions (issue-key pattern, commit/PR format,
  co-author policy, base branch, …), saves them to
  `<repo>/.agentic/create-pr.local.yml`, and keeps that file out of git via
  `.git/info/exclude` (no tracked files touched).
- Later runs: read the saved config and open the PR — no questions.
- Global defaults live in `~/.agentic/create-pr.defaults.yml`, so a brand-new repo
  usually only needs its issue-key prefix and base branch.

## The `/new-skill` skill (bootstrap skills on the fly)

Generates new skills from a short questionnaire so you don't hand-write
`SKILL.md` files.

- Asks: name, description, what it does, **scope** (this project vs your global
  library), trigger style, target tools, and tracking.
- Authors one canonical `SKILL.md`, then compiles it for the chosen tools via the
  same generator (no duplicated translation logic).
- **Project scope** → writes `.claude/skills/<name>/` + `.gemini/commands/<name>.toml`
  into the repo (Codex has no project-level commands; use global scope, or
  `--codex-user`, for Codex coverage).
- **Global scope** → adds it to `skills/` here and re-runs `install.sh`, so it's
  available everywhere.

Skills locate this repo via `~/.agentic/repo` (written at install time).

## Other skills

- **`/init-context`** — analyze a repo and generate/refresh its `AGENTS.md` (stack,
  build/run/test commands, conventions) so all three tools understand the project.
- **`/address-review`** — fetch a PR's review comments via `gh` and apply them, then
  commit and push following the repo's conventions.

## Adding skills manually

Drop `skills/<name>/SKILL.md`, run `bin/agentic build` (then `install.sh` to link
it into Gemini/Codex). Or just run `/new-skill`.

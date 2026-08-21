# Installing agentic

How to install this repo's skills + shared context into Claude Code, Codex CLI,
and Gemini CLI. The installer is **idempotent** — safe to re-run anytime.

This repo is **maintained on one machine** and **installed for use on others**.
The steps are the same; see [Roles](#roles).

## Prerequisites

- **bash** and **git** — to run the installer and clone the repo.
- **Node.js** (≥ 16.7) — used by the zero-dependency generator (`lib/build.mjs`).
  No `npm install` needed.
- The agent CLIs themselves (`claude`, `codex`, `gemini`) are **not required at
  install time** — the installer just creates the config/symlinks they'll read.
  Install whichever ones you use.
- `gh` (GitHub CLI) — only needed at runtime by the `/create-pr` skill.

## Quick start

```sh
git clone <remote> ~/agentic     # any stable location; keep it in place
cd ~/agentic
./install.sh                     # build + symlink into your tools
bin/agentic doctor               # verify everything linked
```

That's it — open Claude/Codex/Gemini and the skills appear as `/create-pr`,
`/new-skill`. (Gemini may need `/commands reload`; restart Codex if it was open.)

## What the installer does

`./install.sh` (or `bin/agentic install`):

1. Runs `git init` if the repo isn't a git repo yet (no-op on a fresh clone).
2. Builds per-tool artifacts into `dist/` via `node lib/build.mjs`.
3. Creates these **symlinks** (existing real files are backed up to
   `*.pre-agentic.bak` first):

   | Link created | Points to |
   |---|---|
   | `~/.claude/skills/<name>` | `skills/<name>` (source dir) |
   | `~/.gemini/commands/<name>.toml` | `dist/gemini/<name>.toml` |
   | `~/.codex/prompts/<name>.md` | `dist/codex/<name>.md` |
   | `~/.codex/AGENTS.md` | `context/AGENTS.md` |

4. Adds a managed import block (`# >>> agentic >>>` … `# <<< agentic <<<`) to
   `~/.claude/CLAUDE.md` and `~/.gemini/GEMINI.md` pointing at
   `@<repo>/context/AGENTS.md` (these tools don't read AGENTS.md natively; Codex
   does, hence the direct symlink above). Existing content is preserved.
5. Writes `~/.agentic/repo` (the repo path, so skills can find the framework) and
   copies `config/create-pr.defaults.yml` to `~/.agentic/` (never overwriting an
   existing copy).

> **Symlinks mean the clone must stay put.** If you move/delete the repo, the
> links break — re-run `./install.sh` from the new location.

## Verify

```sh
bin/agentic doctor
```
Every line should read `ok`. `MISS` = not linked (re-run install); `WARN` = a real
file is in the way (it'll be backed up on the next install).

## Updating

```sh
cd ~/agentic
git pull && ./install.sh     # picks up new/removed skills and content changes
```
After editing an *existing* skill on the maintainer machine, `bin/agentic build`
alone is enough (Claude is already live via the source symlink).

## Roles

- **Maintainer machine** (where you write skills): edit under `skills/`, run
  `./install.sh` after adding/removing a skill. Commit + push so consumers can pull.
- **Consumer machines** (use only): `git clone && ./install.sh`; update with
  `git pull && ./install.sh`. Don't author global-scope skills here — they won't
  propagate back.

## Uninstall

```sh
bin/agentic uninstall            # remove our symlinks + import blocks; restore backups
bin/agentic uninstall --purge    # also remove ~/.agentic (repo marker + create-pr defaults)
```

Safe by design: it only removes symlinks that point **into this repo**, restores
any `*.pre-agentic.bak` it created, strips the managed `@AGENTS.md` import block
from `CLAUDE.md` / `GEMINI.md`, and leaves project-level `.agentic/` configs in your
repos untouched. Without `--purge`, your global `~/.agentic/create-pr.defaults.yml`
is kept.

## Troubleshooting

- **`node: command not found`** — install Node ≥ 16.7, then re-run `./install.sh`.
- **Skill doesn't show up** — Gemini: `/commands reload`; Codex/Claude: restart the
  session. Then `bin/agentic doctor` to confirm the link exists.
- **Broken links after moving the repo** — re-run `./install.sh` from the new path.
- **`/create-pr` can't open a PR** — install/auth the `gh` CLI (`gh auth login`).

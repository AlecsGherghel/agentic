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
- `gh` (GitHub CLI) — needed at runtime by the skills that talk to GitHub:
  `/create-pr`, `/review`, `/watch` and `/workon`.
- **python3** (required) — the guardrail hooks use it to split a shell command
  into the commands that it runs. macOS ships it with the Xcode command line
  tools. The installer stops when `python3` does not run. Without it, the guards
  ask about each command that they check.
- `jq` (optional) — the hooks use it to read the event. macOS 15 and later ship
  it. Without it, the hooks use python3.
- `agentic doctor` reports all four, so run it after installing.

## Quick start

```sh
git clone git@github.com:AlecsGherghel/agentic.git ~/agentic   # keep it in place
cd ~/agentic
./install.sh                     # build + symlink into your tools
agentic doctor                   # verify everything linked (bin/agentic doctor before the first install)
```

That's it — open Claude/Codex/Gemini and the skills appear as `/create-pr`,
`/flow` and the rest. (Gemini may need `/commands reload`; restart Codex if it was open.)

## What the installer does

`./install.sh` (or `bin/agentic install`):

1. Runs `git init` if the repo isn't a git repo yet (no-op on a fresh clone).
2. Builds per-tool artifacts into `dist/` via `node lib/build.mjs`.
3. Discovers every Claude config dir on the machine (`~/.claude` and any
   `~/.claude-*`) and creates these **symlinks** (existing real files are
   backed up to `*.pre-agentic.bak` first):

   | Link created | Points to |
   |---|---|
   | `<config dir>/skills/<name>` | `skills/<name>` (source dir) |
   | `<config dir>/agents/<name>.md` | `agents/<name>.md` |
   | `<config dir>/output-styles/ste.md` | `output-styles/ste.md` |
   | `~/.codex/skills/<name>` | `skills/<name>` (Codex 0.134+ reads it natively) |
   | `~/.codex/AGENTS.md` | `context/AGENTS.md` |
   | `~/.gemini/commands/<name>.toml` | `dist/gemini/<name>.toml` (only when Gemini is enabled) |
   | `~/.local/bin/agentic` | `bin/agentic` (set `AGENTIC_BIN_DIR` to change the folder; an existing real file is kept) |

3b. Merges a managed block into each Claude `settings.json`: the guardrail
   hooks; a small permission baseline (read-only `git`/`gh`, `git add`,
   `switch`, `fetch`, `pull --ff-only`, `merge-base` and `stash list` allowed,
   `sudo` denied).
   `guard-git` still refuses or asks about their risky forms. It sets
   `attribution` to empty strings, so no co-author trailer is added to commits
   or PR bodies. It also sets `outputStyle` to `ste`. Uninstall puts back the
   earlier value when the key is still `ste`. Everything else in the file is
   preserved, and `uninstall` removes only what was added.
   A `settings.json` that is not valid JSON is left untouched and reported.

4. Adds a managed import block (`# >>> agentic >>>` … `# <<< agentic <<<`) to
   each config dir's `CLAUDE.md` and to `~/.gemini/GEMINI.md`, pointing at
   `@<repo>/context/AGENTS.md` (these tools don't read AGENTS.md natively; Codex
   does, hence the direct symlink above). Existing content is preserved.
   After the first `agentic release`, the links point at `~/.agentic/release`.
   Before it, they point at the clone.
5. Writes `~/.agentic/repo` (the tree that the last install linked from, so skills can find the framework) and
   copies `config/create-pr.defaults.yml` to `~/.agentic/` (never overwriting an
   existing copy).

> **Symlinks mean the clone must stay put.** If you move/delete the repo, the
> links break — re-run `./install.sh` from the new location. The release
> folder is a git worktree of the clone, so it breaks too when the clone moves.

## Verify

```sh
bin/agentic doctor    # every line should read ok
bin/agentic test      # install/uninstall/reinstall + hooks, in a sandbox HOME
```
Every line should read `ok`. `MISS` = not linked (re-run install); `WARN` = a real
file is in the way (it'll be backed up on the next install).

## Updating

Before the first release, the links point at the clone:
```sh
cd ~/agentic
git pull && ./install.sh     # picks up new/removed skills and content changes
```
An edit to an *existing* skill is live at once, and needs only `bin/agentic build`.

After the first release, the links point at `~/.agentic/release`, and
`./install.sh` from the clone stops:
```sh
cd ~/agentic
git pull
bin/agentic release v1.2.0   # a new version: build, test, tag, install
agentic rollback v1.2.0      # or move to a version that already has a tag
```
An edit in the clone is live only after the next release. To test it before
that, run `./install.sh --dev`.

## Per-project setup

The user-level install covers skills, hooks, agents, and shared context. A
project also gets a few local files, none of them tracked:

```sh
cd ~/agentic
bin/agentic init ~/path/to/project    # register it, write the local files
bin/agentic update --dry-run          # preview what an update would change
bin/agentic update                    # refresh every registered project
bin/agentic projects                  # list them
```

`init` writes `CLAUDE.local.md`, creates `.agentic/`, and adds `/.agentic/`,
`/.docs/`, `/CLAUDE.local.md` and `/.claude/settings.local.json` to
`.git/info/exclude`. It never touches the
tracked ignore file. Run `/init-context` inside the project to fill
`.agentic/harness.yml` with its verified build, test, and lint commands.

`update` adds what is missing and never rewrites what you edited: files we
wrote are hash-tracked, so a hand-edited one is reported and left alone. Your
project skills, MCP config, your own permission rules, and every tracked file are
never touched. `bin/agentic unmanage <path>` stops managing a project without
deleting anything of yours.

The hooks read a trusted copy of `harness.yml` from `~/.agentic/trusted/`.
`init` and `update` make it when none exists, and never replace it. After a
change to `harness.yml`, run `bin/agentic trust` in the project. It prints the
diff and then trusts the new file. Until then the hooks use the old copy.
`init`, `update` and `trust` add an allow rule for each `check.quick`,
`check.full` and `test.one` command of the trusted copy to the untracked
`.claude/settings.local.json`. A new copy removes the old rules. `unmanage`
takes them back. A tracked `harness.yml` gives no rule. A `test.one` with an
interpreter before `{path}` (`bash {path}`) gives no rule.
`stop_check` runs `check.quick` without a shell. Put a command with shell
operators in a script.

For the `gates:` modes of a `/flow` task, see [Gate modes](README.md#gate-modes) in the README.
A mode change counts only after `bin/agentic trust`.

## Roles

- **Maintainer machine** (where you write skills): edit under `skills/`, then
  update as in [Updating](#updating). Commit + push so consumers can pull.
- **Consumer machines** (use only): `git clone && ./install.sh`; update as in
  [Updating](#updating). Don't author global-scope skills here — they won't
  propagate back.

## Uninstall

```sh
bin/agentic uninstall              # remove our symlinks, import blocks and settings entries
bin/agentic uninstall --projects   # also stop managing every registered project
bin/agentic uninstall --purge      # also remove ~/.agentic: repo marker, create-pr
                                   # defaults, project registry and session baselines
```

Safe by design: it only removes symlinks that point **into this repo**, puts back
any file a link replaced (from its `*.pre-agentic.bak`), strips the managed `@AGENTS.md` import block
from `CLAUDE.md` / `GEMINI.md`, and leaves project-level `.agentic/` configs in your
repos untouched. `settings.json.pre-agentic.bak` stays as a record of the file
before the first install. Without `--purge`, your global
`~/.agentic/create-pr.defaults.yml` is kept.

## Troubleshooting

- **`node: command not found`** — install Node ≥ 16.7, then re-run `./install.sh`.
- **Skill doesn't show up** — Gemini: `/commands reload`; Codex/Claude: restart the
  session. Then `bin/agentic doctor` to confirm the link exists.
- **Broken links after moving the repo** — re-run `./install.sh` from the new path;
  hook entries pointing at the old location are replaced.
- **A config dir was missed** — it needs a `settings.json`, `.claude.json`,
  `sessions/` or `projects/` to be recognized. Force the list with
  `AGENTIC_CLAUDE_DIRS="$HOME/.claude:$HOME/.claude-work" ./install.sh`.
  Separate the folders with a colon, as in `PATH`.
- **A hook blocks something it shouldn't** — the reason names the command.
  On this machine, set `AGENTIC_HOOKS` to the hooks you want, without that one,
  and re-run install. In one repo, list it under `hooks.disable` in
  `.agentic/harness.yml` (the two guards cannot be disabled per repo). Or fix
  the pattern in `hooks/`.
- **`/create-pr` can't open a PR** — install/auth the `gh` CLI (`gh auth login`).

---
name: init-context
description: Write this repo's agent context and command config into .agentic/ — verified build/test/lint commands, a sourced description of the project, and staleness hashes — without adding a single tracked file. Use when onboarding a repo to agentic tools, when commands or structure changed, or when the user asks to (re)generate project context.
argument-hint: "[--refresh] [--share]"
allowed-tools: Bash(git rev-parse:*), Bash(git status:*), Bash(git log:*), Bash(git branch:*), Bash(ls:*), Bash(cat:*), Bash(shasum:*), Read, Glob, Grep, Write, Edit, AskUserQuestion
---

# init-context

Teach this repo to every agentic tool, with facts you verified, in files git
never sees.

## 0. Inputs and the hard rule

Arguments: $ARGUMENTS — `--refresh` updates existing files, `--share` writes a
team-visible `AGENTS.md` instead (only when the user explicitly asks).

**Default mode writes exactly these paths and nothing else:**
- `<repo-root>/.agentic/context.md`
- `<repo-root>/.agentic/harness.yml`
- `<repo-root>/CLAUDE.local.md` — one line: `@.agentic/context.md`
- `<repo-root>/.agentic/kb/*.md` — only the files that do not exist yet

Never create or edit `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, or any other
tracked file in default mode. If they already exist, read them as input and
leave them alone.

## 1. Locate and exclude

Find the root with `git rev-parse --show-toplevel`. Before writing anything,
ensure `<repo-root>/.git/info/exclude` contains these three lines, appending
only what is missing:

```
/.agentic/
/.docs/
/CLAUDE.local.md
```

Leave `/.docs/` out of that list when the repo already tracks `.docs/` —
`git ls-files --error-unmatch .docs` succeeds. It committed the folder on
purpose, and excluding it leaves every new file under it silently uncommitted.

Never edit the tracked ignore file. If the repo is not a git repo, say so and
stop — there is nowhere safe to put local-only files.

## 2. Gather signals, and verify every command

Read `package.json`, `pyproject.toml`, `requirements.txt`, `go.mod`,
`Cargo.toml`, `Gemfile`, `Makefile`, `Justfile`, `Taskfile`, CI workflows,
linter and formatter configs, `CONTRIBUTING.md`, and any existing `AGENTS.md`
or `CLAUDE.md`.

**A command goes in the config only if you confirmed it exists**, by the
cheapest safe means:
- a script key present in `package.json`;
- a target listed by a dry run of `make`;
- a tool that answers `--help`;
- a test path that exists on disk.

Never execute a build or a test suite just to check — confirming the command
exists is enough. A command you could not confirm is either dropped or written
with `# unverified` next to it. Never present a guess as fact.

## 3. Write `.agentic/harness.yml`

```yaml
schema: 1
check:
  quick: <lint + typecheck, or ~>
  full: <the linters of quick && the full test suite, or ~>
test:
  one: <single-test command, {path} where the path goes, or ~>
format: <formatter command, {path} for the file, or ~>
protected:                 # globs protect-files.sh will refuse to edit
  - <generated or migrated paths>
hooks:
  disable:                 # one hook name per line; the two guards cannot be disabled
    # - format-on-edit
stop_check: false          # true runs check.quick when a session stops, once
budget:
  lines: ~                 # ~ or absent = 300; 0 = no budget. /check and the
                           # stop hook warn when a session adds more
# flow:                    # /flow; omit for defaults
#   tracks: [API, WEB]     # optional track names; without it /flow makes a track for each part with its own context
#   models: { reviewer_high: opus }   # optional, by role: implementer, implementer_high, reviewer, reviewer_high, scout; without it /flow selects
#   stages: [implement, check, review, commit, sync, pr, ci, comments, merge]
#   # a project skill runs in place: - { skill: deploy-preview }
sources:                   # staleness detection — file: sha256 of first 4096 bytes
  package.json: <hash>
review: .agentic/review.md # optional, project invariants for /review
```

Use `~` for anything the project genuinely does not have. An honest gap beats
an invented command.

The gates run `check.full`, or `check.quick` where there is no `check.full`.
Put each linter that the repo configures into that command, before the tests.
A linter in `check.quick` alone stops no commit. `agentic doctor --projects`
flags a gate command that runs none of the configured linters.

Each time you write `harness.yml`, on a first run or a refresh, tell the user to
run `agentic trust`. The hooks read the trusted copy until then. Do not run it
yourself.

## 4. Write `.agentic/context.md`

Aim for one screen. Every factual line names where it came from, so a reader
can re-check it:

```markdown
# <project> — agent context
_Generated <date> by /init-context. Local only; never committed._

## What this is
<one paragraph, sourced from README.md or the package manifest>

## Stack
- <language, framework, package manager> (source: <file>)

## Commands
See `.agentic/harness.yml`. <anything the config cannot express>

## Structure
- `<dir>/` — <what lives here> (source: observed)

## Conventions
- <commit format, branch naming, PR norms> (source: git log / CONTRIBUTING.md)

## Review invariants
- <rules a reviewer must check in this codebase, if any are evident>

## Gotchas
- <non-obvious traps> (source: <file or observation>)
```

Do not write an overview paragraph guessed from a directory listing. If the
repo does not say what it is, write that it does not say.

## 5. Write the Claude shim

`<repo-root>/CLAUDE.local.md` containing exactly the line `@.agentic/context.md`
followed by a newline. `agentic update` tracks this file by hash, so any other
bytes make it look hand-edited and it stops being refreshed.
Codex picks the same file up through the global user-level instruction to read
`.agentic/context.md` when present. Gemini: mention that it only reads
`GEMINI.md`, which default mode does not write.

## 5a. Create the knowledge base

Create `<repo-root>/.agentic/kb/` with these six files:
`services.md`, `queries.md`, `runbooks.md`, `decisions.md`, `lessons.md`, `inbox.md`.

Write one header line in each new file, for example `# Services`.
Never overwrite or empty a kb file that exists. The user owns the kb.

Each fact in the kb is one line. End it with its source and the date you verified it:

```
- <fact> (source: <session|file:line|commit>, verified: <YYYY-MM-DD>)
```

The session-start hook lists each topic and its fact count, not the content.
It also lists the nearest parent kb below `$HOME`, for example `~/projects/<group>/.agentic/kb`.

## 6. Refreshing

With `--refresh`, or when the files already exist: show a section-by-section
diff — added, changed, dropped, one line each — and confirm before writing.
Never silently drop a hand-written section. Recompute the `sources` hashes so
staleness detection stays accurate.

## 7. `--share` mode

Only on explicit request: write the same content to a tracked `AGENTS.md`
instead, and say clearly that this file will be committed and seen by the
team. Never edit a pre-existing team `AGENTS.md` without being asked.

## 8. Report

List the paths written and the kb files created, the commands recorded and how each was verified,
anything left `~`, and the exclude lines added. Confirm in one sentence that
`git status` is unchanged.

## Notes
- Accuracy over completeness. A short file with correct commands beats a long
  one with plausible ones.
- The session-start hook reads these files. Stale hashes surface as a warning,
  so re-run this skill when the build system changes.

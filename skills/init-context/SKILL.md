---
name: init-context
description: Analyze this repository and generate or refresh its AGENTS.md — stack, setup, build/run/test commands, structure, and conventions — so Claude Code, Codex, and Gemini all understand the project. Use when onboarding a repo to agentic tools, when commands or structure changed, or when the user asks to (re)generate project context / AGENTS.md.
argument-hint: "[--refresh]"
allowed-tools: Bash(git:*), Bash(ls:*), Bash(cat:*), Bash(find:*), Read, Glob, Grep, Write, Edit, AskUserQuestion
---

# init-context

Produce a concise, accurate `AGENTS.md` (or, when a team-owned one already
exists, `AGENTS.local.md`) at the repo root that teaches any agentic tool how
to work in this project. Verify everything against real files — do not guess
commands.

## 1. Find the repo root and pick the target file
Use `git rev-parse --show-toplevel`; all paths below are relative to it.

- If `AGENTS.local.md` already exists, you're updating it — that's the target.
- Else if `AGENTS.md` exists and `$ARGUMENTS` does **not** contain `--refresh`,
  default to local mode: the target is a new `AGENTS.local.md`, and the
  existing `AGENTS.md` is read-only context (step 2) so you don't restate what
  it already covers. Never edit a pre-existing, team-owned `AGENTS.md` without
  being explicitly asked to.
- Else if `AGENTS.md` exists and `--refresh` **is** passed, you're updating it
  in place — the target is `AGENTS.md`.
- Else (nothing exists yet), the target is a fresh `AGENTS.md`.

Read the target file now if it already exists, plus any existing `CLAUDE.md` /
`GEMINI.md`.

## 2. Gather signals (read, don't assume)
- **Stack & deps**: `package.json`, `pyproject.toml` / `requirements.txt`,
  `go.mod`, `Cargo.toml`, `Gemfile`, `pom.xml`, etc. Identify the package manager
  from the lockfile (`pnpm-lock.yaml`, `yarn.lock`, `poetry.lock`, …).
- **Commands**: scripts in `package.json`, a `Makefile` / `Justfile` / `Taskfile`,
  and CI workflows (`.github/workflows/*`) — these reveal the *real* build / test /
  lint / run commands. Prefer commands you can see over conventional guesses.
- **Layout**: top-level dirs and entry points.
- **Conventions**: `.editorconfig`, linter/formatter configs (eslint, prettier,
  ruff, black…), `CONTRIBUTING.md`, any existing `.cursorrules` / `CLAUDE.md`.
- **Tests**: the framework, and how to run the whole suite AND a single test/file.
- **Git workflow**: `git log --oneline -30` on the default branch for real
  commit-message patterns (issue-key prefix? conventional-commits? imperative
  style?); recent branch names for naming/strategy (trunk-based? `feature/*`?
  `<key>-*`?); `.github/pull_request_template.md` or `CONTRIBUTING.md` for PR
  process norms (draft-first? required reviewers? squash vs merge?). If
  `<repo-root>/.agentic/create-pr.local.yml` exists, treat its commit/PR fields
  as authoritative — surface them rather than re-deriving, so this file and
  `create-pr` never disagree.

## 3. Draft
Keep it tight and high-signal (aim for ~one screen). Suggested sections:
- **Overview** — one paragraph: what this project is.
- **Stack** — languages, frameworks, package manager.
- **Setup** — install deps; env/secrets needed to run.
- **Build / Run / Test / Lint** — exact commands, including single-test.
- **Structure** — the few dirs that matter and what lives where.
- **Conventions** — only project-specific ones (defer to the user-level rules):
  formatting/lint tooling, commit message format (and whether an issue key is
  required), branch naming/strategy, and PR process norms (draft-first,
  required reviewers, squash vs merge). Include only what's actually observed
  in history or docs — never invent a convention that isn't evidenced.
- **Gotchas** — non-obvious things that would trip up an agent.

In local mode, only include what the existing `AGENTS.md` doesn't already
cover, or where you're deliberately recording a personal override — don't
duplicate it wholesale.

If the target file already exists (refreshing `AGENTS.md` with `--refresh`, or
updating an existing `AGENTS.local.md`), don't just show a fresh draft:
produce an explicit section-by-section diff against its current content —
added / changed / dropped, one line per section — and confirm before writing.
Never silently drop a hand-written section because it seemed safe to cut; flag
it and ask. For a brand-new file there's nothing to diff — just show the draft.

## 4. Write and wire it up
- Write the target file chosen in step 1.
- Make Claude and Gemini read whichever of `AGENTS.md` / `AGENTS.local.md`
  exist (neither reads AGENTS.md natively). Ensure `CLAUDE.md` and `GEMINI.md`
  at the repo root contain one import line per existing file, creating the
  files if absent or adding the lines inside a `# >>> agentic >>>` …
  `# <<< agentic <<<` block without disturbing other content:

  ```
  @AGENTS.md
  @AGENTS.local.md
  ```
  (include only the line(s) for files that actually exist.)

- **Codex caveat**: Codex reads at most one context file per directory
  (`AGENTS.override.md` if present, else `AGENTS.md` — never both, and never a
  same-directory companion file). It will **never** see `AGENTS.local.md`.
  There's no workaround short of duplicating content into the shared file,
  which defeats the point of local-only — say this plainly in the report
  (step 6) rather than implying parity that doesn't exist.

## 5. Tracking
- `AGENTS.md` is normally **committed** (teammates and CI benefit).
- `AGENTS.local.md` is always personal-only: append `/AGENTS.local.md` to
  `<repo-root>/.git/info/exclude` (create the file if needed; don't duplicate
  the line if it's already there) — never edit the tracked `.gitignore`.

## 6. Report
Summarize what was detected and which file actually changed (`AGENTS.md` or
`AGENTS.local.md`). Note: Codex picks up `AGENTS.md` immediately but never
sees `AGENTS.local.md`; Claude/Gemini load either next session (Gemini:
`/memory refresh`).

## Notes
- Accuracy over completeness — a short file with correct commands beats a long
  one with guessed ones.
- Don't restate the global conventions already in the user-level AGENTS.md;
  capture only what's specific to this repo.
- Local mode is the default the moment a team `AGENTS.md` exists — `--refresh`
  is required to actually edit the shared file. Never modify a committed,
  team-owned file without being asked to.

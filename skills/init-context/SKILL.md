---
name: init-context
description: Analyze this repository and generate or refresh its AGENTS.md — stack, setup, build/run/test commands, structure, and conventions — so Claude Code, Codex, and Gemini all understand the project. Use when onboarding a repo to agentic tools, when commands or structure changed, or when the user asks to (re)generate project context / AGENTS.md.
argument-hint: "[--refresh]"
allowed-tools: Bash(git:*), Bash(ls:*), Bash(cat:*), Bash(find:*), Read, Glob, Grep, Write, Edit, AskUserQuestion
---

# init-context

Produce a concise, accurate `AGENTS.md` at the repo root that teaches any agentic
tool how to work in this project. Verify everything against real files — do not
guess commands.

## 1. Find the repo root
Use `git rev-parse --show-toplevel`; all paths below are relative to it. Read any
existing `AGENTS.md`, `CLAUDE.md`, or `GEMINI.md` first. If one exists (or
$ARGUMENTS contains `--refresh`), you are updating, not starting blank.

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

## 3. Draft AGENTS.md
Keep it tight and high-signal (aim for ~one screen). Suggested sections:
- **Overview** — one paragraph: what this project is.
- **Stack** — languages, frameworks, package manager.
- **Setup** — install deps; env/secrets needed to run.
- **Build / Run / Test / Lint** — exact commands, including single-test.
- **Structure** — the few dirs that matter and what lives where.
- **Conventions** — only project-specific ones (defer to the user-level rules).
- **Gotchas** — non-obvious things that would trip up an agent.

Show the draft to the user and refine before writing.

## 4. Write and wire it up
- Write `AGENTS.md` at the repo root. When refreshing, preserve hand-written
  sections worth keeping.
- Make Claude and Gemini read it (neither reads AGENTS.md natively). Ensure
  `CLAUDE.md` and `GEMINI.md` at the repo root contain exactly this import line,
  creating the files if absent or adding the line inside a
  `# >>> agentic >>>` … `# <<< agentic <<<` block without disturbing other content:

  ```
  @AGENTS.md
  ```

- Codex needs nothing — it reads `AGENTS.md` directly.

## 5. Tracking
`AGENTS.md` is normally **committed** (teammates and CI benefit). If the user wants
it personal-only, add `/AGENTS.md` (and the two shims) to `.git/info/exclude`
instead of editing the tracked `.gitignore`.

## 6. Report
Summarize what was detected and written. Note: Codex picks it up immediately;
Claude/Gemini load it next session (Gemini: `/memory refresh`).

## Notes
- Accuracy over completeness — a short AGENTS.md with correct commands beats a long
  one with guessed ones.
- Don't restate the global conventions already in the user-level AGENTS.md; capture
  only what's specific to this repo.

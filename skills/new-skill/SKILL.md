---
name: new-skill
description: Scaffold a new agent skill from a short questionnaire — author a well-structured SKILL.md and compile it for the chosen tools. Use when the user wants to create, bootstrap, add, or generate a new skill or slash command, for the current project or for their global agentic library.
argument-hint: "[skill name or short description]"
allowed-tools: Bash(mkdir:*), Bash(cat:*), Bash(readlink:*), Bash(test:*), Bash(git rev-parse:*), Read, Write, Edit, AskUserQuestion
---

# new-skill

Bootstrap a new skill quickly: ask a few questions, write one canonical
`SKILL.md`, then compile it into each chosen tool's format with the agentic
generator. Keep it fast — infer defaults, ask only what you can't.

## 1. Questionnaire

Use $ARGUMENTS as the starting point (a name or rough description) if provided.
Propose defaults; confirm rather than interrogate. Collect:

1. **name** — kebab-case identifier (becomes the `/command`). Derive from the title.
2. **description** — one line saying WHAT it does and WHEN to use it. This is the
   most important field: it decides when the skill auto-triggers. Be concrete.
3. **what it does** — 1–3 sentences; you will expand this into numbered steps.
4. **scope** — `project` (this repo only) or `global` (add to the agentic library,
   available in every repo on every machine).
5. **trigger** — user-invoked only, or also model-auto-invoked (default: both).
6. *(project scope)* **tools** — Claude / Gemini / Codex (default: Claude, plus
   Gemini only if `AGENTIC_TOOLS` includes it; Codex has no project-level skills
   — see step 4).
7. *(project scope)* **tracking** — commit to the repo (default) or keep it local
   (gitignored).

Infer `allowed-tools` (least privilege) and `argument-hint` from the description;
confirm if uncertain.

## 2. Locate the agentic framework

Read `<repo>` from `~/.agentic/repo` (written at install time). If absent, derive
it from `readlink ~/.claude/skills/new-skill` (strip the trailing
`/skills/new-skill`). You'll compile with `<repo>/lib/build.mjs`.

## 3. Author the canonical SKILL.md

Match the style of the skills in `<repo>/skills/`:

- **Frontmatter**: `name`, `description`, `argument-hint` (if it takes args),
  `allowed-tools` (only what the steps use). For user-invoked-only, add
  `disable-model-invocation: true`.
- **Body**: a one-line intro, then a numbered, imperative procedure, and a final
  **Notes** section for edge cases. Prefer prose instructions the agent executes
  (portable across tools) over tool-specific template injection. Use `$ARGUMENTS`
  for inputs.

Write it to:
- **global** → `<repo>/skills/<name>/SKILL.md`
- **project** → `<project-root>/.claude/skills/<name>/SKILL.md`
  (find the root with `git rev-parse --show-toplevel`).

Show the draft to the user; refine before continuing.

## 4. Compile for the chosen tools

Running the generator (`node …/build.mjs`) and the installer (`bash …/install.sh`)
is **not** pre-approved — a blanket interpreter grant would undo the narrow
permissions everywhere else. Expect one permission prompt per command; say what
it will do before you run it.

- **global scope**: run `bash <repo>/install.sh`. It rebuilds and re-links every
  skill into Claude and Codex, and Gemini too when `AGENTIC_TOOLS` includes it
  (idempotent). Claude is live immediately; remind the user to restart Codex
  (and Gemini, if installed). If they want it on other machines,
  remind them to commit + push the agentic repo.
- **project scope**: run
  `node <repo>/lib/build.mjs compile <project-root>/.claude/skills/<name> <project-root> --tools=<selected>`
  This writes `<project>/.gemini/commands/<name>.toml`. Codex is skipped (no
  project-level skills) — suggest `global` scope, or add `--codex-user` to copy
  the skill into `~/.codex/skills/`, where every repo sees it.

If the generator can't be found, fall back to writing the Gemini `.toml` by hand:
`description = "<desc>"` then a `prompt = '''…'''` literal containing the body with
`$ARGUMENTS` replaced by `{{args}}`.

## 5. Tracking (project scope)

- **commit** (default): leave files tracked; list them so the user can commit.
- **local/gitignored**: append the new paths (e.g. `/.claude/skills/<name>/` and
  `/.gemini/commands/<name>.toml`) to `<project-root>/.git/info/exclude` — never
  edit the tracked `.gitignore`.

## 6. Confirm

Report what was created, where, and how to invoke it (`/<name>`). Note that
Gemini may need `/commands reload`, and global skills need other tools restarted.

## Notes
- A vague `description` is the #1 reason a skill never auto-triggers — make it name
  the situation explicitly.
- Least-privilege `allowed-tools`: add only what the procedure actually calls.
- Keep the body tool-agnostic; the generator handles per-tool token differences.

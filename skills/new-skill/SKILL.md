---
name: new-skill
description: Scaffold a new agent skill from a short questionnaire — author a well-structured SKILL.md and compile it for the chosen tools. Use when the user wants to create, bootstrap, add, or generate a new skill or slash command, for the current project or for their global agentic library.
argument-hint: "[skill name or short description]"
allowed-tools: Bash(mkdir:*), Bash(cat:*), Bash(readlink:*), Bash(test:*), Bash(git rev-parse:*), Read, Write, Edit, AskUserQuestion
---

# new-skill

Make a new skill quickly. Ask a few questions. Write one canonical
`SKILL.md`. Then compile it into the format of each chosen tool with the agentic
generator. Work fast. Infer defaults. Ask only what you cannot infer.

## 1. Questionnaire

If the user gave $ARGUMENTS, use it as the starting point. It is a name or a rough description.
Propose defaults. Ask the user to confirm. Do not interrogate. Collect:

1. **name** — a kebab-case identifier. It becomes the `/command`. Derive it from the title.
2. **description** — one line that says WHAT the skill does and WHEN to use it.
   This is the most important field. It decides when the skill auto-triggers. Be concrete.
3. **what it does** — 1–3 sentences. You expand these into numbered steps.
4. **scope** — `project` (this repo only) or `global` (add to the agentic library).
   A global skill is available in every repo on every machine.
5. **trigger** — user-invoked only, or also model-invoked. The default is both.
6. *(project scope)* **tools** — Claude, Gemini, or Codex. The default is Claude.
   Add Gemini only if `AGENTIC_TOOLS` includes it.
   Codex has no project-level skills. See step 4.
7. *(project scope)* **tracking** — commit to the repo (the default) or keep the files local
   (gitignored).

Infer `allowed-tools` from the description. Use least privilege. Infer `argument-hint` from the description too.
If you are not sure, ask the user to confirm.

## 2. Locate the agentic framework

Read `<repo>` from `~/.agentic/repo`. The installer writes this file. If the file does not exist, derive
`<repo>` from `readlink ~/.claude/skills/new-skill`. Strip the trailing
`/skills/new-skill`. You compile with `<repo>/lib/build.mjs`.

## 3. Author the canonical SKILL.md

Use the same style as the skills in `<repo>/skills/`:

- **Frontmatter**: `name`, `description`, `argument-hint` (if it takes args),
  `allowed-tools` (only what the steps use). For user-invoked-only, add
  `disable-model-invocation: true`.
- **Body**: write a one-line intro. Then write a numbered, imperative procedure.
  End with a **Notes** section for edge cases.
  Prefer prose instructions to tool-specific template injection. They work across tools.
  Use `$ARGUMENTS` for inputs.

Write it to:
- **global** → `<repo>/skills/<name>/SKILL.md`
- **project** → `<project-root>/.claude/skills/<name>/SKILL.md`
  (find the root with `git rev-parse --show-toplevel`).

Show the draft to the user. Refine it before you continue.

## 4. Compile for the chosen tools

The generator (`node …/build.mjs`) and the installer (`bash …/install.sh`)
are **not** pre-approved. A blanket interpreter grant would undo the narrow
permissions everywhere else. Expect one permission prompt for each command. Say what
the command does before you run it.

- **global scope**: run `bash <repo>/install.sh`. It rebuilds every
  skill and links it into Claude and Codex. It also does this for Gemini when `AGENTIC_TOOLS` includes it.
  A second run changes nothing. Claude is live at once. Remind the user to restart Codex
  (and Gemini, if installed). If the user wants the skill on other machines,
  remind the user to commit and push the agentic repo.
- **project scope**: run
  `node <repo>/lib/build.mjs compile <project-root>/.claude/skills/<name> <project-root> --tools=<selected>`
  This writes `<project>/.gemini/commands/<name>.toml`. Codex has no
  project-level skills, so the command skips it. Suggest `global` scope. Or add `--codex-user` to copy
  the skill into `~/.codex/skills/`. Every repo sees that folder.

If you cannot find the generator, write the Gemini `.toml` by hand.
Write `description = "<desc>"`. Then write a `prompt = '''…'''` literal that holds the body with
`$ARGUMENTS` replaced by `{{args}}`.

## 5. Tracking (project scope)

- **commit** (default): leave the files tracked. List them so the user can commit.
- **local/gitignored**: add the new paths to `<project-root>/.git/info/exclude`.
  Example paths are `/.claude/skills/<name>/` and `/.gemini/commands/<name>.toml`.
  Never edit the tracked `.gitignore`.

## 6. Confirm

Report what you created, where it is, and how to invoke it (`/<name>`). Tell the user
that Gemini may need `/commands reload`. Global skills need a restart of the other tools.

## Notes
- A vague `description` is the main reason a skill never auto-triggers. Name
  the situation explicitly.
- Use least-privilege `allowed-tools`. Add only what the procedure calls.
- Keep the body the same for all tools. The generator handles the token differences of each tool.

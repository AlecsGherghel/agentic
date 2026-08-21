# Skills

Every skill is authored once as `skills/<name>/SKILL.md` and installed into
**Claude Code**, **Codex CLI**, and **Gemini CLI**. After `./install.sh`, invoke
any of them as `/<name>` — in any tool, in any repo.

Shared conventions all skills honor (from `context/AGENTS.md`): commits carry the
issue key when one applies; **no `Co-Authored-By` / "Generated with" trailers**;
and irreversible / outward-facing steps (editing code on review, pushing) are
confirmed with you first.

| Skill | Does | Invoke |
|-------|------|--------|
| [`/workon`](#workon) | Scope a ticket (or a plain feature description) into a plan + per-track handover docs | `/workon <ISSUE_KEY_OR_URL \| "description">` |
| [`/create-pr`](#create-pr) | Create a PR following the repo's conventions | `/create-pr [--reconfigure] [summary]` |
| [`/new-skill`](#new-skill) | Scaffold a new skill from a questionnaire | `/new-skill [name or description]` |
| [`/init-context`](#init-context) | Generate/refresh the repo's `AGENTS.md` | `/init-context [--refresh]` |
| [`/address-review`](#address-review) | Apply a PR's review comments | `/address-review [PR number/URL]` |

---

## workon
Scope a ticket — or a plain feature description when there's no ticket — into
a local implementation plan and per-track handover docs. Plans only, never
executes or launches work agents itself.

- **Ticket mode**: fetches it via `gh` (GitHub) or whichever Jira/Linear MCP
  tool is actually connected; asks which system it's from if ambiguous, or
  asks you to paste the ticket text if neither is connected.
- **Feature mode**: no ticket needed — pass a sentence or two describing what
  to build instead of a ticket reference. There's nothing to fetch, so
  clarifying questions go further (problem, expected behavior, acceptance
  criteria all confirmed explicitly), and the `.docs/` folder is keyed by a
  short slug derived from the description instead of a ticket key.
- Grounds scope in the real codebase, then asks clarifying questions —
  including which tracks (BE/FE/INFRA/QA) actually apply — before writing
  anything.
- Writes `.docs/<KEY>/IMPLEMENTATION_PLAN.md` plus one `HANDOVER_<TRACK>.md`
  per applicable track, each self-contained with status frontmatter (`status`,
  `depends_on`, `blocked_reason`) and an append-only status log, so a fresh
  agent session can pick up a single track independently.
- `.docs/` is kept out of git via `.git/info/exclude`, never the tracked
  `.gitignore`. Re-running on an existing `.docs/<KEY>/` confirms before
  overwriting in-progress/blocked work.
- **Single-writer-per-file**: whoever executes a track later only ever edits
  its own handover file.

## create-pr
Create a pull request that follows the conventions configured for the current repo.

- **Self-configuring** — first run in a repo asks setup questions (issue-key
  pattern, commit/PR format, co-author policy, base branch, draft/labels/reviewers,
  push, tool) and saves them to `<repo>/.agentic/create-pr.local.yml`, kept out of
  git via `.git/info/exclude` (no tracked files touched). Later runs read the saved
  config and skip the questions. `--reconfigure` re-runs setup.
- **Global defaults** — `~/.agentic/create-pr.defaults.yml`; new repos inherit the
  constants and usually only need their issue-key prefix + base branch.
- **Gate** — always previews and asks before pushing / opening the PR, regardless
  of the `push` setting.

## new-skill
Bootstrap a new skill so you don't hand-write `SKILL.md` files.

- Asks: name, description, what it does, **scope** (this project vs your global
  library), trigger style, target tools, tracking.
- Authors one canonical `SKILL.md`, then compiles it via `lib/build.mjs` (no
  duplicated translation logic).
- **Project scope** → `.claude/skills/<name>/` + `.gemini/commands/<name>.toml` in
  the repo. Codex has no project-level commands — use global scope (or
  `--codex-user`) for Codex coverage.
- **Global scope** → adds it to `skills/` here and re-runs `install.sh`.

## init-context
Analyze a repo and write/refresh its `AGENTS.md` so all three tools understand it.

- Detects the stack, package manager, and the *real* build/run/test/lint commands
  (from `package.json`, `Makefile`, CI, …) — verified against files, not guessed.
- Also mines `git log`, branch names, and any PR template/`CONTRIBUTING.md` for
  this repo's actual commit format, branch naming, and PR process — written into
  `AGENTS.md`'s Conventions section so every skill and agent picks them up, not
  just `create-pr`.
- Writes `AGENTS.md` (Codex reads it natively) plus one-line import shims in
  `CLAUDE.md` / `GEMINI.md` so Claude and Gemini pick it up too.
- `AGENTS.md` is normally committed; `--refresh` updates an existing one.
- **If a team-owned `AGENTS.md` already exists**, defaults to writing
  `AGENTS.local.md` instead (never edits the shared file unprompted) — always
  gitignored via `.git/info/exclude`. Claude/Gemini load it via an extra import
  line; Codex can't (it reads one context file per directory, never a
  same-directory companion), so Codex never sees local-only conventions.
- Refreshing an existing file shows an explicit added/changed/dropped diff
  before writing, not just a fresh draft — nothing is silently lost.

## address-review
Work through a PR's review comments methodically.

- Pulls review + inline comments via `gh` and triages them into a checklist.
- **Gate 1** — confirms the plan with you before editing any code.
- Applies the agreed changes, then commits per the repo's conventions (issue key,
  no co-author trailer).
- **Gate 2** — asks permission before pushing.

---

## Adding a skill
Run `/new-skill`, or by hand: drop `skills/<name>/SKILL.md`, run `bin/agentic build`
(then `./install.sh` to link it into Gemini/Codex). Match the style of the existing
skills; keep bodies tool-agnostic — the generator handles per-tool token differences.

---
name: workon
description: Plan a change without making it. Scope a ticket (GitHub issue, Jira, or Linear), an epic split into steps, or a free-text feature/task description, ask clarifying questions, and write a local implementation plan plus per-track handover docs (track names from flow.tracks or the codebase) for /flow or /implement to execute. Builds on an existing plan document such as PLAN.md instead of re-asking what it already decides. Use when the user runs "/workon <ticket>" or "/workon <description>", or asks only to plan, scope or write handovers for a ticket, epic, or feature. A request to make a change goes to /flow, which runs this skill when the task needs a plan.
argument-hint: "<ISSUE_KEY_OR_URL | \"feature description\">"
allowed-tools: Bash(gh issue view:*), Bash(gh repo view:*), Bash(git rev-parse:*), Bash(git status:*), Bash(git log:*), Bash(git branch:*), Read, Write, Edit, Grep, Glob, AskUserQuestion, ToolSearch, Agent
---

# workon

Scope a ticket or a free-text feature description, clarify what's actually
being asked, and produce a local implementation plan plus per-track handover
docs. This skill only plans: it never launches work itself; `/flow` does,
after this skill returns.

## 1. Identify the ticket or feature

`$ARGUMENTS` is either a ticket reference or a free-text feature/task
description — a ticket isn't required.

- **Ticket mode**: `$ARGUMENTS` matches a ticket shape — `#123`,
  `owner/repo#123`, a `github.com/.../issues/123` URL, a `PROJECT-123`-shaped
  key, or a jira/linear URL. A bare `PROJECT-123`-shaped key is ambiguous
  between Jira and Linear — resolve in step 2. `KEY` is the ticket's
  number/key as returned by its source.
- **Feature mode**: anything else non-empty — a sentence or two describing
  what to build, with no ticket behind it. There's nothing to fetch; skip
  straight to step 3 using the description as the seed. `KEY` is a short
  kebab-case slug you derive from the description (3-5 words, e.g.
  `dark-mode-toggle`) — propose it during step 4 and let the user override it
  before anything gets written.
- **Epic mode**: the ticket is an epic, the plan found in step 3 is split
  into numbered steps with their own ticket keys, or a free-text goal is too
  big for one PR. Planning covers every step; step 6 writes one folder per
  step.
- If no argument was given, ask: "Give me a ticket reference (GitHub/Jira/
  Linear), or describe the feature/task in a sentence or two."

## 2. Fetch the ticket (ticket mode only)

Skip this step entirely in feature mode — there's nothing to fetch.

- **GitHub**: `gh issue view <number> --json title,body,labels,comments,assignees,milestone,url [-R owner/repo]`.
  If no repo is given and the key isn't a full URL, infer the repo from the
  current directory with `gh repo view`.
- **Jira/Linear** (`PROJECT-123` key, or a jira/linear URL): use ToolSearch to
  check which MCP tools are actually connected whose name contains `jira` or
  `linear`.
  - If only one of the two is connected, use it.
  - If both are connected and the key format doesn't disambiguate (you don't
    recognize the project prefix), ask the user once which system it's from.
  - If neither is connected, say so plainly — do not guess or fabricate ticket
    content — and ask the user to paste the ticket's title, description, and
    acceptance criteria instead.
- Capture: title, full description, acceptance criteria, labels/components,
  linked/blocking issues, and any comments material to scope.

## 3. Ground the scope in the actual codebase

Before planning, do a quick read/grep pass over the areas the ticket or
feature touches (existing endpoints, components, infra configs, tests) so the
plan reflects what's really there, not just the ticket text or description. A
short pass is enough — don't do a full audit. It may run as the built-in
`Explore` agent with `model` set to `flow.models.scout` from
`.agentic/harness.yml` (default `haiku`).

Look for a plan that already exists: a file named in `$ARGUMENTS` or in the
conversation, or a `PLAN.md` / `.docs/**/PLAN*.md` that mentions the `KEY`.
If there is one, read it in full. What it decides — approach, steps, step to
ticket mapping, out of scope — is settled; carry it over rather than asking
again, and check its claims about the code in the same pass.

## 4. Clarify before writing anything

Identify what's ambiguous or missing: edge cases, non-functional requirements,
and — importantly — **which tracks actually apply**. Take the track names from
`flow.tracks` in `.agentic/harness.yml` when present, otherwise propose them
from the codebase's shape (e.g. BE, FE, INFRA, QA); not every ticket touches
every track. With an existing plan, ask only what it leaves open; in epic
mode, also confirm the step list and its ticket mapping when there is one.
Ask via AskUserQuestion. Do not create any files until this is resolved.

In **feature mode**, go further — there's no ticket to fall back on, so
explicitly confirm the problem being solved, expected behavior, and
acceptance criteria, and confirm the `KEY` slug proposed in step 1.

## 5. Exclude `.docs/` locally

Find the repo root with `git rev-parse --show-toplevel`. Skip this step
entirely when the repo already tracks `.docs/` — `git ls-files --error-unmatch
.docs` succeeds. It committed the folder on purpose, and an exclude entry there
leaves every new `<KEY>/` folder untracked and silently uncommitted, which is
worse than no rule at all. Otherwise check `<repo-root>/.git/info/exclude`; if
a `.docs/` entry isn't already present, append it. Never edit the tracked
`.gitignore` for this — the folder must stay untracked and invisible to the
team's shared ignore rules.

## 6. Write the plan and handover docs

If `<repo-root>/.docs/<KEY>/` already exists, treat this as a re-scope: read
what's there first — especially any `in_progress`/`blocked` status in the
existing handover files — and confirm with the user before overwriting
anything. Never clobber in-progress work silently.

Otherwise create `<repo-root>/.docs/<KEY>/` and write:

- **`IMPLEMENTATION_PLAN.md`** — a summary of what's being built (ticket
  summary and link in ticket mode; the agreed description in feature mode,
  stated plainly as having no ticket behind it), scope, the chosen approach, a
  task breakdown per applicable track, an explicit dependency graph between
  tracks (e.g. `FE depends on BE's API contract`), what's explicitly out of
  scope, and the resolved answers from step 4. When step 3 found an existing
  plan, link it at the top and summarise rather than copy it — it stays the
  source of the overall decisions.

- **`HANDOVER_<TRACK>.md`** (one per applicable track), each self-contained
  enough that a fresh agent with zero conversation context can execute from
  it alone. Start with frontmatter:
  ```yaml
  ---
  track: BE
  status: not_started   # not_started | in_progress | blocked | done
  depends_on: []         # other track names this one is blocked on
  blocked_reason: null
  files: []   # path globs this track alone edits
  complexity: low   # low | high; high runs on the stronger model
  updated_at: <ISO date>
  ---
  ```
  followed by: a scope recap with a link back to `IMPLEMENTATION_PLAN.md` (and
  the ticket, in ticket mode), a concrete task checklist for that track only,
  any interface/contract this track exposes or consumes (so a dependent track
  never needs to read another track's full context), that track's definition
  of done, and an empty `## Status Log` section for append-only dated updates.
  `files:` includes the test paths the track must write. Keep it a
  single-line list (`/flow` greps it); tracks whose `files:` overlap will run
  one after another. `complexity: high` when the track changes a schema or
  migration, auth or permissions, security-relevant input handling, a hook or
  guard that blocks actions, concurrency, or a performance-critical path, or
  spans more than ~150 lines or more than one module's public interface;
  everything else is `low`.

**Epic mode**: write one `<repo-root>/.docs/<STEP_KEY>/` per step, each with
its own plan and handovers as above. Steps that share a ticket share its folder,
with the plan listing them in order and the checklists keeping that order. A
step with no ticket of its own uses `<KEY>-step-<N>`, `KEY` being the epic
ticket's key or, for a free-text goal, its slug. Each step's
`IMPLEMENTATION_PLAN.md` opens with `Step <N> of <M>` of the epic, a link to
the epic plan, and a `Requires:` line naming the folders of earlier steps it
builds on (or `none`).

## 7. Hand off

Report which files were created and where. Tell the user how to resume each
track independently later, e.g.:

> Open a session in this repo and say: "pick up `.docs/<KEY>/HANDOVER_<TRACK>.md`."

In epic mode, list the step folders in order and say to finish one step's
tracks before starting the next.

## Notes

- **Single-writer-per-file**: whoever executes a track later edits only its own
  `HANDOVER_<TRACK>.md` — never another track's file. There is no shared
  mutable status file multiple agents write to; an aggregate view, if wanted,
  is produced by reading all the handover files, not by maintaining shared
  state.
- This skill never launches work itself; `/flow` does, after this skill
  returns.
- A vague ticket or feature description is not a license to invent scope —
  when in doubt, ask (step 4) rather than assume.
- Feature mode has no external ticket to reconcile against later. If one gets
  filed afterward, note its link at the top of `IMPLEMENTATION_PLAN.md` so a
  future re-scope has something to fetch.

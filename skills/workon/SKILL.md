---
name: workon
description: Plan a change without making it. Scope a ticket (GitHub issue, Jira, or Linear), an epic split into steps, or a free-text feature/task description, ask clarifying questions, and write a local implementation plan plus per-track handover docs (track names from flow.tracks or the codebase) for /flow or /implement to execute. Builds on an existing plan document such as PLAN.md instead of re-asking what it already decides. Use when the user runs "/workon <ticket>" or "/workon <description>", or asks only to plan, scope or write handovers for a ticket, epic, or feature. A request to make a change goes to /flow, which runs this skill when the task needs a plan.
argument-hint: "<ISSUE_KEY_OR_URL | \"feature description\">"
allowed-tools: Bash(gh issue view:*), Bash(gh repo view:*), Bash(git rev-parse:*), Bash(git status:*), Bash(git log:*), Bash(git branch:*), Read, Write, Edit, Grep, Glob, AskUserQuestion, ToolSearch, Agent
---

# workon

Scope a ticket or a free-text feature description. Find out what the user
actually asks for. Write a local implementation plan and a handover doc for
each track. This skill only plans. It never starts the work itself. `/flow`
starts it after this skill returns.

## 1. Identify the ticket or feature

`$ARGUMENTS` is a ticket reference or a free-text feature/task description.
A ticket is not necessary.

- **Ticket mode**: `$ARGUMENTS` matches a ticket shape. The shapes are `#123`,
  `owner/repo#123`, a `github.com/.../issues/123` URL, a `PROJECT-123`-shaped
  key, or a jira/linear URL.
  - A bare `PROJECT-123`-shaped key can be Jira or Linear. Resolve it in step 2.
  - `KEY` is the ticket's number/key as its source returns it.
- **Feature mode**: any other text that is not empty. It is a sentence or two
  about what to build, with no ticket behind it.
  - There is nothing to fetch. Go straight to step 3, and use the description
    as the seed.
  - `KEY` is a short kebab-case slug that you make from the description (3-5
    words, e.g. `dark-mode-toggle`).
  - Propose the `KEY` in step 4. Let the user override it before you write
    anything.
- **Epic mode**: one of these is true:
  - The ticket is an epic.
  - The plan from step 3 has numbered steps with their own ticket keys.
  - A free-text goal is too big for one PR.

  The plan covers every step. Step 6 writes one folder for each step.
- If the user gave no argument, ask: "Give me a ticket reference (GitHub/Jira/
  Linear), or describe the feature/task in a sentence or two."

## 2. Fetch the ticket (ticket mode only)

Skip this step in feature mode. There is nothing to fetch.

- **GitHub**: `gh issue view <number> --json title,body,labels,comments,assignees,milestone,url [-R owner/repo]`.
  If the key has no repo and is not a full URL, get the repo from the current
  directory with `gh repo view`.
- **Jira/Linear** (`PROJECT-123` key, or a jira/linear URL): use ToolSearch to
  find the MCP tools that are actually connected. Look for a name that
  contains `jira` or `linear`.
  - If only one of the two is connected, use it.
  - Both can be connected while the key format does not tell them apart. For
    example, you do not know the project prefix. Then ask the user once which
    system the ticket comes from.
  - If neither is connected, say so plainly. Do not guess or make up ticket
    content. Ask the user to paste the ticket's title, description, and
    acceptance criteria.
- Capture these items:
  - the title and the full description
  - the acceptance criteria
  - the labels/components
  - the linked/blocking issues
  - the comments that matter to the scope

## 3. Ground the scope in the actual codebase

Before you plan, do a quick read/grep pass over the areas that the ticket or
feature touches. Look at endpoints, components, infra configs and tests. The
plan must show what is really there, not only the ticket text or description.
A short pass is enough. Do not do a full audit.

The pass can run as the built-in `Explore` agent when the search is wide. Use
`flow.models.scout` from `.agentic/harness.yml` when it is set. A cheap model
fits a map of the code.

Look for a plan that already exists. It can be a file that `$ARGUMENTS` or the
conversation names. It can also be a `PLAN.md` / `.docs/**/PLAN*.md` that
mentions the `KEY`. If there is one, read it in full. Its decisions are
settled: the approach, the steps, the step to ticket map and the out of scope
items. Carry them over, and do not ask again.

Check the claims of that plan about the code in the same pass.

## 4. Clarify before writing anything

Find what is not clear or what is missing. Look at edge cases and
non-functional needs. Most important, find **which tracks actually apply**.

- Take the track names from `flow.tracks` in `.agentic/harness.yml` when it
  exists.
- Otherwise, make one track for each part that one writer can do with its own
  context: its files, its contracts and its tests. Name it for that part. A
  layer name is not a reason for a track. One track is correct when the parts
  share their context.
- With a plan that exists, ask only what it leaves open.
- In epic mode, also confirm the step list. Confirm its ticket map when there
  is one.

Ask with AskUserQuestion. Do not make any files until the user answers.

In **feature mode**, ask more. There is no ticket to fall back on. Explicitly
confirm the problem to solve, the behavior that the user expects, and the
acceptance criteria. Confirm the `KEY` slug from step 1.

## 5. Exclude `.docs/` locally

Find the repo root with `git rev-parse --show-toplevel`.

Skip this step when the repo already tracks `.docs/`. The test is that `git ls-files --error-unmatch
.docs` succeeds. The repo committed the folder on purpose. An exclude entry
there makes each new `<KEY>/` folder untracked, and nobody sees that it is
not committed. That result is worse than no rule.

Otherwise, check `<repo-root>/.git/info/exclude`. If it has no `.docs/` entry,
append one. Never edit the tracked `.gitignore` for this. The folder must stay
untracked and out of the team's shared ignore rules.

## 6. Write the plan and handover docs

If `<repo-root>/.docs/<KEY>/` already exists, this is a re-scope. First read
what is there. Look especially for an `in_progress`/`blocked` status in the
handover files. Confirm with the user before you overwrite anything. Never
overwrite in-progress work silently.

Otherwise, make `<repo-root>/.docs/<KEY>/` and write these files:

- **`IMPLEMENTATION_PLAN.md`** has these parts:
  - A summary of what to build. In ticket mode, give the ticket summary and
    link.
  - In feature mode, give the agreed description. Say plainly that no ticket
    is behind it.
  - The scope and the approach that you chose.
  - A task list for each track that applies.
  - An explicit dependency graph between tracks (e.g. `FE depends on BE's API contract`).
  - What is explicitly out of scope.
  - The answers from step 4.

  When step 3 found a plan, link it at the top. Summarise it, and do not copy
  it. It stays the source of the overall decisions.

- **`HANDOVER_<TRACK>.md`**: write one for each track that applies. A new
  agent with no conversation context must be able to execute from it alone.
  Start with frontmatter:
  ```yaml
  ---
  track: BE
  status: not_started   # not_started | in_progress | blocked | done
  depends_on: []         # other track names this one is blocked on
  blocked_reason: null
  files: []   # path globs this track alone edits
  complexity: low   # low | high; high tells /flow to use a stronger model
  complexity_reason: null   # one line; required when complexity is high
  updated_at: <ISO date>
  ---
  ```
  After the frontmatter, write these parts:
  - A scope recap with a link back to `IMPLEMENTATION_PLAN.md`. In ticket
    mode, also link the ticket.
  - A concrete task checklist for that track only.
  - Each interface/contract that this track exposes or consumes. Then a
    dependent track never needs the full context of another track.
  - The definition of done for that track.
  - An empty `## Status Log` section for dated updates. Updates only append.

  Rules for the frontmatter:
  - `files:` includes the test paths that the track must write.
  - Keep `files:` a single-line list, because `/flow` greps it.
  - Two writers never own the same file. Tracks with `files:` that overlap run
    one after another.
  - Set `complexity: high` when the track changes one of these: a schema or
    migration, auth or permissions, or input that affects security.
  - Also set it for a hook or guard that blocks actions, concurrency, or a
    path where performance is critical.
  - For `high`, write `complexity_reason:` with one line that names the risk.
  - Set all other tracks to `low`.

**Epic mode**: write one `<repo-root>/.docs/<STEP_KEY>/` for each step. Each
folder has its own plan and handovers, as above.
- Steps that share a ticket share its folder. The plan lists them in order,
  and the checklists keep that order.
- A step with no ticket uses `<KEY>-step-<N>`. `KEY` is the key of the epic
  ticket, or the slug of a free-text goal.
- Each step's `IMPLEMENTATION_PLAN.md` starts with `Step <N> of <M>` of the
  epic and a link to the epic plan.
- It also has a `Requires:` line. The line names the folders of earlier steps
  that the step builds on, or `none`.

## 7. Hand off

Report which files you made and where. Tell the user how to resume each track
independently later. For example:

> Open a session in this repo and say: "pick up `.docs/<KEY>/HANDOVER_<TRACK>.md`."

In epic mode, list the step folders in order. Tell the user to finish the
tracks of one step before the next step starts.

## Notes

- **Single-writer-per-file**: the agent that executes a track later edits only
  its own `HANDOVER_<TRACK>.md`. It never edits the file of another track.
- No shared status file exists that many agents write to. For a total view,
  read all the handover files. Do not keep a shared state.
- This skill never starts the work itself. `/flow` starts it after this skill
  returns.
- A vague ticket or feature description does not let you invent scope. When
  you are not sure, ask (step 4). Do not assume.
- Feature mode has no external ticket to compare against later. If somebody
  files one later, put its link at the top of `IMPLEMENTATION_PLAN.md`. Then a
  future re-scope has something to fetch.

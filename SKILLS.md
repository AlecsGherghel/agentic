# Skills

Every skill is authored once as `skills/<name>/SKILL.md` and installed into
**Claude Code**, **Codex CLI**, and **Gemini CLI**. After `./install.sh`, invoke
any of them as `/<name>` — in any tool, in any repo.

Every skill follows the shared conventions in `context/AGENTS.md`, and the
hooks in the README's [Guardrails](README.md#guardrails) hold underneath them.
Skills grant named `gh`/`git` sub-commands only, never a blanket `git` or `gh`.
Some are writes: `commit`, `create-pr` and `watch` stage and commit,
`sync-branch` rebases, `flow` switches branches and stages, `watch`
calls `gh api`. Nothing grants a push. The build enforces both.

| Skill | Does | Invoke |
|-------|------|--------|
| [`/flow`](#flow) | Drive a change from brief to PR proposal through the other skills | `/flow [ticket \| "description"]` |
| [`/workon`](#workon) | Scope a ticket (or a plain feature description) into a plan + per-track handover docs | `/workon <ISSUE_KEY_OR_URL \| "description">` |
| [`/create-pr`](#create-pr) | Create a PR following the repo's conventions | `/create-pr [--reconfigure] [summary]` |
| [`/init-context`](#init-context) | Write the repo's local agent context and commands into `.agentic/` | `/init-context [--refresh] [--share]` |
| [`/harness`](#harness) | Show and change how much each project asks before a push, and what stops a commit | `/harness` |
| [`/watch`](#watch) | Watch open PRs, fix red CI, triage review comments | `/watch [all \| PR number/URL]` |
| [`/handoff`](#handoff) | Write a handoff note so the next session resumes here | `/handoff` |
| [`/kb-tend`](#kb-tend) | Merge the kb inbox, check facts, expire stale ones, print a digest | `/kb-tend` |
| [`/check`](#check) | Run the project's checks, fix what fails, report honestly | `/check` |
| [`/test`](#test) | Add tests covering the current diff | `/test` |
| [`/implement`](#implement) | Execute one track of a `/workon` plan | `/implement [track]` |
| [`/review`](#review) | Read-only review of a PR or branch, or an audit of a path | `/review [PR\|repo\|path]` |
| [`/commit`](#commit) | One clean commit per the repo's conventions | `/commit [--wip] [summary]` |
| [`/sync-branch`](#sync-branch) | Rebase onto the default branch | `/sync-branch` |

---

## flow
The entry point for any request that changes a repo, from a one-line fix to a
goal that needs several PRs. It composes the other skills by name and asks
twice: once at the front, once at the end. The agent starts it on its own for
a plain "fix X" request.

- **Tiers**, chosen in the brief: **quick** (one concern, no design choice,
  under about 5 files and 150 lines, no new dependency; no plan docs),
  **standard** (one PR; `/workon` plans it; the driver does a track itself or
  gives it to an `implementer` subagent, in parallel when the tracks are
  independent; tracks sharing `files:` run in turn; the driver does a blocked
  part itself or re-spawns the track once on a stronger model), **steps**
  (more than one PR's worth; `/workon` epic mode writes one folder per step,
  one PR per step, steps run one at a time).
- **Front gate**: a brief with tier, plan, tracks and their models, the stages
  that will run and the ones skipped with why (no remote, no `gh`/`glab`, no CI
  config, work on the default branch), and a `Sized:` line with the
  file and line counts or why it was skipped. One yes covers the commits.
- **Middle**: no questions. One short line when a part of the work ends.
  A question a skill would ask takes the plan's default or becomes an open
  item. `/flow` runs `/check`, `/review` and `/commit` itself after the tracks
  return. The review runs on the `reviewer` on every tier (in Codex, `/review`
  follows its method itself) and records its findings in
  `.docs/<KEY>/REVIEW.md`; Blocking and should-fix ones go back to the code's
  owner as a fix round, and the fix is checked and reviewed again, two rounds
  at most. The `sync` stage runs `/sync-branch` only when the branch is behind
  its base; a conflict stops the stage and becomes an open item. In Claude,
  `guard-ask` refuses questions mid-run and `guard-git` refuses a commit
  before the hook logged a check run (`/check` or the repo's check command)
  and a review (`/review` or a spawned reviewer), or while `REVIEW.md` holds
  an open Blocking finding; `on-stop` blocks an unknown stage or a Log out of
  order.
- **End gate**: writes `.docs/<KEY>/REPORT.md` (changes, checks, review,
  growth, an `Agents:` line, open items) and proposes the exact outbound
  action: the commits, PR title and body, or a push of the default branch, or
  a merge. It acts only on yes; `guard-outbound` still prompts at the push.
  Then `/handoff`.
- **State**: `.docs/<KEY>/TASK.md` holds key, tier, stage, branch and PR plus a
  Log. A steps goal has its own `TASK.md` with a `## Steps` table; each step's
  `TASK.md` names it in `parent:`. The `session-context`, `skill-run`,
  `on-stop`, `guard-ask` and `guard-git` hooks read them: all but
  `session-context` use the one whose `branch:` matches, `session-context`
  lists every open one, and `skill-run` writes the Log: stage changes, skill
  runs, Agent spawns and passed check runs. The model adds only `implement —`
  lines and notes.
- **Config**: an optional `flow:` key in `.agentic/harness.yml` sets
  `tracks` (optional names; without it a track is a part with its own
  context), `models` (optional, by role; without it the driver selects each
  model from `haiku`, `sonnet`, `opus` and `fable`) and the ordered `stages` (implement, check, review, commit, sync,
  pr, ci, comments, merge). A `{ skill: <name> }` entry runs that skill at its
  position. Without the key the defaults apply and the brief says so.
- **Re-entry**: `/flow` with no argument, or `/loop 10m /flow`, reads CI and
  review state for the branch's PR and offers the stages after `pr`: `/watch` for red CI
  and review comments, any configured skill, a merge.

## workon
Scope a ticket — or a plain feature description when there's no ticket — into
a local implementation plan and per-track handover docs. Plans only, never
launches work itself; `/flow` does, after this skill returns.

- **Ticket mode**: fetches it via `gh` (GitHub) or whichever Jira/Linear MCP
  tool is actually connected; asks which system it's from if ambiguous, or
  asks you to paste the ticket text if neither is connected.
- **Feature mode**: no ticket needed — pass a sentence or two describing what
  to build instead of a ticket reference. There's nothing to fetch, so
  clarifying questions go further (problem, expected behavior, acceptance
  criteria all confirmed explicitly), and the `.docs/` folder is keyed by a
  short slug derived from the description instead of a ticket key.
- **Existing plan**: if a plan already covers the ticket (a file you name, or a
  `PLAN.md` mentioning the key), it is read first and its decisions are not
  asked again; the new plan links back to it.
- **Epic mode**: for an epic, or a plan split into numbered steps with their
  own tickets, writes one `.docs/<STEP_KEY>/` per step ticket, each linked to
  the epic plan and naming the earlier steps it requires. `/implement` checks
  those are done first. A free-text goal too big for one PR gets the same
  split, with step keys `<slug>-step-<N>`.
- The agent may start it itself, e.g. to turn a plan you just agreed into
  handovers.
- Grounds scope in the real codebase, then asks clarifying questions —
  including which tracks apply — before writing anything. Track names come
  from `flow.tracks` in `harness.yml`, else from the codebase's shape
  (BE/FE/INFRA/QA is only the example).
- Writes `.docs/<KEY>/IMPLEMENTATION_PLAN.md` plus one `HANDOVER_<TRACK>.md`
  per applicable track, each self-contained with status frontmatter (`status`,
  `depends_on`, `blocked_reason`, `files:` globs the track alone edits,
  including its tests, and `complexity: low | high`) and an append-only status log, so a fresh
  agent session can pick up a single track independently.
- `.docs/` is kept out of git via `.git/info/exclude`, never the tracked
  `.gitignore`. Re-running on an existing `.docs/<KEY>/` confirms before
  overwriting in-progress/blocked work.
- **Single-writer-per-file**: whoever executes a track later only ever edits
  its own handover file.

## create-pr
Create a pull request that follows the conventions configured for the current repo.

- **Self-configuring** — first run in a repo asks setup questions (issue-key
  pattern, commit/PR format, base branch, draft/labels/reviewers,
  push, tool) and saves them to `<repo>/.agentic/create-pr.local.yml`, kept out of
  git via `.git/info/exclude` (no tracked files touched). Later runs read the saved
  config and skip the questions. `--reconfigure` re-runs setup.
- **Global defaults** — `~/.agentic/create-pr.defaults.yml`; new repos inherit the
  constants and usually only need their issue-key prefix + base branch.
- **Gate** — always previews and asks before pushing / opening the PR, regardless
  of the `push` setting. Under `/flow`, the end-gate report is that preview and
  its yes the approval; after opening, the PR number goes into `TASK.md`.

## harness
Show and change the gate and evidence settings of the registered projects.

- Runs `agentic config` and shows its table: the level, the modes and the check commands of each project.
- Asks which project to change, and offers the four levels in plain words.
- Writes the change with `agentic config <project> level=<n>`.
- Ends with the `agentic trust <path>` command. It never runs that command: your run is the approval.

## init-context
Write the repo's agent context into `.agentic/`, without adding a tracked file.

- Writes exactly three local-only paths: `.agentic/context.md` (a sourced
  description of the project), `.agentic/harness.yml` (the check, test and
  format commands, protected paths, disabled hooks, a commented `flow:` block)
  and a one-line `CLAUDE.local.md` shim. All three are hidden through `.git/info/exclude`.
- A command is recorded only if it was confirmed to exist; anything unconfirmed
  is dropped or marked `# unverified`.
- Mines `git log`, `CONTRIBUTING.md` and PR templates for the repo's commit
  format and PR process, recorded in the Conventions section.
- Records `sources:` hashes; the session-start hook flags the config as stale
  when one of those files changes.
- `--refresh` shows an added/changed/dropped diff before writing. `--share`
  writes a tracked `AGENTS.md` instead, only on explicit request.

## watch
Show the open PRs of this repo, or of every registered project with `all`.
Each row has the CI state, the review state and a link.

- **Loop**: in Claude it calls `ScheduleWakeup` until a state changes. Then it
  prints one digest line for each change. Other tools do one pass.
- **Red CI**: it reads the failed job logs and reproduces the failure with the
  project's own command. Then it fixes the cause and runs `/check`. When it
  cannot reproduce, it names the environment difference.
- **Review comments**: it sorts them into a plan and edits only after your yes.
  Then it runs `/check` and commits. It posts to the PR only when you ask.
- **Push**: it proposes the push and waits for a yes. Under `/flow` it stops
  after the commit, and `/flow` proposes the push.

## handoff
Close a session by writing down what the next one needs.

- Writes `<repo>/.docs/SESSION.md` — goal, what changed, which checks actually
  ran, next steps, blockers — and a dated copy under `.docs/sessions/`.
  `SESSION.md` is the current state and gets overwritten; the dated copies are
  the history.
- `.docs/` is kept out of git via `.git/info/exclude`. The skill writes nowhere
  else.
- The `session-context` hook feeds that note back in at the start of the next
  session, in any tool on this machine. It does **not** travel with a clone.
- When `.agentic/kb/` exists, it also appends the session's durable facts to
  `.agentic/kb/inbox.md`, one line each, with a source. `/kb-tend` merges them.
- The `on-stop` hook asks for a handoff once per session when files changed.
  Writing the note satisfies it, and so does saying you are skipping it.

## kb-tend
Tends `.agentic/kb/` in the current session. It never starts a headless or
paid run.

- Removes keys, tokens, passwords, emails and patient identifiers before it
  writes, and counts what it removed.
- Merges `inbox.md` into the topic files and removes duplicates.
- Checks each fact with a `file:line` or commit source against the code. It
  expires a fact older than 90 days that it cannot check again.
- Never deletes a fact that conflicts with the user's words. It keeps both and
  shows the conflict.
- Writes the date to `.agentic/kb/.tended`. The `session-context` hook offers a
  tend again after 7 days, or when an untended kb has inbox facts.
- Ends with a digest: what it learned, what it changed, and 1 to 3 decisions.

`agentic lessons` is the cross-project half. It uses no LLM and prints
proposals only: lessons from feedback memories and `kb/lessons.md` that two or
more registered projects share, and `REVIEW.md` findings that repeat three or
more times. Matches are approximate.

## check
Run the project's own commands from `.agentic/harness.yml` — quick first, then
full — fix failures for at most three rounds, and report with real output.
Never weakens a test to make it pass. "Unverified" is a valid answer when
nothing could run. Ends with a growth line from `bin/agentic growth`, or
`agentic growth` when it is on PATH, such as
`Growth: code +A −R, tests +T −U, in N files (K new); budget W/B`, W being code
plus half the test lines; with neither command it falls back to a plain line
count. Warns past `budget.lines` when the repo sets one.

## test
Reads two or three nearby test files first, then writes tests that match the
project's conventions, and runs only what it wrote.

## implement
The other half of `/workon`. Reads one `HANDOVER_<TRACK>.md`, does the work,
runs `/check`, `/test` where needed and the `reviewer` subagent, appends to the
status log, and sets the track's status. Edits only its own track's file.
**Flow mode**, used by the `implementer` agent under `/flow`: edits and writes
tests only inside the handover's `files:`, runs `test.one`, `check.quick` and
`check.full` on its own work, runs no review (`/flow` checks and reviews
after it), and sets `blocked` with a `blocked_reason` instead of asking.

## review
Read-only on code. Grounds first: the project's invariants from
`.agentic/context.md` and the harness `review:` path, then intent,
correctness, style against the neighbours, practice against the language
sheets in `skills/review/references/`, tests and lean. Every finding carries a
`file:line` and a concrete case. The method lives once, in the `reviewer`
agent; the skill routes to it, and a wide diff (over 8 files or 400 lines)
gets a scout and one reviewer per area. Under `/flow` it writes the numbered
findings to `.docs/<KEY>/REVIEW.md`, and a re-review marks each one resolved
or open. `/create-pr` runs it before the push gate. `/review repo` or
`/review <path>` audits existing code instead: maps it first, ranks, at most
20 findings.

## commit
Derives the issue key from the branch or config, never invents one, refuses to
commit on red checks unless `--wip`, and writes no attribution trailers. The message is one line of at most 72 characters, no body. Does
not push.

## sync-branch
Fetch, rebase onto the default branch, resolve each conflict with your
confirmation, then run `/check`. Refuses to run on the default branch, never
pushes, never force-pushes.

---

## Adding a skill
Drop `skills/<name>/SKILL.md`, run `bin/agentic build`
(then `./install.sh` to link it into Gemini/Codex). Match the style of the existing
skills; keep bodies tool-agnostic — the generator handles per-tool token differences.

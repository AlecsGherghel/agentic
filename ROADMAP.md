# Roadmap — from skill installer to developer harness

**Status:** Phases 0 to 3 landed 2026-09-24/25; Phase 4 is ongoing by design;
Phase 5 (lean code) started 2026-10-09; Phase 6 (maturity) started 2026-10-22.
Blocked: Codex hook wiring and the plugin spike. `bin/agentic test` is the
acceptance suite; `bin/agentic doctor` verifies an install.

This repo started as "write a skill once, install it everywhere". It is now a
**harness**: it enforces conventions deterministically, verifies work before
it is called done, keeps context between sessions, and reviews changes before
a human sees them, across five or six parallel projects. Each open phase's
*Done when* is its acceptance test.

---

## Principles

1. **Deterministic beats prompted.** Anything a hook or setting can enforce
   is a hook or setting, not a sentence in `AGENTS.md`.
2. **Outbound writes are always confirmed.** GitHub comments, reviews,
   merges, issue writes, pushes, Slack, email: the agent asks, in every
   mode, every time.
3. **Harness files are never tracked.** Everything the harness writes goes
   under `.agentic/` or `.docs/`, plus the `CLAUDE.local.md` shim, all
   excluded via `.git/info/exclude`. No tracked file is created or edited;
   the tracked `.gitignore` is never touched.
4. **Verify before done.** No change is reported complete until the
   project's own checks have run. Failures are reported with their output.
5. **Context is a file, not a memory.** Session state lives in
   `.docs/SESSION.md`, so any tool or session on this machine can resume it.
   That folder is excluded from git and never travels with a clone;
   cross-machine continuity would need an explicit sync and is not in this
   plan.
6. **One source, every tool.** `SKILL.md` stays canonical. Claude and Codex
   read it natively; Gemini is generated only when enabled.
7. **Every layer has a doctor** and is covered by `bin/agentic test`.
8. **No worktrees.** Nothing creates or suggests them.
9. **Update, never overwrite.** Inside a project the harness refreshes only
   what it created. Anything you wrote, or wrote into a file we share, is
   preserved: new keys are added, existing values are left alone, and a
   hand-edited managed file is reported rather than replaced.

## Guarantees

- **Install stays `git clone && ./install.sh`.** New env vars default to
  today's behavior. `uninstall` removes only what we installed.
- **Updating a project never removes its own config.** Project skills, MCP
  files, permission allowlists, `create-pr` answers, `.docs/` and every
  tracked file survive an update untouched. Uninstall is equally narrow.
- **Every skill stays a standalone `/command`**, usable alone, in any order,
  in any repo. The loop is a composition; state lives in
  `.docs/<KEY>/TASK.md`.
- **Skills degrade gracefully.** No `harness.yml` in a repo means today's
  behavior; verification features activate only when it exists.
- **Hooks are selectable** per config dir via `AGENTIC_HOOKS` and per repo
  via `hooks.disable` in `harness.yml`, except the two guards: a repo's own
  files cannot switch those off, since anyone can commit `harness.yml` and
  the agent can write it. Safety hooks are on by default because they only
  block destructive or outbound actions.
- **Cost is small but real.** Hooks add tens of milliseconds per tool call
  and can false-positive. Every block carries a reason and a way around it.

## The loop

```
/flow drives: /workon → /implement ×N → /check → /review → /commit → /sync-branch → /create-pr …
/workon → /implement → /check → /review → /create-pr → CI → /fix-ci · /address-review → merge
              /sync-branch keeps the branch current        /handoff closes every session

hooks underneath every step:
  guard-outbound · guard-git · protect-files · format-on-edit · watch-deps · session-context · skill-run · on-stop
```

---

## Done

The full step lists for these phases, with their acceptance results and
deviations, are in `git show 3defd2c:ROADMAP.md`.

- **0 Foundation and the outbound guard** (2026-09-24). The settings merge,
  multi-config-dir install, `guard-outbound`, narrowed tool grants with a
  lint that fails blanket ones, and the smoke suite.
- **1 Guardrails and session continuity** (2026-09-24). `guard-git`,
  `protect-files`, `format-on-edit`, `session-context`, `on-stop` and
  `/handoff`.
- **2 Verified context and the verification loop** (2026-09-25).
  `/init-context` writes only `.agentic/` and the shim, with verified commands
  and staleness hashes; `/check`, `/test`, `/implement`, `/sync-branch`,
  `/commit`.
- **2b Projects** (2026-09-25). `agentic init|update|projects|unmanage` and
  `doctor --projects`. The registry is JSON, not YAML: a zero-dependency repo
  has no YAML parser. Code never rewrites merged files; `/init-context
  --refresh` does.
- **3 Review and the PR lifecycle** (2026-09-25). `/review`, `/fix-ci`, the
  `reviewer` agent, and `/create-pr`'s check-and-review pre-flight.

---

## Phase 4 — Package, measure, prune (ongoing)

Status 2026-09-25: `/journal` shipped. The rest stays open on purpose —
the plugin spike would change how every skill is invoked and needs verification
against Rover's own `create-pr` plugin before it is safe; `claude plugin eval`
is early-access and not enabled for this account; `/skill-doctor` is a monthly
habit rather than code; Codex hook parity is blocked with 1.8.

- [ ] **Plugin packaging spike.** `.claude-plugin/plugin.json` and
      `hooks/hooks.json` so the repo installs as a local plugin per config
      dir. Verify first: how plugin skills are invoked, whether Rover's
      `create-pr` plugin collides, that a local marketplace path works.
      Switch only if all three check out; Codex keeps symlinks.
- [ ] **`/skill-doctor` monthly.** Retire skills unused for 60 days. Decide
      for `exit-scan` and `report-issue`: fold in as generic, or stay local.
- [ ] **Evals.** `evals/<skill>/` cases for the gated skills, run with
      `claude plugin eval` once it is enabled for this account.
- [x] **`/journal`.** Append a dated entry to `HISTORY.md` — decisions and
      reasons, what was verified, what deviated, what is open.
- [ ] **Codex parity.** Permission rules generated from the same sources;
      document that `agents/` has no Codex equivalent.
- [ ] **Codex hooks** (was 1.8). **Blocked 2026-09-24: the config format is
      not discoverable** — no `codex hooks` subcommand, nothing in the bundled
      docs. The scripts are tool-agnostic, so this is wiring only. Until then
      `context/AGENTS.md` is Codex's only guard, which is why its outbound and
      trailer prose stays even though Claude enforces both with hooks.
- [~] **Skill-scoped write limits** (was 1.2b). A skill's frontmatter `hooks`
      field is honoured; nothing needs one yet, so each skill limits its own
      write paths in its steps.
- [ ] **Backlog skills**, until a real need shows: `/changelog`, `/standup`
      (free from the sessions index), `/triage`, `/oncall` (generalized from
      Tapingo).

---

## Phase 5 — Lean code

*Goal: agents write only what the task needs, review catches code that
should not exist, and growth is measured rather than guessed.*

Adapted from [ponytail](https://github.com/dietrichgebert/ponytail) (MIT):
its decision ladder, lean review category and `shortcut:` marker, ported as
ideas rather than installed as a plugin. Ponytail was prompt-only when 5.1 to
5.3 were written and has since grown deterministic signals of its own, which
5.7 ports as ideas. Its benchmark is the reason to trust the direction: about
half the code with more tests on risky logic, not fewer. That is why the
never-cut list is part of the rule.

**Steps**

- [x] **5.1 Conventions.** `context/AGENTS.md` gains the decision ladder
      (needed at all → already in the codebase → standard library or
      platform → installed dependency → one clear line → minimum code), the
      never-cut list (trust-boundary validation, data-loss handling,
      security, accessibility), the `shortcut: <limit>, <when to upgrade>`
      marker, and a report line naming what was skipped or not checked.
      `/implement` points at the ladder and fixes bugs at the shared root
      after grepping callers. Keep the addition small: it loads in every
      session in every tool.
- [x] **5.2 Lean review.** `/review` and `agents/reviewer.md` gain a Lean
      bucket (delete, reuse, stdlib, yagni, merge, split by job — never by
      line count), the rule that "unused" needs a whole-tree grep and every
      finding a concrete case, a caller check outside the diff when a
      signature or return value changes, and `Lean: -N lines possible` in
      the verdict. `shortcut:`-marked code is a decision, not a finding.
      `/review repo` or `/review <path>` audits instead of a new skill: map
      entry points and flows first, rank, at most 20 findings.
- [x] **5.3 Deterministic signals.**
      - `hooks/watch-deps.sh` (PostToolUse on Edit/Write): when a dependency
        manifest gains an entry against `HEAD`, ask the agent to justify it
        against the ladder. Never blocks; once per dependency per session.
      - `/check` reports growth since the session baseline: lines added and
        removed, new files, new dependencies. Optional `budget.lines` in
        `harness.yml` turns overruns into a warning.
      - `bin/agentic debt [path]`: list `shortcut:` markers, tagging any
        with no upgrade trigger.
      - Smoke checks for all three.
- [x] **5.4 Subagent reach.** Confirm a spawned subagent sees
      `context/AGENTS.md` through the `CLAUDE.md` import. Add a
      `SubagentStart` hook only if it does not. *Confirmed 2026-10-09, no
      hook needed:* built-in and custom subagents both carry the import. They
      get the copy the parent session loaded at startup, so an edit to the
      conventions reaches new sessions, not running ones.
- [x] **5.5 Measure.** *Run 2026-10-09:* 6 small tasks × 3 runs, Opus 5.5
      headless, Bash off, user config off; the only difference between arms
      was the Lean code section. Both arms passed 18/18 hidden checks, so
      validation was not cut. With the section: production code −11% (smaller
      on 3 of 6 tasks, larger on none), tests written 15/18 vs 0/18, four
      `shortcut:` markers, and +10% cost, +19% time, +29% output tokens —
      mostly the tests. One possible over-cut: retry lost its backoff delay.
      Small fixtures leave little room to bloat; rerun on a real repo before
      reading more into the size number.
- [x] **5.6 Dogfood.** Run the 5.2 audit on this repo and prune what it
      finds, alongside the `/skill-doctor` pass. *Done 2026-10-09:* the audit found
      guard bypasses, a settings wipe and doc drift as well as bloat; all
      fixed. The code fixes carry 61 smoke checks that fail on the old code;
      the skill and doc fixes are prompt text and untested. Net −67 lines
      across 32 files, the roadmap itself −372.
- [x] **5.7 Deterministic lean signals.** *Done 2026-10-22:*
      - `on-stop` checks new and removed definitions from the diff; generic
        names and methods are never flagged.
      - `session-context` injects a capped codebase map of existing
        definitions in repos with `.agentic/`.
      - `on-stop` blocks once per name when a removed definition still has
        callers.
      - Growth is sized as code in full plus tests at half, by
        `hooks/_growth.py`, shared by `on-stop`, `/check` and
        `bin/agentic growth`.
      - Any edit resets `on-stop`'s once-per-session quick check.
      - `lib/build.mjs` lints that the never-cut phrases stay in
        `context/AGENTS.md`.
      - `bench/metrics.py` records gzip bytes of added code and a per-task
        `needs_test` flag; `bench/analyze.py` prints the tested-where-needed
        rate. Its test-path rule changed with the shared one, so the 5.5
        test split is not directly comparable with later runs.

**Files:** `context/AGENTS.md`, `skills/{implement,review,check}/SKILL.md`,
`agents/reviewer.md`, `hooks/{watch-deps.sh,_deps.py}` (new),
`hooks/{_defs.py,_growth.py}` (new), `lib/debt.mjs` (new),
`lib/{settings,build}.mjs`, `bin/agentic`, `bench/{metrics,analyze}.py`,
`tests/smoke.sh`.

**Done when** a review of a deliberately bloated diff reports its lean
findings with a concrete case each; adding a dependency in a session
produces one justification prompt; `/check` prints the growth line; and
`bin/agentic debt` lists a planted marker with and without a trigger.

---

## Phase 6 — Maturity

*Goal: the graph is built; this phase makes it robust: failure edges,
routing in hooks, subagent policy, bloat gates and evidence.*

- [x] **6.1 Eval mode.** *Done 2026-10-22:* `bench/flow/` runs `/flow` headless
  on the demo-shop fixture, two arms, three tasks with hidden checks.
- [ ] 6.2 Failure edges: ended-red stage, retry budget, resume from the tree.
  (retry budget delivered via skill-run: 3 failing checks, ended-red Log line)
- [ ] 6.3 Routing in hooks: Stop router, order gates on Skill/Agent, `files:`
  ownership gate, HANDOVER and REPORT shape checks.
- [ ] 6.4 Subagent policy: criteria for high, one escalation re-spawn,
  parallel cap, scout error from Sized vs numstat. (high criteria and one
  escalation delivered; parallel cap unchanged)
- [ ] 6.5 Bloat gates: Sized as the commit-gate budget, reviewer-written
  REVIEW.md, unreferenced new files in Growth. (stop-hook bloat warnings
  delivered: ad-hoc files, debug lines, files beyond `sized_files`)
- [ ] 6.6 Language idiom sheets under `references/` and the
  style-versus-practice split in AGENTS.md.
- [ ] 6.7 `agentic` on PATH so `/check` splits code and tests outside this repo.
- [x] **6.8 Definition checks at stop.** *Done 2026-10-23:* `on-stop` now
  makes the duplicate and removed-name checks, from the diff, because the
  headless driver edits through Bash and the after-Edit hook never saw it.

---

## Open proposals (not scheduled; pick any time)

- **`agentic status`** across repos, reading the Phase 2b registry.
- **`agentic prs`**: open PRs across repos with review and CI state.
- **Machine bootstrap**: Brewfile plus a managed shell block that generates
  the `claude()` config-dir wrapper from a path map.
- **Stack reference library** under `references/` for `/review` and `/check`.
- **Version floor in `doctor`** for `claude` and `codex`.

## Considered and not scheduled

Secret scan on commit; context trust check for unseen `CLAUDE.md` and
`.mcp.json` files; permission profiles per config dir; cross-config-dir `agentic resume`. Worktrees: dropped.
Delivered in narrow form: anti-loop (repeat warning plus ended-red Log line)
and pre-compaction handoff (compaction Log marker).
Model routing is per role instead (implementer, reviewer, scout), set under
`flow.models` in `harness.yml`.

## Deliberately out of scope

- No workflow engine. `/flow` is a skill that composes the others; its state
  is a file.
- No MCP servers shipped here; they are per-project.
- No Gemini work unless Gemini CLI gets installed.
- No edits to team-owned files in company repos from hooks or skills.

## Sequencing

| Phase | Sessions | What it unlocks |
|-------|----------|-----------------|
| 4 Package + measure | ongoing | Pruning, evals, one-line install per config dir |
| 5 Lean code | 1–2 | Smaller diffs without cutting safety; bloat flagged in review and measured |
| 6 Maturity | open | Failure edges, hook routing, subagent policy, bloat gates, evidence |

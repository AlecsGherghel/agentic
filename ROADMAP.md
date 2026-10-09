# Roadmap — from skill installer to developer harness

**Status:** **Phases 0 through 3 are implemented and installed** as of
2026-09-25. Phase 4 is ongoing by design. Phase 5 (lean code) started
2026-10-09. Two items are blocked and marked as
such: Codex hook wiring (1.8, format undocumented) and the plugin spike.
`bin/agentic test` is the acceptance suite; `bin/agentic doctor` verifies an
install.

This repo started as "write a skill once, install it everywhere". The next
stage is a **harness**: a layer that makes day-to-day agentic coding across
five or six parallel projects more reliable by enforcing conventions
deterministically, verifying work before it is called done, keeping context
between sessions, and reviewing changes before a human sees them.

**Handing over:** open a session in this repo and say
"implement Phase 0 of ROADMAP.md". Each phase's *Done when* is the
acceptance test. Add a dated entry to `HISTORY.md` when a phase lands.

---

## Audit snapshot (2026-09-09)

**Repo.** Five skills (`workon`, `create-pr`, `new-skill`, `init-context`,
`address-review`), a three-section shared `context/AGENTS.md`, a zero-dep
generator, a symlink installer with `doctor` and `uninstall`, good docs.
Small, clean, and entirely prompt-based.

**Gaps found on this machine.**

- **No hooks or subagents anywhere.** Every guardrail is prose.
- **Outbound writes are pre-approved.** `address-review`, `create-pr`, and
  `workon` grant `Bash(gh:*)`, which covers `gh pr comment`, `gh pr review`,
  `gh issue comment`, and `gh api` writes. In auto mode this has posted
  GitHub comments unprompted.
- **Three Claude config dirs, one installed.** `~/.zshrc` routes Rover to
  `~/.claude-rover` and aventi-health to `~/.claude-aventi-health`. The
  installer only writes `~/.claude`. Rover has a hand-made skills symlink
  but an empty `CLAUDE.md`; aventi has neither. Multi-dir support was
  declined on 2026-08-24; the manual symlink is the workaround.
- **`/init-context` writes tracked files** (`AGENTS.md`, `CLAUDE.md`,
  `GEMINI.md`) whose content is a one-shot, unverified summary that goes
  stale silently.
- **Codex has moved.** Codex 0.134 reads native skills from
  `~/.codex/skills/<name>/SKILL.md` (same format; only `name` and
  `description` are read from frontmatter) and has a stable `hooks`
  feature. The Codex prompt translation is avoidable. Gemini CLI is not
  installed.
- **Permissions have accreted** across eight `settings.local.json` files
  and Codex's `rules/default.rules`.
- **The real loop lives outside the repo.** Per-project skills (`pr-review`
  and `report-issue` at aventi, `oncall-investigation` at Tapingo,
  `exit-scan` at user level) show what gets done daily. `pr-review` is the
  template for a global `/review`.
- **No execution or verification step.** `/workon` plans; nothing picks up a
  handover. `/create-pr` has no pre-flight. Every session starts cold.
- **No tests** for the installer or generator; no frontmatter lint;
  `<remote>` still a placeholder.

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
  in any repo. The loop is a composition, not a state machine.
- **Skills degrade gracefully.** No `harness.yml` in a repo means today's
  behavior; verification features activate only when it exists.
- **Hooks are selectable** per config dir via `AGENTIC_HOOKS` and per repo
  via `hooks.disable` in `harness.yml`. Safety hooks are on by default
  because they only block destructive or outbound actions.
- **Cost is small but real.** Hooks add tens of milliseconds per tool call
  and can false-positive. Every block carries a reason and a way around it.

## The loop

```
/workon → /implement → /check → /review → /create-pr → CI → /fix-ci · /address-review → merge
              /sync-branch keeps the branch current        /handoff closes every session

hooks underneath every step:
  guard-outbound · guard-git · protect-files · format-on-edit · session-context · on-stop
```

---

## Phase 0 — Foundation and the outbound guard

*Goal: no unconfirmed outbound write is possible; the installer reaches
every tool and config dir in use; changes are testable.*
**Landed 2026-09-24** — all nine steps done, `bin/agentic test` green (26
checks), doctor green across `~/.claude`, `~/.claude-rover`,
`~/.claude-aventi-health` and `~/.codex/skills`.

**Steps**

- [x] **0.1 Managed settings block.** `lib/settings.mjs merge|remove <settings.json>`
      adds a `hooks` block and `attribution: {commit: "", pr: ""}` to each
      Claude `settings.json` — empty strings hide the trailer in commit
      messages and PR bodies alike. Do **not** use `includeCoAuthoredBy`:
      2.1.266 marks it deprecated in favour of `attribution` (verified in
      the binary, 2026-09-15). Our hook entries are recognized by their path
      under `<repo>/hooks/`, so `remove` deletes only ours. Called from
      `install.sh` and `uninstall`.
- [x] **0.2 `hooks/guard-outbound.sh`** (PreToolUse; matchers `Bash` and MCP
      send tools). Reads the tool input, returns
      `permissionDecision: "ask"` with a reason for: `gh pr
      comment|review|merge|close|edit|ready`, `gh issue
      comment|close|edit|create`, `gh api` with `-X POST|PATCH|PUT|DELETE`,
      `--method`, or `-f`/`-F` fields, `gh release`, `gh repo`, `git push`,
      and Slack or email send tools. Match the **whole** command string —
      inside `bash -c`/`sh -c`, after `&&`, `;` or a pipe, and under `xargs`
      — not just the first word. Read-only `gh` and `git` stay silent.
- [x] **0.3 Narrow skill grants.** Replace `Bash(gh:*)` in `address-review`,
      `create-pr`, and `workon` with read-only forms (`gh pr view`,
      `gh pr diff`, `gh issue view`, `gh repo view`, `gh api` GET). Replace
      `Bash(git:*)` in all five skills the same way: read-only verbs
      (`status`, `log`, `diff`, `show`, `branch`, `rev-parse`,
      `symbolic-ref`, `fetch`) plus the local writes each skill needs
      (`add`, `commit`, `checkout -b`). **No skill grants `git push`** — it
      stays a prompt, matching the 1.7 baseline. Narrow `Bash(bash:*)` in
      `new-skill` to the single install command it runs; a blanket shell
      grant re-opens everything the other narrowing closes. Each intended
      remote write is named and sits behind an explicit confirmation step.
      `address-review` step 8 becomes ask-first.
- [x] **0.4 Shared rule** in `context/AGENTS.md`: never post to GitHub,
      Slack, or email and never push without explicit confirmation in the
      current session, even in auto mode. Prose backup; the hook is the
      guarantee.
- [x] **0.5 Multi config dir, auto-discovered.** Decided 2026-09-24: the
      installer finds config dirs itself rather than reading a hardcoded
      list. Managed = `$HOME/.claude` plus every `$HOME/.claude-*` directory
      that looks like a Claude config dir (contains `settings.json`,
      `.claude.json`, `sessions/` or `projects/`). A dir opts out with an
      `.agentic-ignore` file; `AGENTIC_CLAUDE_DIRS` overrides discovery
      entirely. Nothing machine-specific enters the repo, and a config dir
      created later is picked up by the next install.
      - Where `<dir>/skills` is already a symlink to another managed dir's
        skills (Rover and aventi both are), leave it alone and report it as
        inherited — do not replace the user's arrangement.
      - Hooks need no symlinks: the settings block points at absolute paths
        under `<repo>/hooks/`.
- [x] **0.6 Codex native skills.** Link `skills/<name>` to
      `~/.codex/skills/<name>`. Verify one skill end-to-end, then drop the
      `~/.codex/prompts` links and the Codex branch of the generator.
- [x] **0.7 Gemini opt-in.** `AGENTIC_TOOLS=claude,codex` by default; Gemini
      builds and links only when listed.
- [x] **0.8 `bin/agentic test` and frontmatter lint.** Smoke test in a temp
      `HOME`: install, doctor all `ok`, uninstall, doctor all `MISS`,
      reinstall. Lint in `build.mjs`: `name` matches the directory,
      `description` present, `allowed-tools` parses, `$ARGUMENTS` appears
      iff `argument-hint` is set, and no blanket grant for a tool with write
      subcommands — `Bash(gh:*)`, `Bash(git:*)`, `Bash(glab:*)`,
      `Bash(bash:*)`, `Bash(sh:*)` — with `git push` never grantable at all.
      Lint failure fails the build.
- [x] **0.9 Docs.** Real clone URL; document `AGENTIC_CLAUDE_DIRS`,
      `AGENTIC_TOOLS`, `AGENTIC_HOOKS`.

**Files:** `install.sh`, `bin/agentic`, `lib/build.mjs`, `lib/settings.mjs`
(new), `hooks/guard-outbound.sh` (new), three `SKILL.md` files,
`context/AGENTS.md`, `README.md`, `INSTALL.md`.

**Done when** in auto mode a `gh pr comment` from any skill produces a
confirmation prompt and `gh pr view` does not; `bin/agentic doctor` is
green for every configured dir and for `~/.codex/skills`; `bin/agentic test`
passes; and a commit **and** a PR body produced by Claude carry no
attribution line.

---

## Phase 1 — Guardrails and session continuity

*Goal: conventions are enforced by the harness, and every session starts
where the last one stopped.*
**Landed 2026-09-24** — 1.1 to 1.7 done and installed; `bin/agentic test` green
(44 checks). 1.2b verified but deliberately deferred; 1.8 blocked on Codex
documentation.

**Hook design.** `hooks/<name>.sh`, tool-agnostic: JSON event on stdin,
`jq`, exit 2 or a JSON decision to block, reason on stderr. Each script
honors `hooks.disable` in the repo's `.agentic/harness.yml`. Wired into Codex
once its hook config shape is confirmed (the feature is stable in 0.134; the
format is not in the bundled docs).

**Steps**

- [x] **1.1 `guard-git.sh`** (PreToolUse, Bash). Block `push --force` to the
      default branch (allow `--force-with-lease` on feature branches),
      `reset --hard`, `clean -f`, `checkout -- .` and `restore .` on a dirty
      tree, `branch -D`, any push while on the default branch, and commit
      messages containing `Co-Authored-By` or `Generated with`.
- [x] **1.2 `protect-files.sh`** (PreToolUse, Edit|Write). Block `.env*`,
      lockfiles, anything under `.git/`, and globs listed under `protected`
      in `harness.yml`. It **cannot** tell a harness write from an ordinary
      edit: the hook payload carries session, cwd, permission mode and
      subagent, but never the active skill (verified in the binary,
      2026-09-15). Do not put a "harness writes only under `.agentic/`" rule
      here — it would block every normal source edit. That rule lives in 1.2b.
- [~] **1.2b Skill-scoped write limits.** **Verified 2026-09-24: a skill's
      frontmatter `hooks` field IS honoured** (the binary only refuses it for
      MCP-sourced skills). Nothing to wire yet — `/handoff` is the only new
      writer and it is confined to `.docs/` by its own procedure. Register the
      skill-scoped hook when `/init-context` v2 lands in 2.1. If it cannot, enforcement is the
      skill's own steps plus the 0.8 lint — and this roadmap says so, rather
      than implying a guarantee that does not exist.
- [x] **1.3 `format-on-edit.sh`** (PostToolUse, Edit|Write). Run the
      project formatter on the edited file only, detected from config files
      (prettier, biome, ruff, black, gofmt, rustfmt). Silent no-op when
      none; never blocks.
- [x] **1.4 `session-context.sh`** (SessionStart and CwdChanged). Inject
      branch, dirty files, last five commits, `.agentic/context.md` if
      present with a staleness warning when its source hashes changed, the
      latest `.docs/SESSION.md`, and any `.docs/*/HANDOVER_*.md` with status
      `in_progress` or `blocked`. On CwdChanged it does the same for the new
      repo, so a session moving between Tapingo's clones re-orients itself.
      Before writing anything it ensures `.docs/` is in
      `.git/info/exclude`, and it skips directories that are not git repos
      at all (the Tapingo workspace root is one). It records the session
      **baseline** — `session_id`, HEAD sha, dirty-file list, branch, ticket
      key — to `~/.agentic/sessions/<session_id>.json`, outside any repo,
      which is what 1.6 compares against. The human-readable index line goes
      to `.docs/sessions/index.jsonl`.
- [x] **1.5 `/handoff`** skill. Writes `.docs/SESSION.md` and a dated copy
      under `.docs/sessions/`: goal, what changed (commits and files), which
      checks ran and their result, next steps, blockers and open questions,
      session ID, and a suggested `/rename` such as
      `aventi DEV-3610 accumulator fix` so the resume picker finds it.
      Ensures `.docs/` is in `.git/info/exclude`.
- [x] **1.6 `on-stop.sh`** (Stop). Compares the working tree against the
      baseline 1.4 recorded for this `session_id`; no baseline means no
      block. When files changed since it and `SESSION.md` was not updated,
      block once with "run /handoff before finishing". Prints the session diffstat so the blast radius is visible.
      Honors `stop_hook_active` so it never loops. Gains the quick-check
      behavior in Phase 2.
- [x] **1.7 Permissions baseline** in the managed settings block: allow
      read-only `git`, `gh`, `ls`, `rg`; ask on `git push` and
      `gh pr create`; deny `rm -rf` outside the repo. **No force-push deny
      here.** Permission rules match command text, so a deny either also
      catches `--force-with-lease` (which 1.1 allows on feature branches) or
      misses `-f` and a trailing `--force`. `guard-git.sh` owns force-push:
      it parses the whole command and knows the branch. Retire per-project
      entries that duplicate this baseline.
- [ ] **1.8 Codex hooks.** **Blocked 2026-09-24: the config format is not
      discoverable.** Codex 0.134 lists `hooks` as a stable feature and has
      `--dangerously-bypass-hook-trust`, but there is no `codex hooks`
      subcommand, nothing in the bundled docs, and no hook strings in the
      launcher binary. Ask upstream or wait for docs; the scripts are already
      tool-agnostic, so this is wiring only. Claude is fully covered today.

**Files:** `hooks/*.sh` (new), `skills/handoff/SKILL.md` (new),
`lib/settings.mjs`, `install.sh` (doctor lists hooks per config dir).

**Done when** a deliberate force-push to main and an edit to `.env` are
blocked with a readable reason; the formatter runs on edit in one JS and one
Python repo; a new session in aventi opens with the previous `SESSION.md`
injected; ending a session with changes and no handoff is blocked exactly
once.

---

## Phase 2 — Verified context and the verification loop

*Goal: project context is verified and never tracked; "done" means the
project's checks ran and passed.*
**Landed 2026-09-25.** `/init-context` rewritten (writes only `.agentic/` plus
the shim, verifies every command, sources every prose line, records staleness
hashes); `/check`, `/test`, `/implement`, `/sync-branch`, `/commit` written;
"How to work" and project-context rules added to `context/AGENTS.md`; the stop
hook gained an opt-in quick check (`hooks: stop_check: true`).

**Steps**

- [x] **2.1 `/init-context` v2.** Writes only `.agentic/context.md` and
      `.agentic/harness.yml`, plus a one-line `CLAUDE.local.md` shim
      (`@.agentic/context.md`) at the root. Adds `/.agentic/`, `/.docs/`,
      and `/CLAUDE.local.md` to `.git/info/exclude` in the same step. Never
      writes `AGENTS.md`, `CLAUDE.md`, or `GEMINI.md`; sharing with a team
      is an explicit `--share` flag.
      - `harness.yml` keys: `check.quick`, `check.full`, `test.one`,
        `format`, `protected`, `review`, `hooks.disable`, and `sources`
        (hashes of `package.json`, Makefile, CI config, and similar).
      - Every command is executed in a safe form before being written
        (`make -n`, `--help`, script exists in `package.json`). A command
        that fails is dropped or marked unverified, never written as fact.
      - Every line of `context.md` names the file it came from. No overview
        paragraph guessed from a README.
- [x] **2.2 Codex reads the same context.** `context/AGENTS.md` instructs:
      when `.agentic/context.md` exists in the repo root, read it first.
- [x] **2.3 `/check`.** Run `check.quick` then `check.full`, summarize
      failures as `file:line`, bounded fix loop (three rounds), never edits a
      test to make it pass without saying so, prints raw failing output when
      it gives up. Other skills call it by name.
- [x] **2.4 `/test`.** Add or extend tests for the current diff following
      the repo's conventions; run only the new tests; describe which changed
      branches are covered.
- [x] **2.5 `/implement`.** Pick up `.docs/<KEY>/HANDOVER_<TRACK>.md`,
      execute the checklist, run `/check`, append to the status log, update
      the frontmatter status. Keeps the single-writer rule.
- [x] **2.6 `/sync-branch`.** Fetch, rebase onto the default branch, resolve
      conflicts with confirmation per file, run `/check`. Never pushes; the
      outbound guard applies if the user asks it to.
- [x] **2.7 `/commit`.** Subject from `harness.yml` or the `create-pr`
      config with the issue key, staged files only, refuses when checks are
      red unless `--wip`.
- [x] **2.8 "How to work" section** in `context/AGENTS.md`, kept short: plan
      before non-trivial edits; run checks before claiming done; report
      failures with output; smallest change, no drive-bys; never weaken a
      test to pass; ask before irreversible steps.
- [x] **2.9 `on-stop.sh` gains the quick check.** When `harness.yml` defines
      `check.quick` and files changed, run it and block once with the output
      on failure. Opt-in per repo.

**Files:** `skills/init-context/SKILL.md` (rewrite), `skills/{check,test,
implement,sync-branch,commit}/SKILL.md` (new), `context/AGENTS.md`,
`hooks/on-stop.sh`, `hooks/session-context.sh` (staleness warning).

**Done when** `/init-context` in aventi-health leaves `git status` clean and
every command in `harness.yml` runs; `/implement` then `/check` completes
with real test output in aventi and one Tapingo repo; a session that leaves
lint errors behind is blocked from stopping once.

---

## Phase 2b — Projects: install, update, preserve

*Goal: one command refreshes the harness in every project it touches, adding
what is new and preserving everything project-specific.*
**Landed 2026-09-25.** `lib/projects.mjs` plus `agentic init|update|projects|
unmanage` and `doctor --projects`. **Deviation:** the registry is
`~/.agentic/projects.json`, not YAML — a zero-dependency repo has no YAML
parser, and a hand-rolled one is exactly the kind of fragility this harness is
meant to remove. Second deviation: code never rewrites *merged* files
(`harness.yml`, `context.md`); it reports their schema and defers to
`/init-context --refresh`, which can merge with judgement. Code owns managed
files and exclude lines only.

**Ownership model.** Every file the harness can touch inside a project falls
into one of three classes, and the class decides what an update may do:

| Class | Examples | Update behavior |
|-------|----------|-----------------|
| **Managed** — we created it, we own it | `CLAUDE.local.md` shim, our marker block in `.claude/settings.local.json`, hook wiring | Replaced, but only while its hash still matches what we wrote |
| **Merged** — harness-shaped, you edit it | `.agentic/harness.yml`, `.agentic/create-pr.local.yml`, `.git/info/exclude` lines | Missing keys and lines added, schema migrated, existing values never rewritten |
| **Untouched** — not ours | project `.claude/skills/*`, `.mcp.json`, the rest of `settings.local.json`, `.docs/`, `AGENTS.md`, every tracked file | Never read for writing, never modified, never removed |

**Steps**

- [x] **2b.1 Project registry** at `~/.agentic/projects.yml`: path, config
      dir, tools, enabled features, per-project opt-outs. Machine-local,
      never inside a repo. Populated by `agentic init` and by discovery of
      repos that already contain `.agentic/`.
- [x] **2b.2 Manifest per project.** `.agentic/.manifest.json` records every
      managed file with the hash we last wrote and the schema version. Drift
      detection comes from this: a managed file whose hash no longer matches
      is treated as yours, left alone, and reported.
- [x] **2b.3 `agentic update [<project>…]`.** For each registered project,
      compute the plan, print it as add / migrate / skip with a reason per
      file, then apply after one confirmation. `--dry-run` prints and exits.
      `--only=hooks,context,config` narrows the sweep. Real files are backed
      up to `*.pre-agentic.bak` before replacement, as the installer already
      does for symlinks.
- [x] **2b.4 `agentic init <repo>`.** First-time onboarding: harness config,
      `create-pr` config, exclude entries, registry entry. Idempotent, so
      re-running it is exactly an update.
- [x] **2b.5 `install.sh --projects`.** After the user-level install, sweep
      the registry with the same code path. Off by default, so a plain
      install still touches only the config dirs.
- [x] **2b.6 Schema versioning.** Every harness file carries its schema
      version. Update migrates forward, preserving values, and refuses to
      write an older schema over a newer one.
- [x] **2b.7 Tracked-file safety.** Before writing, check the path with
      `git ls-files --error-unmatch`. A tracked target is skipped and
      reported, never edited. Exclude entries are ensured in
      `.git/info/exclude`; the tracked ignore file is never touched.
- [x] **2b.8 `agentic doctor --projects`.** Per project: registered, harness
      schema version, drifted managed files, missing exclude entries, tracked
      targets that had to be skipped.
- [x] **2b.9 Narrow uninstall.** `agentic uninstall --projects` removes
      managed files and marker blocks only. Merged files keep your values and
      lose only our lines. Untouched files are not opened. Removing a whole
      project's `.agentic/` requires an explicit purge flag.

**Files:** `bin/agentic`, `install.sh`, `lib/projects.mjs` (new),
`lib/settings.mjs`, `lib/merge.mjs` (new).

**Done when** adding a new hook and running one update wires it into every
registered project; a `harness.yml` with hand-edited commands keeps every
custom value; a project skill, an MCP file and a permission allowlist are
byte-identical after an update; a dry run lists exactly what a real run would
do; and uninstall leaves each project's own config in place.

---

## Phase 3 — Review and the PR lifecycle

*Goal: every PR gets a grounded self-review before a human sees it, and
the post-PR loop is as gated as the pre-PR one.*
**Landed 2026-09-25.** `/review` and `/fix-ci` written; `reviewer`, `verifier`
and `scout` agents shipped in `agents/` and linked into every config dir, with
the build lint extended to their tool grants; `/create-pr` gained a pre-flight
(check, then review, before the push gate); `/address-review` now runs `/check`
after applying comments.

**Steps**

- [x] **3.1 `/review`** (global). Generalize aventi's `pr-review`: resolve
      the PR, gather the diff, read surrounding code, anchor to intent, check
      project invariants, then language best practices, then tests; verify
      before reporting; severity-bucketed report with `file:line` anchors.
      Project invariants come from the `review` section of
      `.agentic/context.md`. The aventi domain content moves there and the
      local skill retires once parity is confirmed. Read-only; posting is a
      separate, confirmed step.
- [x] **3.2 Subagents** in `agents/`, linked into each config dir:
      `reviewer` (read-only: `Read, Grep, Glob`, read-only `git` verbs and
      read-only `gh` — no blanket `Bash(git:*)`, same rule as 0.3/0.8, and
      the lint covers `agents/` too), `verifier` (runs harness checks, no
      edits), `scout`
      (Explore-style codebase read). Skills use them in Claude and fall back
      to inline steps in Codex.
- [x] **3.3 `/create-pr` pre-flight.** Run `/check` and the reviewer on the
      diff; show blocking findings before the push gate.
- [x] **3.4 `/address-review` v2.** Runs `/check` after applying comments;
      any reply or summary comment is proposed and confirmed, never
      optional-by-default.
- [x] **3.5 `/fix-ci`.** Resolve the current branch's PR, fetch the failing
      jobs' logs via `gh run view --log-failed`, reproduce locally with
      `harness.yml` commands, fix, run `/check`, and stop at the push gate
      with a summary of what changed and why CI failed.

**Files:** `skills/{review,fix-ci}/SKILL.md` (new), `agents/*.md` (new),
`skills/{create-pr,address-review}/SKILL.md`, `install.sh` (agent links).

**Done when** `/create-pr` on a real branch shows check results and review
findings before asking to push; `/fix-ci` on a PR with a red job produces a
local fix and stops before pushing.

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
- [ ] **Backlog skills**, until a real need shows: `/changelog`, `/standup`
      (free from the sessions index), `/triage`, `/oncall` (generalized from
      Tapingo).

---

## Phase 5 — Lean code

*Goal: agents write only what the task needs, review catches code that
should not exist, and growth is measured rather than guessed.*

Adapted from [ponytail](https://github.com/dietrichgebert/ponytail) (MIT):
its decision ladder, lean review category and `shortcut:` marker, ported as
ideas rather than installed as a plugin. Ponytail is prompt-only; the
deterministic signals in 5.3 are what this harness adds on top. Its benchmark
is the reason to trust the direction: about half the code with more tests on
risky logic, not fewer. That is why the never-cut list is part of the rule.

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
- [ ] **5.4 Subagent reach.** Confirm a spawned subagent sees
      `context/AGENTS.md` through the `CLAUDE.md` import. Add a
      `SubagentStart` hook only if it does not.
- [ ] **5.5 Measure** (optional, folds into Phase 4 evals). Five or six
      small tasks run headless with and without the 5.1 rules; compare
      `git diff --numstat` and hidden correctness checks.
- [ ] **5.6 Dogfood.** Run the 5.2 audit on this repo and prune what it
      finds, alongside the `/skill-doctor` pass.

**Files:** `context/AGENTS.md`, `skills/{implement,review,check}/SKILL.md`,
`agents/reviewer.md`, `hooks/{watch-deps.sh,_deps.py}` (new), `lib/debt.mjs`
(new), `lib/settings.mjs`, `bin/agentic`, `tests/smoke.sh`.

**Done when** a review of a deliberately bloated diff reports its lean
findings with a concrete case each; adding a dependency in a session
produces one justification prompt; `/check` prints the growth line; and
`bin/agentic debt` lists a planted marker with and without a trigger.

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
`.mcp.json` files; permission profiles per config dir; anti-loop hook on
repeated command failure; cross-config-dir `agentic resume`; per-skill
model and effort routing; pre-compaction auto-handoff (hook event not
confirmed). Worktrees: dropped.

## Deliberately out of scope

- No orchestrator or workflow engine in this repo.
- No MCP servers shipped here; they are per-project.
- No Gemini work unless Gemini CLI gets installed.
- No edits to team-owned files in company repos from hooks or skills.

## Sequencing

| Phase | Sessions | What it unlocks |
|-------|----------|-----------------|
| 0 Foundation + outbound guard | 1–2 | No unconfirmed GitHub writes; harness reaches Rover, aventi, Codex; testable |
| 1 Guardrails + continuity | 2 | Conventions enforced; sessions resume where they stopped |
| 2 Verified context + checks | 2 | Context never tracked and never guessed; "done" backed by real output |
| 2b Projects: install + update | 1–2 | One command updates every project, preserving its own config |
| 3 Review + PR lifecycle | 2 | Self-review before push; CI failures fixed locally, gated |
| 4 Package + measure | ongoing | Pruning, evals, one-line install per config dir |
| 5 Lean code | 1–2 | Smaller diffs without cutting safety; bloat flagged in review and measured |

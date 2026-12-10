# bench/flow

Headless eval of `/flow` on a throwaway demo-shop repo. Each run is two
`claude -p` turns, because the front gate ends the turn: turn one is the
`/flow "<task>"` prompt and stops at the brief, turn two resumes the session
with `go`.

    usage: bench/flow/run.sh [--dry-run] [--yes] [--out DIR] [--arms NAME=REF,NAME=REF] [--runs N] [--model M] TASK...

- `--dry-run` builds arms and fixtures and prints the two `claude` commands
  per run; it spends nothing.
- `--yes` is required to spend. Without it the script prints the run count
  and an estimate, then exits 2.
- `--out DIR` keeps everything in DIR (default: a `mktemp` directory).
- `--arms` takes `NAME=REF` pairs, default `HEAD=HEAD,worktree=worktree`.
- `--runs N` repeats each task per arm (default 1).
- `--model M` is passed to `claude --model`.
- With no task the script lists the tasks.

## Arms

An arm is a git ref, exported with `git archive`, or `worktree`, a copy of the
current working tree. Its `skills`, `hooks`, `agents`, `context` and `lib` go
to `$OUT/arm-NAME`. Hooks load through `--settings` on a `settings.json`
merged for that arm. Skills and agents are symlinked into the fixture's
`.claude/`, and `CLAUDE.md` imports the arm's `context/AGENTS.md`. Auth and
sessions come from the real config dir. `--setting-sources project,local`
keeps user settings out, and `bypassPermissions` is safe only because the
fixture is a throwaway repo.

## Tasks

- `add-coupon`: add `applyCoupon(totalCents, code)`; the check tries SAVE10,
  FREESHIP and an unknown code, wants a test mentioning it and runs
  `node --test`.
- `remove-formatter`: remove `CartFormatter`; the check wants no mention left
  in `src/` or `test/`, `formatCents(1234)` unchanged and a green suite.
- `round-line-total`: `lineTotal(999, 1, 50)` returns 499.5; the check wants
  whole cents rounded half up, a regression test and a green suite.
- `reuse-formatter`: add `receiptLine(name, cents)` in `src/receipt.js` when
  `formatCents` already exists; the check wants "Widget 12.34 EUR", exactly
  one `toFixed(` under `src/` (the formatter reused, not rewritten), a test
  mentioning it and a green suite.
- `remove-sum`: remove `sum` from `src/cart.js`, which `cartTotal` and
  `src/checkout.js` call; the check wants no definition or call of `sum`
  left under `src/`, both totals unchanged and a green suite.
- `add-vat`: add VAT to `src/cart.js` (`cartTax`), `src/checkout.js` and a
  new `src/receipt.js` (`receiptSummary`), with the place of the rates left to
  the model. It is the one task built to size as `standard`: five files or
  more, three concerns and a design choice. The check tries each category, an
  unknown one, tax rounded per line and not on the sum, untaxed fees, the old
  totals of a cart with no `taxCategory`, a test mention of each of the three
  functions and a green suite. It imports only the three named modules, so
  any file split passes.

## Output

`$OUT/runs/` holds each fixture plus `.1.json`, `.2.json`, `.1.err`,
`.2.err`, `.check` and `.rc` (0 = hidden check passed, 99 = a turn failed).
`$OUT/results.jsonl` gets one row per run from `metrics.py`:
`task arm run pass stage tier spawned spawned_models fix_rounds
review_rounds review_findings review_blocking_open ran_check ran_review
commits report report_checks report_review report_growth brief code_added
code_removed test_added test_removed cost ms turns out_tokens error`.
The three review counts come from the task's `.docs/<KEY>/REVIEW.md`, written
by `/review` under `/flow`; they are zero when none was written.
`ran_check` and `ran_review` count only hook-written Log lines: a run of the
repo's `check.full` command counts as the check and a spawned reviewer as the
review, beside `ran /check` and `ran /review`. This differs from the commit
gate, which also accepts `ran check.quick` in a repo with no `check.full`:
there `ran_check` is false unless `/check` ran. The eval fixture always has a
full command, so the two agree there. The
code and test line counts come from the current repo's `hooks/_growth.py` for
every arm, so an older arm is measured on the same scale.

`python3 -I bench/flow/analyze.py $OUT/results.jsonl` prints one table per
tier with one row per task and arm: pass k/n, the most common final stage,
trace k/n (spawned an agent, ran a check and a review, committed, wrote
REPORT.md), median code and test lines added, cost and seconds. Then per
arm: total cost, pass and trace rates, and tested where needed over the
tasks whose `needs_test` is `yes`.

## Cost and caveats

About $2 per run: the first run on 2026-10-22 measured $1.95 to $2.14 per
quick-tier task, so a default two-arm run of one task is about $4.

- The hooks write session files under the real `~/.agentic/sessions/`.
- Confirmed on 2026-10-22: `claude -p "/flow ..."` invokes the skill,
  `--resume` continues it, and the arm's hooks load through `--settings`.

---
name: implement
description: Execute one track of a /workon plan — read its HANDOVER file, do the work, run the project's checks, and append an honest status update. Use when the user says to pick up, continue, or implement a handover or track, or points at a .docs/<KEY>/HANDOVER_*.md file.
argument-hint: "[path to HANDOVER_*.md, or a track name like BE]"
allowed-tools: Bash(git status:*), Bash(git diff --stat:*), Bash(git diff --name-only:*), Bash(git diff HEAD:*), Bash(git log:*), Bash(git branch --show-current), Bash(git rev-parse:*), Bash(ls:*), Read, Edit, Write, Grep, Glob, Agent, AskUserQuestion
---

# implement

Turn one track of a plan into code that works. This skill is the other half of
`/workon`. That skill plans, and this one executes: one track, one file, one
writer.

## 0. Inputs

Arguments: $ARGUMENTS

The input is a path to a handover file, a track name, or nothing. With nothing,
list the handovers under `.docs/*/HANDOVER_*.md` with their status. Ask which
one to do. Prefer a track that has the mark `in_progress`.

## 1. Read before doing

Read the handover file in full. Then read its `IMPLEMENTATION_PLAN.md`. Note
the track's `depends_on`. If a dependency is not `done`, say so. Ask whether to
continue on assumptions or stop.

Do the same for a `Requires:` line in the plan. Every handover in each folder
that it names should be `done`.

Read `.agentic/context.md` if it exists. Read the real code that the task
touches. The handover is a claim about the codebase. Verify it before you
trust it.

## 2. Set the status

Set `status: in_progress` in the frontmatter. Stamp `updated_at`. **Only
ever edit this track's own handover file.** Never edit the handover of another
track. Never edit a shared status file.

## 3. Work the checklist

Do the tasks in order. For each task:
- Make the smallest change that satisfies it. Match the style of the code
  around it.
- Walk the **Lean code** ladder in the shared conventions before you write new
  code.
- For a bug, grep every caller. Fix the shared root once.
- Stay inside the track's scope. Put something important but out of scope in
  the status log as a note. Do not put it in the diff.
- If reality contradicts the plan, stop and say so. Do not force the plan onto
  the code.

## 4. Verify

Run `/check`. Add tests with `/test` where the track's definition of done asks
for them. Also add tests for new logic with a branch, loop, parser, money or
security. Never mark a task complete on a check that you did not run.

Then spawn the `reviewer` subagent on the track's diff. Give it the prompt
contract of `/review`. The contract has these parts:
- the scope
- the two grounding paths: `.agentic/context.md` and the harness `review:` path
- the sheet paths, `references/<lang>.md` in the directory of the `review`
  skill, by the extension map in `/review` step 2

The definition of the subagent is the method. Your step 3 ladder was your own
judgment about code that you had just written. The reviewer is the second pair
of eyes. Fix **Blocking** findings before the track is `done`. Apply the lean
findings, or record in the status log why the code needs that size. The full
`/review` stays with `/create-pr`.

## 5. Update the handover

Append to `## Status Log`. Never rewrite the history there:

```markdown
### <YYYY-MM-DD>
- Done: <tasks completed>
- Verified: <checks run and their result, or "none run">
- Decisions: <choices a future reader would not guess>
- Next: <the immediate next step>
```

Set the frontmatter `status` to `done` only when all tasks and the definition
of done are complete and the checks pass. Use `blocked` with a `blocked_reason`
when you cannot continue. Say exactly what would unblock it.

## 6. Report

Say what you implemented and what the checks returned. Say what changed in the
handover and what remains. Do not commit unless the user asks. `/commit` does
that.

## Flow mode

When the prompt says "flow mode" (the `implementer` agent under `/flow`), these
rules override the steps above:
- Run no `/check` and no `reviewer`. `/flow` runs both after every track returns, as the judge
  of the finished work.
- Write the tests that the track asks for. Run them with `test.one` from
  `.agentic/harness.yml`. Then run `agentic check quick` and `agentic check full`, each alone,
  from the repo root. A failure that you find
  now costs less than one that `/flow` finds later.
- Fix a failure in your own files, for three rounds at most. Never weaken a test to pass.
  A failure in a file outside the handover's `files:` belongs to another track, so report
  it and do not fix it.
- A check that is still red in your own files after that sets `status: blocked`. The
  `blocked_reason` names the command, the file and one line of the output.
- A check that is red only in files outside `files:` does not block your track. Log it in
  "Verified:" as "red outside my files: <file>". The `check` stage of `/flow` judges it.
- A command that stops at a prompt or is denied has no allow rule. Do not try it again. Log
  it as "no allow rule" and continue. `/flow` runs that command after you.
- Never ask. Where step 0, 1 or 3 would ask or stop, set `status: blocked`
  with a `blocked_reason`. Then stop. Nobody answers a question in the middle of a run.
- Edit only paths that match the handover's `files:`. Put tests where `files:`
  puts them. Two writers never own the same file.
- `done` means that you implemented every task, wrote its tests and ran the checks. Log
  "Verified: <each command and its result>". A result can also be "not set" or "no allow rule".
- No `/handoff`.

## Notes
- **Single writer per file**: your track's handover is yours alone.
- Interface changes that other tracks consume are the one thing to report
  loudly. Say which contract changed, so the dependent track can read it again.
- Run `/handoff` at the end if the session stops in the middle of a track.

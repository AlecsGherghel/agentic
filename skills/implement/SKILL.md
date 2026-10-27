---
name: implement
description: Execute one track of a /workon plan — read its HANDOVER file, do the work, run the project's checks, and append an honest status update. Use when the user says to pick up, continue, or implement a handover or track, or points at a .docs/<KEY>/HANDOVER_*.md file.
argument-hint: "[path to HANDOVER_*.md, or a track name like BE]"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(ls:*), Read, Edit, Write, Grep, Glob, Agent, AskUserQuestion
---

# implement

Turn one track of a plan into working code. This is the other half of
`/workon`: that skill plans, this one executes — one track, one file, one
writer.

## 0. Inputs

Arguments: $ARGUMENTS

A path to a handover file, or a track name, or nothing. With nothing, list the
handovers under `.docs/*/HANDOVER_*.md` with their status and ask which one.
Prefer any track already marked `in_progress`.

## 1. Read before doing

Read the handover file in full, then its `IMPLEMENTATION_PLAN.md`. Note the
track's `depends_on`: if a dependency is not `done`, say so and ask whether to
proceed on assumptions or stop. Do the same for a `Requires:` line in the
plan: every handover in each folder it names should be `done`. Read `.agentic/context.md` if present, and the
real code the task touches. The handover is a claim about the codebase; verify
it before trusting it.

## 2. Set the status

Set `status: in_progress` in the frontmatter and stamp `updated_at`. **Only
ever edit this track's own handover file** — never another track's, and never
a shared status file.

## 3. Work the checklist

Take the tasks in order. For each one:
- Make the smallest change that satisfies it, matching surrounding style.
  Walk the **Lean code** ladder in the shared conventions before writing new
  code. For a bug, grep every caller and fix the shared root once.
- Stay inside the track's scope. Something important but out of scope goes in
  the status log as a note, not into the diff.
- If reality contradicts the plan, stop and say so rather than forcing the
  plan onto the code.

## 4. Verify

Run `/check`. Add tests with `/test` where the track's definition of done asks
for them, and for any new logic with a branch, loop, parser, money or
security. Never mark a task complete on a check you did not run.

Then spawn the `reviewer` subagent on the track's diff with `/review`'s prompt
contract: the scope, the two grounding paths (`.agentic/context.md`, the
harness `review:` path), and the sheet paths, `references/<lang>.md` in the
`review` skill's directory, by `/review` step 2's extension map; its
definition is the method. Your step 3 ladder was your own judgment about code
you had just written; this is the second pair of eyes. Fix **Blocking**
findings before the track is `done`, and either apply the lean ones or record
in the status log why the code needs that size. Full `/review` stays with
`/create-pr`.

## 5. Update the handover

Append to `## Status Log` — never rewrite history there:

```markdown
### <YYYY-MM-DD>
- Done: <tasks completed>
- Verified: <checks run and their result, or "none run">
- Decisions: <choices a future reader would not guess>
- Next: <the immediate next step>
```

Set the frontmatter `status` to `done` only when every task and the definition
of done are satisfied and checks pass. Use `blocked` with a `blocked_reason`
when you are stuck, and say exactly what would unblock it.

## 6. Report

Say what was implemented, what the checks returned, what changed in the
handover, and what remains. Do not commit unless asked; `/commit` does that.

## Flow mode

When the prompt says "flow mode" (the `implementer` agent under `/flow`), these
rules override the steps above:
- Run no `/check`, no `/test` and no `reviewer`; `/flow` does that after every
  track returns. Write the tests the track asks for without running them.
- Never ask. Where step 0, 1 or 3 would ask or stop, set `status: blocked`
  with a `blocked_reason` and stop.
- Edit only paths matching the handover's `files:`; tests go where `files:`
  puts them.
- `done` means every task is implemented and its tests are written; log
  "Verified: none run (flow mode; /flow checks)".
- No `/handoff`.

## Notes
- **Single writer per file**: your track's handover is yours alone.
- Interface changes that other tracks consume are the one thing to surface
  loudly — say which contract changed so the dependent track can be re-read.
- Finish by running `/handoff` if the session ends mid-track.

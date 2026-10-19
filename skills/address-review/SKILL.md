---
name: address-review
description: Fetch a pull request's review comments and work through them — confirming the plan before editing and asking before pushing — then commit and push following project conventions. Use when the user wants to address PR feedback, respond to review comments, or resolve requested changes on a PR/MR.
argument-hint: "[PR number or URL] (defaults to the current branch's PR)"
allowed-tools: Bash(gh pr view:*), Bash(gh pr diff:*), Bash(gh api:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git add:*), Bash(git commit:*), Read, Edit, Write, Grep, Glob, AskUserQuestion
---

# address-review

Pull the open review feedback on a PR and work through it methodically.

## 1. Identify the PR
From $ARGUMENTS take a PR number or URL if given; otherwise `pr:` from the
`.docs/*/TASK.md` whose `branch:` is the current branch; otherwise the PR for
the current branch: `gh pr view --json number,headRefName,baseRefName,url,title`.

## 2. Collect the feedback
Gather both summaries and inline (line) comments:
- Reviews & top-level: `gh pr view <pr> --json reviews,comments`.
- Inline code comments: `gh api repos/{owner}/{repo}/pulls/<pr>/comments`
  (each has path, line, body, and the diff hunk).
Ignore resolved/outdated threads and bot/self comments. Build a checklist of
**actionable** items, each tagged with file:line and what's being asked.

## 3. Triage into a proposed plan
Turn the comments into a checklist grouped as: clear changes, questions/ambiguous,
and subjective/optional. For each item note the change you intend to make (or why
you'd push back). This is a proposal — **do not edit anything yet**.

## 4. Confirm the plan before editing
Present the plan and get the user's explicit go-ahead before changing any code.
Let them adjust: drop items, add detail, or override your call. For ambiguous items
or ones you'd push back on, use AskUserQuestion. Do not start editing until the
user confirms. Never blindly comply with a comment.

When `/flow` runs this skill after its re-entry front-gate yes in this turn,
that yes confirmed the plan; proceed without asking again. A `TASK.md` alone
never counts as confirmation.

## 5. Apply the agreed changes
Make each confirmed edit, matching the surrounding code style; keep changes scoped
to what was agreed. Then show a concise summary (and diff) of what changed.

## 5b. Verify

Run `/check` once the edits are in. A review comment applied without running
the project's checks is not addressed, it is only typed. If checks fail, fix
that before committing, or report it and stop.

## 6. Commit
Commit with `/commit` — one focused commit, or a few logical ones. It applies
the repo's format and issue key and refuses on red checks. **Do not push yet.**

## 7. Ask permission, then push
Show what will be pushed (branch + the new commits) and ask for explicit
permission. Push to the PR branch **only after the user approves**. If they
decline, leave the commits local and tell them.

When `/flow` runs this skill, stop after the commit: the push is proposed at
its end gate.

## 8. Close the loop
- **Do not post anything to the PR unless the user asks for it in this
  session.** Posting a summary comment or replying to threads is a separate,
  explicitly requested step: propose the exact text, get a yes, then run
  `gh pr comment <pr> --body ...`. Never post as a courtesy, never as a
  default, and never before the push. (The `guard-outbound` hook will also
  stop this command for confirmation — that prompt is a backstop, not
  permission you have already been given.)
- Report the commits and a per-comment status: done / deferred / discussed.

## Notes
- Two hard gates: confirm the plan **before editing**, and get permission **before
  pushing**. The steps between are reversible; those two aren't (cheaply).
- Never silently drop a comment — every actionable item ends as done, deferred
  (with a reason), or discussed.
- Resolving review threads programmatically needs the GraphQL API; only do it if
  the user asks.

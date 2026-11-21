---
name: address-review
description: Fetch a pull request's review comments and work through them — confirming the plan before editing and asking before pushing — then commit and push following project conventions. Use when the user wants to address PR feedback, respond to review comments, or resolve requested changes on a PR/MR.
argument-hint: "[PR number or URL] (defaults to the current branch's PR)"
allowed-tools: Bash(gh pr view:*), Bash(gh pr diff:*), Bash(gh api:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git add:*), Bash(git commit:*), Read, Edit, Write, Grep, Glob, AskUserQuestion
---

# address-review

Get the open review feedback on a PR. Work through it one item at a time.

## 1. Identify the PR
If $ARGUMENTS has a PR number or URL, use it. If not, use `pr:` from the
`.docs/*/TASK.md` whose `branch:` is the current branch. If there is none, use the PR for
the current branch: `gh pr view --json number,headRefName,baseRefName,url,title`.

## 2. Collect the feedback
Collect both the summaries and the inline (line) comments:
- Reviews & top-level: `gh pr view <pr> --json reviews,comments`.
- Inline code comments: `gh api repos/{owner}/{repo}/pulls/<pr>/comments`
  (each has path, line, body, and the diff hunk).
Ignore resolved or outdated threads and bot or self comments. Make a checklist of
**actionable** items. Tag each item with file:line and the request.

## 3. Triage into a proposed plan
Turn the comments into a checklist. Use three groups: clear changes, questions or ambiguous items,
and subjective or optional items. For each item, note the change you plan to make. If you disagree, note why.
This is a proposal. **Do not edit anything yet.**

## 4. Confirm the plan before editing
Present the plan. Get the user's explicit go-ahead before you change any code.
The user can drop items, add detail, or override your call. For ambiguous items
or items you disagree with, use AskUserQuestion. Wait for the
user to confirm before you edit. Never comply with a comment without thought.

Sometimes `/flow` runs this skill after the user gave a yes at its re-entry front gate in this turn.
That yes confirmed the plan. Proceed and do not ask again. A `TASK.md` alone
never counts as confirmation.

## 5. Apply the agreed changes
Make each confirmed edit. Use the same style as the code around it. Keep the changes to what the user agreed.
Then show a short summary and the diff of what changed.

## 5b. Verify

Run `/check` when the edits are in. A review comment is not addressed until you run the project's checks. Before that, you only typed it.
If the checks fail, fix the failure before you commit. Or report the failure and stop.

## 6. Commit
Commit with `/commit`. Make one focused commit, or a few logical ones. `/commit` applies
the repo's format and issue key. It refuses when the checks are red. **Do not push yet.**

## 7. Ask permission, then push
Show what the push will send: the branch and the new commits. Ask for explicit
permission. Push to the PR branch **only after the user approves**. If the user
declines, leave the commits local and tell the user.

When `/flow` runs this skill, stop after the commit. `/flow` proposes the push at
its end gate.

## 8. Close the loop
- **Do not post anything to the PR unless the user asks for it in this
  session.**
  A summary comment or a reply to a thread is a separate step. The user must ask for it.
  Propose the exact text. Get a yes. Then run
  `gh pr comment <pr> --body ...`. Never post as a courtesy. Never post as a
  default. Never post before the push. (The `guard-outbound` hook also
  stops this command for confirmation. That prompt is a backstop. It is not
  permission you already have.)
- Report the commits. Report a status for each comment: done, deferred, or discussed.

## Notes
- There are two hard gates. Confirm the plan **before you edit**. Get permission **before
  you push**. The steps between are reversible. Those two are not cheap to undo.
- Never drop a comment silently. Every actionable item ends as done, deferred
  (with a reason), or discussed.
- To resolve review threads from a script, you need the GraphQL API. Do it only if
  the user asks.

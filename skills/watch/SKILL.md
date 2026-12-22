---
name: watch
description: Watch the open pull requests of this repo, or of every registered project with `all`, and show CI, review state and links. Loop until a state changes. Fix red CI locally and triage open review comments. Propose every push and wait for a yes. Use when the user says check again, asks about a PR, or when CI is red or review comments are open.
argument-hint: "[all | PR number or URL] (defaults to the open PRs of this repo)"
allowed-tools: Bash(gh pr list:*), Bash(gh pr view:*), Bash(gh pr checks:*), Bash(gh pr diff:*), Bash(gh run view:*), Bash(gh run list:*), Bash(gh api:*), Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git add:*), Bash(git commit:*), Read, Edit, Write, Grep, Glob, AskUserQuestion, ScheduleWakeup
---

# watch

Show the state of open PRs. Wait for a change. Act on red CI and on review comments. Never push.

## 0. Inputs

Arguments: $ARGUMENTS. The value is `all`, a PR number, a PR URL or nothing.
- Nothing: watch the open PRs of this repo. Put first the PR from `pr:` in the
  `.docs/*/TASK.md` whose `branch:` is the current branch.
- A PR: watch only that PR.
- `all`: read `~/.agentic/projects.json`. For each `root`, read `<root>/.git/config`.
  Take `<owner>/<repo>` from the `url` of `[remote "origin"]`.
  Pass `-R <owner>/<repo>` to each `gh` command. Do not `cd` into the root.

## 1. Read the state

For each repo, run one command:
`gh pr list -R <owner>/<repo> --json number,title,url,headRefName,isDraft,statusCheckRollup,reviewDecision,latestReviews`.
For one PR, run `gh pr view <pr>` with the same fields and `state`.
Do not call `gh pr checks` or `gh pr view` for each PR here. Sections 3 and 4 do that.

Print one table:

| repo | PR | title | CI | review | link |
|---|---|---|---|---|---|

CI comes from `statusCheckRollup`: `green`, `red`, `pending` or `none`.
Review is `approved`, `changes requested`, `comments open`, `waiting` or `draft`.
`comments open` means a `COMMENTED` entry in `latestReviews`.

## 2. Loop until a state changes

Compare each row with the last table that you printed in this session.
A row that is gone from the list means that the PR merged or closed. That is a change.

A first run has no earlier table. The first table is the baseline.
Act on its rows as in the list below. Then continue as for "nothing changed".

When nothing changed:
- Find the PRs that are not drafts and have CI `pending` or review `waiting`.
- If there are such PRs, call `ScheduleWakeup` with the prompt `/watch $ARGUMENTS`.
  Wait 270 seconds while CI is pending. Else wait 1200 seconds.
- If there are no such PRs, say that nothing is pending. Then stop.
- If the tool has no `ScheduleWakeup`, do one pass and stop.

When a state changed, print one digest line for each change. Use this form:
`<repo>#<pr> CI pending → red · <link>`. Then act on each change in this order:
1. CI is red: run section 3.
2. Review comments are open: run section 4.
3. A PR is green and approved: propose a merge. Wait for a yes.

After the first digest with a change, stop. Do not schedule another wakeup.
The user runs `/watch` again to watch more.

## 3. Red CI: diagnose, reproduce, fix, check

Work on one PR at a time. The current repo and branch must be those of the PR. If they are
not, say so and skip the fix.

1. Find what failed. Run `gh pr checks <pr> -R <owner>/<repo>`. Then run `gh run view <run> -R <owner>/<repo> --log-failed`.
   Read only the failed steps.
2. Name each failure: the job, the step, and the test or rule.
3. If the cause is the infrastructure, say so. Examples are a dead runner, a registry
   timeout or an expired credential. Do not write a code fix for it.
4. Reproduce the failure before you change anything. Map the failed CI step to its
   command in `.agentic/harness.yml`. Run it. Make sure that you see the same failure.
5. If the command passes locally, find the difference in the environment. Check these causes:
   - a different language version
   - a missing environment variable
   - test order or shared state
   - a different timezone or locale
   - a dependency that the lockfile resolves differently
   - a file that exists locally but is not committed
6. Name the cause. If the fix belongs in the CI configuration, say so and stop.
7. Fix the real cause. Do at most three rounds. Run the reproduced command after each round.
8. Never weaken a test or silence a lint rule. Keep the change to the failure.
9. Run `/check`. For an environment cause, say why CI will now agree with the local run.
   Examples are the same version pin, the same seed or the committed file.
10. Unless `/flow` runs this section, commit with `/commit`. Then go to section 5.

A failure that you cannot reproduce is a finding. Report the difference in the environment.
Do not patch on a guess. A job re-run is an outbound action. Ask before you re-run a job.

## 4. Review comments: triage, confirm, apply

Work on one PR at a time. The current repo and branch must be those of the PR. If they are
not, say so and skip the edits. Pass `-R <owner>/<repo>` to each `gh` command.

1. Collect the feedback:
   - Reviews and top-level comments: `gh pr view <pr> -R <owner>/<repo> --json reviews,comments`.
   - Inline comments: `gh api repos/<owner>/<repo>/pulls/<pr>/comments`.
     Each one has a path, a line, a body and a diff hunk.
2. Ignore resolved threads and outdated threads. Ignore bot comments and your own comments.
3. Make a checklist of the actionable items. Tag each item with `file:line` and the request.
4. Sort the items into three groups:
   - clear changes
   - questions and ambiguous items
   - subjective or optional items
5. For each item, write the change that you plan. If you disagree, write why.
6. Show the plan. **Do not edit anything yet.** Get an explicit yes before you change code.
7. The user can drop items, add detail or change your call. Use AskUserQuestion for an
   ambiguous item or an item that you disagree with.
8. Make each change that the user confirmed. Match the style of the code around it.
9. Show a short summary and the diff.
10. Run `/check`. A comment is not addressed until the checks ran. If they fail, fix the
    failure, or report it and stop.
11. Unless `/flow` runs this section, commit with `/commit`. Make one focused commit, or a few logical ones.
12. Give each comment a status: done, deferred with a reason, or discussed.
    Never drop a comment silently.

Sometimes `/flow` runs this section after a yes at its re-entry front gate in this turn.
That yes confirmed the plan. Do not ask again. A `TASK.md` alone never counts as a yes.

Do not post to the PR unless the user asks for it in this session. For a reply or a
summary comment, propose the exact text. Get a yes. Then run `gh pr comment <pr> -R <owner>/<repo> --body ...`.
Never post before the push. Resolve threads through the GraphQL API only if the user asks.

Inside a `/flow` task, do not post. Put each reply text in the triage plan. `/flow` posts them
after its push.

## 5. Propose the push

When `/flow` runs section 3 or 4, skip this proposal and stop before the `/commit` step.
`/flow` runs the check, the review and the commit. Then it pushes per its gate mode, or
proposes the push at its end gate.

Otherwise, show the branch and the new commits. Ask for an explicit yes. Push to the PR branch
only after the yes. If the user says no, keep the commits local and say so.
In Claude, with `push: direct`, a feature branch push that the user asked for needs no second yes.
Run each push alone as `git push -u <remote> <branch>`, with no pipe and no redirect.

The `guard-outbound` hook also stops a push or a post for a prompt. That prompt is a backstop.
It is not a yes that you already have.

## 6. Report

Print the last table. Then list what you fixed and committed, the status of each comment,
and what waits for a yes.

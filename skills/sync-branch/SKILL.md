---
name: sync-branch
description: Bring the current branch up to date with the default branch — fetch, rebase, resolve conflicts with confirmation, then re-run the project's checks. Use when a branch has fallen behind, before opening or updating a PR, or when the user asks to rebase, sync, or update the branch.
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git fetch:*), Bash(git merge-base:*), Bash(git rebase:*), Bash(git stash:*), Bash(git add:*), Bash(git show:*), Read, Edit, Write, Grep, Glob, AskUserQuestion
---

# sync-branch

Bring a branch up to its base. Do not lose work. Do not push.

## 1. Establish the ground

- Find the repo root and the current branch.
  Find the default branch from the remote head. If that fails, use `main`. If that fails, use `master`.
- If the current branch *is* the default branch, refuse to run. Say so.
- Inspect the working tree. If it is dirty, offer to stash first and restore the stash afterwards. Never discard anything.
- Fetch. Then show the commits that will arrive. The user sees the scope before anything moves.

## 2. Rebase

Rebase onto the remote default branch. Report how many commits the rebase replays.

## 3. Conflicts — one file at a time, with confirmation

For each conflicted file, do these steps:
- Show the hunks that conflict.
- Explain what each side did.
- Propose a resolution. Say which side it favours and why.
- **Get an explicit yes before you write it.**

Never guess on business logic, migrations, lockfiles, or anything whose intent you cannot read.

The user can stop at any point. Then abort the rebase. If there was a stash, restore it. Leave the branch exactly as you found it.

## 4. Verify

When the rebase finishes, restore the stash if there is one. Then run `/check`. A
rebase that compiles is not a rebase that works.

## 5. Report

Tell the user these facts:
- What the rebase replayed.
- Which files conflicted, and how you resolved each one.
- Whether the checks passed.
- The branch has **not** been pushed.

If the branch was already pushed, say that the remote now needs a force-with-lease push. This push is a separate confirmed step.
Run a plain push alone as `git push -u <remote> <branch>`, with no pipe and no redirect. A force push always asks.

## Notes
- Never force-push here. The guard refuses a force-push to the default branch. Any push asks first.
  One exception, in Claude only: with `push: direct`, a plain feature branch push that the user asked for needs no second yes.
- Prefer rebase. If this project's history shows merge commits on feature branches, use merge instead. Say why.

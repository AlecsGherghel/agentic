---
name: sync-branch
description: Bring the current branch up to date with the default branch — fetch, rebase, resolve conflicts with confirmation, then re-run the project's checks. Use when a branch has fallen behind, before opening or updating a PR, or when the user asks to rebase, sync, or update the branch.
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git fetch:*), Bash(git merge-base:*), Bash(git rebase:*), Bash(git stash:*), Bash(git add:*), Bash(git show:*), Read, Edit, Write, Grep, Glob, AskUserQuestion
---

# sync-branch

Catch a branch up to its base without losing work and without pushing.

## 1. Establish the ground

- Repo root, current branch, and the default branch from the remote head, else
  `main`, else `master`.
- Refuse to run when the current branch *is* the default branch. Say so.
- Check the working tree. If it is dirty, offer to stash first and restore
  afterwards. Never discard anything.
- Fetch, then show the commits that are about to arrive so the user sees the
  scope before anything moves.

## 2. Rebase

Rebase onto the remote default branch, and report how many commits are being
replayed.

## 3. Conflicts — one file at a time, with confirmation

For each conflicted file: show the conflicting hunks, explain what each side
was doing, propose a resolution, and say which side it favours and why. **Get
an explicit yes before writing it.** Never guess on business logic, migrations,
lockfiles, or anything whose intent you cannot read.

The user may stop at any point. Then abort the rebase, restore the stash if
there was one, and leave the branch exactly as you found it.

## 4. Verify

Once the rebase finishes, restore the stash if needed and run `/check`. A
rebase that compiles is not a rebase that works.

## 5. Report

Say what was replayed, which files conflicted and how each was resolved,
whether the checks passed, and that the branch has **not** been pushed. If the
branch was already pushed, mention that updating the remote now needs a
force-with-lease push, which is a separate confirmed step.

## Notes
- Never force-push here. The guard refuses force-pushing the default branch,
  and any push asks first.
- Prefer rebase, but if this project's history shows merge commits on feature
  branches, follow that instead and say why.

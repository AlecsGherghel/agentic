---
name: commit
description: Commit staged work using this repo's conventions — issue key from the branch or config, no attribution trailers — refusing when checks are red unless explicitly overridden. Use when the user asks to commit, or when another skill such as /create-pr or /watch commits on the user's behalf.
argument-hint: "[--wip] [short summary]"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git add:*), Bash(git commit:*), Read, Grep, Glob, AskUserQuestion
---

# commit

Make one clean commit that follows this repo's rules.

## 0. Inputs

Arguments: $ARGUMENTS

`--wip` lets you commit when checks fail or have not run. Any other text is the
human summary. If there is no summary, derive it from the diff.

## 1. Read the conventions

In order of authority:
1. `<repo-root>/.agentic/create-pr.local.yml` — message format and issue-key
   rules.
2. `<repo-root>/.agentic/harness.yml` and `.agentic/context.md`.
3. The last twenty subjects in the log. Match what is actually there, never for body length.

## 2. Derive the issue key

Take the key from the branch name with the configured pattern. If that fails, take it from the context file. If that fails, ask the user.

**Never invent a key.** If the repo needs a key and none exists, stop and ask.

## 3. Check before committing

Unless the user passed `--wip`, use this rule. If `/check` already passed in this session, proceed.
If `/check` has not run, run the quick check. If it fails, do not commit. Report the failure and let the user decide.
Under an open `/flow` task, the commit gate needs a passed `agentic check full` and a spawned `reviewer`
after the last implement line. Run `/check` and `/review` first.

With `--wip`, commit anyway. Say plainly in the report that you skipped the checks.

## 4. Stage deliberately

Commit what the user already staged. If nothing is staged, list the changed files. Ask which files belong in this commit.
If you stage all files, tell the user.
Before you commit, scan the diff for secrets and stray debug output.

## 5. Write the message

- Write the subject in the configured format. Use the imperative. Use 72 characters at most.
  Include the issue key when the repo uses one.
- Write a subject only, with no body. `guard-git` refuses a longer message.
- Add no attribution trailers of any kind. The git guard refuses them and the
  installer hides them at source.

Show the message. Then commit. Make one logical change in each commit.
If the diff covers two unrelated things, split it.

## 6. Report

Print the subject and the short hash of the new commit. Say what you staged.
Say if the checks passed, did not run, or failed.

Do not push. A push is always a separate, confirmed step.

## Notes
- A commit is cheap to amend before a push and expensive after it. Commit early. Do not make one giant commit.

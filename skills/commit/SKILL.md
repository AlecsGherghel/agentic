---
name: commit
description: Commit staged work using this repo's conventions — issue key from the branch or config, no attribution trailers — refusing when checks are red unless explicitly overridden. Use when the user asks to commit, or when another skill such as /create-pr or /address-review commits on the user's behalf.
argument-hint: "[--wip] [short summary]"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git add:*), Bash(git commit:*), Read, Grep, Glob, AskUserQuestion
---

# commit

Make one clean commit that follows this repo's rules.

## 0. Inputs

Arguments: $ARGUMENTS

`--wip` allows committing with failing or unrun checks. Any other text is the
human summary; without one, derive it from the diff.

## 1. Read the conventions

In order of authority:
1. `<repo-root>/.agentic/create-pr.local.yml` — message format and issue-key
   rules.
2. `<repo-root>/.agentic/harness.yml` and `.agentic/context.md`.
3. The last twenty subjects in the log. Match what is actually there, never for body length.

## 2. Derive the issue key

From the branch name by the configured pattern, else from the context file,
else ask. **Never invent one.** If the repo requires a key and none exists,
stop and ask.

## 3. Check before committing

Unless `--wip` was passed: if `/check` already passed in this session, proceed.
If it has not run, run the quick check. If it fails, do not commit — report and
let the user decide. With `--wip`, commit anyway and say plainly in the report
that checks were skipped.

## 4. Stage deliberately

Commit what is already staged. If nothing is staged, show the changed files and
confirm which belong in this commit. Never stage everything without saying so.
Scan the diff for secrets and stray debug output before committing.

## 5. Write the message

- Subject in the configured format, imperative, at most 72 characters,
  carrying the issue key when the repo uses one.
- Subject only, no body; `guard-git` refuses a longer message.
- No attribution trailers of any kind. The git guard refuses them and the
  installer hides them at source.

Show the message, then commit. One logical change per commit; split when the
diff covers two unrelated things.

## 6. Report

Print the resulting subject and short hash, what was staged, and whether checks
passed, were skipped, or failed. Do not push — that is always a separate,
confirmed step.

## Notes
- A commit is cheap to amend before pushing and expensive afterwards. Prefer
  committing early over one giant commit.

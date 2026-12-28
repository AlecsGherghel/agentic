---
name: harness
description: Show the gate and evidence settings of each registered project in one table, ask the owner what to change in plain words, write the change with agentic config, and print the agentic trust command that puts it in force. Use when the user asks how autonomous the agent is in a project, wants the agent to ask less or more before a push or a PR, wants a failed check or review to stop a commit, or asks to see or change harness.yml gates, evidence or levels.
allowed-tools: Bash(agentic config:*), Bash(bin/agentic config:*), AskUserQuestion
---

# harness

Show the settings that decide when the agent asks and what stops a commit. Change them only
through `agentic config`. The user puts a change in force with `agentic trust`.

Two settings exist in each `.agentic/harness.yml`:
- `gates:` answers "must the agent get my yes before it sends work out". It covers a push and a PR.
- `evidence:` answers "does a failed quality test stop the agent or only write a log line".

## 1. Show the table

Run `agentic config`. Use `bin/agentic config` when the repo root has it. Show the table as it
is. Then say in one line which projects have a warning or a `pending` value.

The `level` column is what the hooks obey now. It comes from the trusted copy.

## 2. Ask what to change

Ask with AskUserQuestion which project to change. Then ask for the level, with these choices
in these words:

1. Ask me for everything, and only log quality faults.
2. Ask me for everything, and stop bad commits.
3. Send approved work with no yes when the evidence is clean.

- At level 3, the user's go on a `/flow` brief covers the push and the PR of that task. A hook records it.
- At level 3, one miss of the evidence gives the ask again. A merge and a message always ask.
- Before level 3, tell the user each warning of that project from the table. A refused
  or absent `check.full` makes the level do nothing: each push still asks.
- Offer a single key only when the user asks for a mix: `push=` (`ask|task|direct`), `pr=` (`ask|task|direct`),
  `check=`, `review=`, `measures=` (`observe|enforce`).
- `push=direct` is for a user who wants a push of a feature branch with no `/flow` task to need no
  second yes. Say what it checks: the full check passed, no test is weaker, and no commit touches a risk file.
  Say what it does not check: no reviewer reads the change, and its size has no limit. No level sets it.
  Do not offer it for a project that deploys its feature branches.
- `pr=direct` is for a user who wants a PR of a pushed feature branch with no `/flow` task to need no
  second yes. It checks the same as `push=direct`, for all commits of the PR. The branch must be on the remote at `HEAD`.
  It has the same limits: no reviewer reads the change, and its size has no limit. No level sets it.
- `default=gate` lets a push of the default branch go through the evidence gate. With `ask`, that
  push always asks. A level does not change it. Offer it only for a repo that commits to the default branch.

## 3. Write the change

Run `agentic config <project> level=<n>`, alone. Use the path of the project when two projects
share a name. Show the output. Repeat steps 2 and 3 for each more project.

## 4. End with the trust command

Print the `agentic trust <path>` line of each write, each in its own code block. Say that
nothing changed until the user runs it, and that it shows the diff first.

## Never

- Never run `agentic trust`. The user's own run is the approval.
- Never write or edit a file under `~/.agentic/trusted/`.
- Never edit `harness.yml` or a `.claude/settings*.json` yourself. `agentic config` is the one writer here.
- Never raise a level that the user did not select.

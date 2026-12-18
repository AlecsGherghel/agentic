---
name: review
description: Review a pull request or the current branch against this project's own invariants, then general correctness, tests, and code that should not exist, and report severity-bucketed findings with file:line anchors. Checks each file against its language sheets as well as its neighbours. With `repo` or a path, audit existing code the same way. Read-only on code — never edits, comments, or pushes; on your own branch it prints one line, and under an open task it writes `.docs/<KEY>/REVIEW.md`, the numbered record of findings; on a teammate's PR it prints a short summary and line comments ready to post. Use when asked to review a PR, check a branch before opening one, give feedback on proposed changes, audit a codebase, or find bloat and dead code.
argument-hint: "[PR number or URL, a branch, `repo`, or a path] (defaults to the current branch)"
allowed-tools: Bash(gh pr view:*), Bash(gh pr diff:*), Bash(gh api user:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git status:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git merge-base:*), Read, Grep, Glob, Agent, AskUserQuestion, Write
---

# review

Review the change the way a careful colleague would. Ground it in this codebase. Verify each
finding before you state it. Say what you did not cover.

**Read-only on code.** Do not edit, commit, comment on a PR or push. The one file this skill
writes is `.docs/<KEY>/REVIEW.md` (step 5). A fix and a posted review are separate requests.

The method lives once, in the `reviewer` agent's definition. That is `agents/reviewer.md` beside
this tool's `skills/` directory (`~/.claude/agents/reviewer.md`, `~/.codex/agents/reviewer.md`).
This skill gathers the change and routes it to that method. Then it merges, records and reports.

## 0. Inputs

Arguments: $ARGUMENTS — a PR number or URL, a branch name, `repo`, a path, or nothing.

- Nothing → the PR for the current branch, else the diff against the default branch.
- `repo` or an existing path → audit mode. Review that code as it stands, with no diff. Follow
  **Audit mode** below in place of step 1.
- If you cannot resolve a PR, say so and ask. Never review a guess.
- A re-review needs an open `.docs/<KEY>/TASK.md` with the current `branch:`. Its Log's last
  `implement` line, not counting `implement — done`, must be a fix round. Then:
  - Review the branch diff. Focus on the files of the open findings.
  - Also focus on each file that changed after REVIEW.md (newer mtime).
  - Add new findings only in those files. Mark each prior finding `resolved` or `open` under its number.
- Otherwise, review the full scope you were given: the branch diff, or the delta on a more-work pass.

Then select the mode:
- **Self mode**: under `/flow`, on a branch with no PR, or on a PR that the git user wrote.
- **Teammate mode**: on a PR that another person wrote. Read `author.login` from
  `gh pr view --json author`. Compare it with `gh api user --jq .login`.
- Audit mode keeps its own report (step 6).

## 1. Gather the change

- With a PR, read the PR metadata and its diff.
- With no PR, read `git diff` against the merge base with the default branch.
- Read the commit subjects. They show the intended shape of the work.
- Run `git diff --numstat <merge-base>`. The file count and the changed lines decide the route
  in step 3. Count the adds plus the deletes in every file.

### Audit mode

- Map the code before you judge it. Read the README, the build and deploy config, the
  dependency list, the entry points and the tests.
- Entry points are main, routes, handlers, jobs and CLI commands.
- State the load that you assume: one person with a script, or many users and processes at once.
  Judge scale against that load.
- Trace the main flows from end to end. Find where data comes in, where it goes and what goes out.
  Read those paths fully.
- In a big tree, go deep where a mistake costs most. Do not go file by file. Say which parts you
  did not read.
- The intent check of the method becomes this question: does the code do what the README says?

## 2. Ground

- Read the two grounding paths. One is `.agentic/context.md` and its **Review invariants**. The
  other is the path in `review:` of `.agentic/harness.yml`, when it is set.
- They outrank generic advice. If neither exists, say so once and review on general grounds.
  Offer `/init-context` to record them.
- Load the language sheets, `references/<lang>.md` in this skill's directory, by the extensions
  in the diff: `.sh .bash` → bash; `.py` → python; `.js .mjs .cjs .jsx .ts .tsx` → javascript;
  `.go` → go.
- For any other extension, there is no sheet. Use general knowledge. The `Sheets:` line says
  `none for .<ext>`.
- Read `flow.models` from `.agentic/harness.yml`. When the project sets `scout`, `reviewer` or
  `reviewer_high`, use them. Otherwise you select each model: no `model` for the default of the
  `reviewer` definition, a stronger model for a risk area, a cheaper model for a map.

## 3. Route

The reviewer prompt has these parts, and nothing else:
- the scope: a base ref for `git diff`, or the files of the area and its dependents outside the diff
- the two grounding paths
- the sheet paths for its languages
- on a re-review, the prior findings from REVIEW.md and the focus files
- on a narrow review, the words "narrow review from tree <hash>", with the hash that the commit
  gate names
- the words "report in the record grammar"

Give it no steps and no checklist. Its definition is the method.

- With no `Agent` tool (Codex), in or outside `/flow`, read `agents/reviewer.md`. Follow it
  yourself, area by area when the diff is wide.
- **Not wide** (8 files or fewer and 400 changed lines or fewer) → spawn one `reviewer` with
  that prompt. Use a stronger model when any one file is in a risk area, because an error
  there costs most.
- Under `/flow`, always spawn the reviewer. The driver never reviews a diff that it wrote while
  it can spawn a reviewer. The commit gate counts only a spawned `reviewer`, not a load of this skill.
- A hook writes a `review` record for the tree from the reply of each reviewer. Spawn a new
  reviewer each time, and never resume one. Do not edit a file while a reviewer runs, or the run
  gives no record.
- After a clean review and a later edit, the commit gate names the clean tree. Then spawn one
  reviewer for a narrow review. A cheaper model can do it.
- **Wide** (more than 8 files or more than 400 changed lines) → spawn the built-in `Explore` agent
  as a scout. It maps the diff into areas by concern, with the risk areas first.
- The risk areas, in order, are access control and tenancy, money, migrations and data, guards and
  hooks, and parsers. All other areas are low risk.
- Each area has its files, one line about why, and its dependents outside the diff.
- Use a stronger model for the `reviewer` of each risk area. Use the default for the low-risk
  areas.
- Then spawn one `reviewer` for each area. Spawn 3 at most in each message, and the rest in the
  next one. Audit mode takes its areas from its map in the same way.

## 4. Merge

- Dedupe by `path:line`. Keep the highest severity.
- Number the findings in severity order, blocking first. Prior numbers stay. New findings take
  the next numbers.
- The verdict is the worst of the parts. Lean is the sum. Invariants and Not covered are unions.

## 5. Record

In self mode with an open TASK.md whose `branch:` is the current branch, write the whole file `.docs/<KEY>/REVIEW.md` in this grammar.
`<KEY>` is the key of that task. With no open task, write no file. A file there would keep stale
statuses and could go into a commit. Teammate mode and audit mode write no file.

```
# Review — <KEY> · round <R> · <ISO>
Scope: <branch diff vs <base>: N files +A −D | re-review of round R-1: focus <files> | audit <path>>
Invariants: <each invariant the diff touches: "<short name> — held" or "<short name> — #n"; "none recorded" when neither file exists>
Sheets: <languages whose sheet was loaded; "none for .<ext>" for the rest>
Verdict: <Approve | Approve with comments | Request changes> — blocking B · should-fix S · nits N · questions Q · Lean: -L lines possible
Not covered: <files skipped, behaviour not verifiable without running; or "nothing">

- 1. blocking · open · `path:line` — what is wrong → why it matters → smallest fix
- 2. should-fix · resolved · `path:line` — …
- 3. nit · declined · `path:line` — … (declined: <reason>)
- 4. question · open · `path:line` — …
```

- The severity is exactly `blocking`, `should-fix`, `nit` or `question`.
- The status is exactly `open`, `resolved` or `declined`. The separator is ` · `.
- If REVIEW.md exists, the new file is round R+1. Keep every prior finding under its number.
  Carry its status, or update the status on a re-review.
- The driver that runs `/review` writes the file. A reviewer never writes it. An implementer never writes it.
- A `declined` finding carries its reason.
  - For a Blocking finding, decline only on the user's word, and never at `review: enforce`.
  - For a should-fix or a nit, use the reason the implementer left in its status log.
- `guard-git` refuses a commit while the file holds a `blocking · open` finding and `flow.stages` includes `review`.
  A `declined` finding passes.
- With `evidence.review: enforce`, `guard-git` reads the `review` record of the tree and not this file.
  Then an open should-fix finding and a declined Blocking finding also refuse the commit. A declined should-fix passes.

## 6. Report

**Self mode.** With an open task, print one line, and nothing more:

```
Review: <Verdict> — blocking B · should-fix S · nits N · questions Q → .docs/<KEY>/REVIEW.md
```

The findings, the Scope, Invariants, Sheets and Not covered lines stay in REVIEW.md. The user
reads them there and can say "fix 2 and 5".

With no open task, print the same line without the arrow and the path. Then print the numbered
findings in the record grammar. Leave out the Scope, Invariants, Sheets and Not covered lines.

**Teammate mode.** Write to the author as a colleague. Explain why, and suggest a change. Do not
give orders. Use no record grammar, no numbers and no severity words.

```
## PR #<n> — <title>
<two or three sentences: what the change does well, what to change before merge, the verdict in plain words>

`path:line`
<the comment text, ready to post as it is>

`path:line`
<the comment text>
```

- Show 5 comments at most. Put the comments that block the merge first.
- Show 2 nits at most, inside the 5. Start each with `nit:`. Drop the rest without a count.
- Show a question only when you cannot understand the code without the answer.
- If the change is clean, say so in one sentence and show no comments.
- With AskUserQuestion, print only the summary. Then ask about each comment in turn: keep, change or drop.
  Put its `path:line` and text in the question. Without AskUserQuestion, print the report above.
- List the kept comments at the end. Do not post them. Posting is a separate request.

**Audit mode.** Use this report:

```
## Audit — <path or repo>
<what the code does, and the load you assumed>

### Blocking
- 1. `path:line` — what is wrong → why it matters → suggested fix

### Should fix
### Nits
### Questions

### Verdict
<healthy | what to fix first>
```

- Omit empty buckets. Give each finding a number and a `file:line`.
- Report 20 findings at most, the most important first. Say how many smaller ones you left out.

In every mode, do not invent findings.

## Notes
- Severity is blast radius: cross-tenant exposure, money errors, and data loss outrank style
  every time.
- A confident false positive costs more than a missed nit.
- `/create-pr` runs this before its push gate. It shows the one line, and the findings when no file is written.

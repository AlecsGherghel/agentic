---
name: create-pr
description: Create a pull request following this project's conventions — issue key in commit messages and PR title/body templates. On first use in a repo it asks a few setup questions and saves the answers (gitignored); after that it runs from saved config.
argument-hint: "[--reconfigure] [short summary of the change]"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git symbolic-ref:*), Bash(git remote:*), Bash(git add:*), Bash(git commit:*), Bash(gh pr view:*), Bash(gh repo view:*), Bash(mkdir:*), Bash(test:*), Bash(grep:*), Read, Write, Edit, AskUserQuestion
---

# create-pr

Create a pull request that follows the conventions of the current repository. Read the
config first. Then read the git state. Then act.

## 0. Inputs

Arguments: $ARGUMENTS

- If the arguments contain `--reconfigure`, go to **Configure** (section 2). Write the repo
  config again. Then continue.
- Otherwise treat any text as the human summary of the change (used in the
  commit/PR title). If absent, infer a concise summary from the diff.

## 1. Load configuration

Config files are YAML:
- Repo config: `<repo-root>/.agentic/create-pr.local.yml`
  (find the root with `git rev-parse --show-toplevel`).
- Global defaults: `~/.agentic/create-pr.defaults.yml`.

Read the repo config if it exists. If it does **not** exist, run **Configure**
(section 2) first. Then continue with the new values.

## 2. Configure (first run, or `--reconfigure`)

Read the global defaults file if it exists. Also read `.agentic/context.md` (from
`/init-context`) and a tracked `AGENTS.md` at the repo root. Look for a Conventions section.
It can give the commit format, the issue-key rules, the branch names or the PR process.
Fill in those values, and do not ask for them. If the two files disagree, `.agentic/context.md`
wins. It is the locally verified one.

Ask the user (with AskUserQuestion) only for the values that are still missing. With no
defaults and no such files, ask the full set. Collect these values:

- **issue_key.source** — `branch` (extract from the branch name) or `prompt`
  (ask each time).
- **issue_key.pattern** — regex to extract the key, e.g. `([A-Z]+-[0-9]+)`.
- **issue_key.required** — must a key be present?
- **commit.include_issue_key** — must the key appear in every commit subject?
- **commit.format** — template, e.g. `{key}: {summary}`.
- **pr.base_branch** — target branch, or `auto` for the remote's default branch.
- **pr.title_format** — e.g. `{key} {summary}`.
- **pr.body_template** — markdown with `{summary}` / `{changes}` placeholders.
- **pr.draft**, **pr.labels**, **pr.reviewers**.
- **push**, **remote** (default `origin`), **tool** (`gh` | `glab` | `none`).

Then:
1. Write the answers to `<repo-root>/.agentic/create-pr.local.yml`. Use the structure of the
   defaults template. Create `.agentic/` if it does not exist.
2. Keep the file out of version control. Do **not** edit tracked files. Make sure that
   `<repo-root>/.git/info/exclude` holds `/.agentic/*.local.*`. Append it only if it is missing.
3. Offer to save the non-repo-specific answers (e.g. `commit.format`,
   `pr.body_template`) to
   `~/.agentic/create-pr.defaults.yml` so future repos inherit them.

## 3. Inspect repository state

Use git to gather:
- repo root, current branch, and the remote default branch (for
  `base_branch: auto`, read `git symbolic-ref refs/remotes/<remote>/HEAD` or
  `git remote show <remote>`).
- the status of the work tree (staged / unstaged / untracked).
- the commits on this branch that are ahead of the base branch.

Derive the **issue key**:
- `source: branch` → apply `issue_key.pattern` to the branch name.
- `source: prompt` → ask the user.
- If `required` is true and you find no key, stop and ask the user for one.
  Never invent a key.

Under `/flow`, the base is the one its end gate named.

## 4. Pre-flight: check and review before anything is committed

In this order:

1. Run `/check`. If it fails, stop and show the failure. Do not commit or open a PR
   on a red tree unless the user says so.
2. Run `/review` on the diff. Show only its one-line result. With no open task, `/review`
   writes no `REVIEW.md`. Then also show the findings that it prints.
3. If the line counts a blocking or a should-fix finding, ask the user. They can fix the
   findings first or go on. Never open a PR over a blocking finding before the user answers.

If you skip a step, say so and give the reason.

When `/flow` runs this skill after its end-gate yes in this turn, skip this
section: check and review already ran.

## 4b. Commit

Under `/flow`, as above, skip this section when all changes have a commit.

- If you find uncommitted changes, commit them with `/commit`. Give it the summary.
  It applies `commit.format` and the issue key from this config.
- If commits ahead of base exist and `include_issue_key` is true, check each subject for the key.
- If a subject has no key, tell the user. Offer to amend the most recent commit.
  Do not rewrite shared history without confirmation.

## 5. Confirm, then push & open the PR

Before a step that leaves this machine, show a preview and get explicit permission.

**Always ask before a push, whatever the `push` value is.**

There are three exceptions, in Claude only, from `gates:` in the project's `harness.yml`:
- In a `/flow` task on this branch, the mode for the action (`push` or `pr`) can be `task`.
- With `push: direct`, a feature branch push that the user asked for needs no second yes.
- With `pr: direct`, a PR of a pushed feature branch that the user asked for needs no second yes.

Then do not ask for that action. Run the command, and let the hook decide. If the hook denies or asks, stop,
unless the reason says to run the plain command alone. The action waits for the `/flow` end gate, or for a yes.

The preview shows:
- the branch, the commits to push, and the target base branch.
- the PR title and body, plus draft / labels / reviewers.

`/flow` can run this skill after its end-gate yes in this turn. Then its report was the
preview, and the yes is the approval. Do not ask again. A `TASK.md` alone never counts as
approval.

Only after the user approves, or a gate mode covers the action:
- When `push` is true, push the branch to `remote`, setting upstream if needed.
  Run each push alone as `git push -u <remote> <branch>`, with no pipe and no redirect.
- Open the PR with the configured `tool`:
  - Write the body to `.docs/<KEY>/PR.md`, or `.docs/pr/PR.md` with no key. Git
    excludes `.docs/`, so the tree stays clean. A heredoc or `$(...)` in the command is a gate miss.
  - `gh` → `gh pr create --base <base> --title <title> --body-file <path>` plus
    `--draft` / `--label` / `--reviewer` as configured. Build the title from
    `pr.title_format` and the body from `pr.body_template`.
  - `glab` → the equivalent `glab mr create` flags.
  - `none` → print the exact title, body, and the command the user should run.
- Report the URL of the new PR/MR.
- When a `TASK.md` matches the current branch, read it again. Use Edit to set
  `pr: <full URL of the PR>`, `stage: in-pr` and `updated_at`. In Claude, a hook logs the stage change.
  In other tools, append `- <ISO> in-pr` to the Log.
  Never write it again whole.

If the user says no, stop. Do not push and do not open the PR. The commit stays local.

## Notes
- If the repo has its own PR template (`.github/pull_request_template.md`), use it for the
  body. A `pr.body_template` in the config wins over it.

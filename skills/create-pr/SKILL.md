---
name: create-pr
description: Create a pull request following this project's conventions — issue key in commit messages and PR title/body templates. On first use in a repo it asks a few setup questions and saves the answers (gitignored); after that it runs from saved config.
argument-hint: "[--reconfigure] [short summary of the change]"
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git show:*), Bash(git branch:*), Bash(git rev-parse:*), Bash(git symbolic-ref:*), Bash(git remote:*), Bash(git add:*), Bash(git commit:*), Bash(gh pr view:*), Bash(gh repo view:*), Bash(mkdir:*), Bash(test:*), Bash(grep:*), Read, Write, Edit, AskUserQuestion
---

# create-pr

Create a pull request that follows the conventions configured for the current
repository. Be efficient: read config, gather git state, then act.

## 0. Inputs

Arguments: $ARGUMENTS

- If the arguments contain `--reconfigure`, go to **Configure** (section 2) and
  rewrite the repo config, then continue.
- Otherwise treat any text as the human summary of the change (used in the
  commit/PR title). If absent, infer a concise summary from the diff.

## 1. Load configuration

Config files are YAML:
- Repo config: `<repo-root>/.agentic/create-pr.local.yml`
  (find the root with `git rev-parse --show-toplevel`).
- Global defaults: `~/.agentic/create-pr.defaults.yml`.

Read the repo config if it exists. If it does **not** exist, run **Configure**
(section 2) first, then continue with the values just collected.

## 2. Configure (first run, or `--reconfigure`)

Read the global defaults file if present. Also read `.agentic/context.md`
(written by `/init-context`) and any tracked `AGENTS.md` at the repo root for a
Conventions section documenting commit format, issue-key requirements, branch
naming, or PR process — pre-fill those values instead of asking; if both exist
and disagree, `.agentic/context.md` wins (it is the locally verified one).
Ask the user (via AskUserQuestion) only for the values still missing after
the defaults and those files; otherwise ask the full set. Values to collect:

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
1. Write the answers to `<repo-root>/.agentic/create-pr.local.yml`, mirroring the
   structure of the defaults template (create `.agentic/` if needed).
2. Keep it out of version control **without editing tracked files**: ensure
   `/.agentic/*.local.*` is present in `<repo-root>/.git/info/exclude` (append it
   only if missing).
3. Offer to save the non-repo-specific answers (e.g. `commit.format`,
   `pr.body_template`) to
   `~/.agentic/create-pr.defaults.yml` so future repos inherit them.

## 3. Inspect repository state

Use git to gather:
- repo root, current branch, and the remote default branch (for
  `base_branch: auto`, read `git symbolic-ref refs/remotes/<remote>/HEAD` or
  `git remote show <remote>`).
- working-tree status (staged / unstaged / untracked) and the commits on this
  branch that are ahead of the base branch.

Derive the **issue key**:
- `source: branch` → apply `issue_key.pattern` to the branch name.
- `source: prompt` → ask the user.
- If `required` is true and no key is found, stop and ask the user for one.
  Never invent a key.

Under `/flow`, the base is the one its end gate named.

## 4. Pre-flight: check and review before anything is committed

In this order:

1. Run `/check`. If it fails, stop and show the failure — do not commit or open
   a PR on a red tree unless the user explicitly says to.
2. Run `/review` on the diff. Show any **Blocking** and **Should fix**
   findings.
3. Ask whether to fix them first or proceed. Never quietly open a PR over a
   blocking finding you found yourself.

Say plainly if either step was skipped and why.

When `/flow` runs this skill after its end-gate yes in this turn, skip this
section: check and review already ran.

## 4b. Commit

Under `/flow`, as above, skip this section when nothing is uncommitted.

- If there are uncommitted changes, commit them with `/commit`, passing the
  summary. It applies `commit.format` and the issue key from this config.
- If commits already exist ahead of base and `include_issue_key` is true, verify
  each subject contains the key; if one is missing, tell the user. Offer to amend
  the most recent commit, but do not rewrite shared history without confirmation.

## 5. Confirm, then push & open the PR

Before any outward-facing step, show a preview and get explicit permission —
**always ask before pushing, regardless of the `push` setting**. Preview:
- the branch, the commit(s) to be pushed, and the target base branch;
- the PR title and body, plus draft / labels / reviewers.

When `/flow` runs this skill after its end-gate yes in this turn, that report
was the preview and the yes is the approval; do not ask again. A `TASK.md`
alone never counts as approval.

Only after the user approves:
- When `push` is true, push the branch to `remote`, setting upstream if needed.
- Open the PR with the configured `tool`:
  - `gh` → `gh pr create --base <base> --title <title> --body <body>` plus
    `--draft` / `--label` / `--reviewer` as configured. Build the title from
    `pr.title_format` and the body from `pr.body_template`.
  - `glab` → the equivalent `glab mr create` flags.
  - `none` → print the exact title, body, and the command the user should run.
- Report the resulting PR/MR URL.
- When a `TASK.md` matches the current branch, re-read it and use Edit to set
  `pr: <number>`, `stage: in-pr` and `updated_at` and append a Log line;
  never rewrite it whole.

If the user declines, stop without pushing or opening the PR; the commit stays local.

## Notes
- If the repo has its own PR template (`.github/pull_request_template.md`), prefer
  it for the body unless `pr.body_template` is explicitly set in config.

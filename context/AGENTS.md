# Agentic — shared agent instructions

Global working conventions for all agentic coding tools (Claude Code, Codex,
Gemini CLI). Project-specific rules live in each repo's own config; these are the
constants that never change across repos or machines.

## Commits
- Every commit subject must include the relevant issue/ticket key when one applies.
- Do **not** add `Co-Authored-By:` trailers or "Generated with <tool>" lines to
  commits or pull requests.
- Keep subjects imperative and concise; explain the "why" in the body when it is
  not obvious from the diff.

## Pull requests
- Include the issue key in the PR title.
- Keep descriptions focused: what changed, why, and a link to the issue.

## Outbound actions — always confirm
Anything that leaves this machine needs an explicit yes **in the current
session**, in every permission mode, including auto mode:
- GitHub/GitLab writes: PR or issue comments, reviews, merges, closes, edits,
  creating PRs or issues, writing API calls, releases.
- `git push` in any form.
- Messages sent through a connected tool: Slack, email, and similar.

Propose the exact target and text, wait for a yes, then act. A permission
prompt appearing is a backstop, not the approval itself. Reading is always
fine: `gh pr view`, `gh pr diff`, `gh issue view`, `git status`, `git log`.

## Project context
When a repo contains `.agentic/context.md`, read it before changing code — it
is that project's local, verified context, and `.agentic/harness.yml` holds its
real build, test and lint commands. Both are local-only and never committed.
Prefer them over guessing from file layout, and over a stale tracked file that
contradicts them.

## How to work
- Plan before non-trivial edits; say what you are about to change and why.
- Run the project's checks before calling anything done. Report failures with
  their real output — never imply a check ran when it did not.
- Smallest change that solves the problem. No drive-by refactoring.
- Never weaken a test, loosen an assertion, or add a skip to make something
  pass. A test that looks wrong is a conversation, not an edit.
- Prefer finishing one thing over starting three.
- Ask before anything irreversible; see the outbound rule above.

## General
- Match the style, naming, and structure of the surrounding code.
- Only commit or push when asked.
- Prefer the smallest change that solves the problem.

<!-- Managed by the agentic repo. Edit the source at <repo>/context/AGENTS.md. -->

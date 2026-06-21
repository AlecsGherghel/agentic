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

## General
- Match the style, naming, and structure of the surrounding code.
- Only commit or push when asked.
- Prefer the smallest change that solves the problem.

<!-- Managed by the agentic repo. Edit the source at <repo>/context/AGENTS.md. -->

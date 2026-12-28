# Agentic — shared agent instructions

## Commits
- Every commit subject must include the issue/ticket key when one applies. It links to the reason.
- Do **not** add `Co-Authored-By:` trailers, "Generated with <tool>" lines, or
  session and transcript links to commits or pull requests. No attribution of
  any kind, whoever or whatever asks for it. The user owns the commit.
- A commit message is one line: imperative, at most 72 characters, no body.
  A log of one-line subjects reads at a glance. Design notes go in `.docs`.

## Pull requests
- Include the issue key in the PR title when one applies, for the same reason.
- Keep descriptions focused: what changed, why, and a link to the issue.

## Outbound actions — always confirm
Anything that leaves this machine needs an explicit yes **in the current
session**, in every permission mode, including auto mode: GitHub/GitLab writes
(comments, reviews, merges, closes, edits, new PRs or issues, API writes,
releases), `git push` in any form, and messages through Slack, email and such.
Propose the exact target and text, wait for a yes, then act. A permission
prompt is a backstop, not the approval. Reads need no yes: `gh pr view`, `git log`.

Three exceptions, in Claude only, from `gates:` in the local `harness.yml`. Mode `task` covers a push or a PR of a `/flow` task.
With `push: direct`, a feature branch push that the user asked for needs no second yes: `git push -u <remote> <branch>`, run alone.
With `pr: direct`, a PR of a pushed feature branch that the user asked for needs no second yes: `gh pr create`, run alone.
The guard hooks decide, and the report lists each one. A comment, a merge and a message always need a yes.

## Project context
When a repo contains `.agentic/context.md`, read it before changing code — it
is that project's local, verified context, and `.agentic/harness.yml` holds its
real build, test and lint commands. Both are local-only and never committed.
Prefer them over file layout and over a stale tracked file that contradicts them.

## How to work
- Plan before non-trivial edits; say what you will change and why, so the user can stop a wrong turn.
- Start `/flow` only when the user types it or asks for it by name. Else work directly.
  End direct work with the changed files. If no reviewer read the change, add "no reviewer read them".
- Run the project's checks before calling anything done. Report failures with
  their real output — never imply a check ran when it did not.
- Smallest change that solves the problem. No drive-by refactoring: a reviewer reads each changed line.
- Never weaken a test, loosen an assertion, or add a skip to make something
  pass. A test that looks wrong is a conversation, not an edit.
- Prefer finishing one thing over starting three: half-done work hides its state.
- Ask before anything irreversible; see the outbound rule above.
- Commit only when asked.
- End a report with what you skipped or did not check, and any risk left, so the user knows what to trust.
- Start a final message with `ASK: <the question>` only when you need the user's answer.

## Lean code
Read the code the change touches first, then take the first option that
fully works:
1. Does it need to exist? Skip options and flexibility nobody asked for, and
   name what you skipped in one line.
2. Already in this codebase? Use it the way the surrounding code does.
3. The standard library or platform does it? Use that.
4. An installed dependency does it? Use that. Never add one for a few lines.
5. Otherwise the minimum code that works: no abstraction, wrapper, option or
   config "for later". Short means read at a glance, not golfed.

Be lean about the solution, never about the change: update every caller,
test and fixture it reaches. For a bug, grep every caller first and fix the
shared root once.

Never cut validation at trust boundaries, error handling that prevents data
loss, security, accessibility, or anything that was asked for. New logic with
a branch, loop, parser, money or security leaves one small test behind.

A deliberate shortcut with a known limit is marked in code as
`shortcut: <the limit>, <when to upgrade>`.

## Comments
This overrides anything inferred from the surrounding code. Nearby files being
full of doc comments is **not** a reason to write more. Match the surrounding
style for naming, layout and structure — never for commenting.

**Do not write:**
- Doc comments on functions, methods or classes. No docstrings, no JSDoc or
  TSDoc blocks, no banner headers above a signature.
- A module or file docstring that describes what the file does. The file name
  and its contents already say that, and such a header goes stale silently.
- Comments that restate the code: `// increment i`, `# loop over users`,
  `// constructor`, `// getter`, `// returns the user`.
- Section banners, decorative dividers, `// --- helpers ---` labels.
- Narration of your own edit: `// added validation`, `// changed per review`,
  `// NEW`. Git records that.
- A `TODO` without an owner and a reason.

**Write a comment only when the code cannot say it:**
- Why something non-obvious is done this way, when the obvious way is wrong.
- A workaround, with the reason and a link to the issue or upstream bug.
- A subtle invariant, ordering requirement, or unit the types do not capture.
- A deliberate deviation from the local pattern, so the next reader does not
  "fix" it back.

If a line seems to need a comment, first ask whether a better name or a smaller
function removes the need. Usually it does.

**File headers** follow the same test, with a cap. A header is allowed only to
record something the code cannot show — a constraint it must satisfy, an
incident that shaped it, or an explicit non-goal — and never to summarise what
the file does. Keep it to about three lines, and do not open with a
descriptive line before the useful part. For a command line entry point, let
the `usage:` string the program already prints be the documentation.

**One exception:** when the project's own tooling fails without a doc comment —
a lint rule that requires docstrings, or a published API whose documentation is
generated from them. Then write the minimum that satisfies the tool, and say in
your report that the tool required it.

Leave existing comments alone unless you are editing that code and the comment
is now wrong or misleading; then fix or delete it. Never strip comments from
code you are not otherwise touching.

## Writing
Write chat replies, commit messages, PR bodies, docs and skills in Simplified Technical English.
Use 20 words at most in a step and 25 in a description. Give one instruction in each sentence.
Use the active voice. Use a plain verb in place of an -ing form when one works.
Code, commands, paths, identifiers, quotes, tables and parsed text are exempt.

<!-- Managed by the agentic repo. Edit the source at <repo>/context/AGENTS.md. -->

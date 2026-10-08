---
name: test
description: Add or extend tests covering the current diff, following the project's existing test conventions, then run only those tests. Use when new code lacks coverage, after a bug fix that needs a regression test, or when the user asks for tests for recent changes.
allowed-tools: Bash(git status:*), Bash(git diff:*), Bash(git log:*), Bash(git rev-parse:*), Bash(cat:*), Read, Edit, Write, Grep, Glob
---

# test

Cover what changed, in the project's own idiom rather than your own.

## 1. See what changed

Diff against the base branch, plus `git status` for uncommitted work. List the
behaviours the diff introduces or alters — branches, error paths, boundaries —
not the lines it touches.

## 2. Learn the local conventions first

Read two or three existing test files near the code you are covering, and copy
what they do: where test files live and how they are named, the framework and
assertion style, how fixtures or factories are built, and how the suite sets up
database, HTTP, or time.

`.agentic/harness.yml` gives the full-suite and single-test commands when it
exists.

## 3. Write the tests

- One behaviour per test, named so a failure reads as a sentence.
- Happy path first, then the edge and error paths the diff created.
- Prefer the project's factories over hand-built objects.
- Do not test the framework, and never assert merely that code ran.

## 4. Run only what you wrote

Use the single-test command from the harness config. Iterate until they pass.
If you change the code under test to make a new test pass, say so explicitly.

## 5. Report

Say which behaviours are now covered, in words, which remain uncovered and why,
and name the files you added or extended.

## Notes
- A test that cannot fail asserts nothing. Break the code briefly to confirm it
  fails, then restore.
- Run `/check` afterwards for the whole suite; this skill deliberately runs
  only what it wrote.

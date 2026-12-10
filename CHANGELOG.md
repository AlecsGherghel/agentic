# Changelog

Version rule:
- Major: changes how a session behaves, or what the user must do.
- Minor: adds a skill or a command.
- Patch: fixes a fault.

## v3.1.0
- The implementer runs `test.one`, `check.quick` and `check.full` on its own work. The check stage of `/flow` still runs after it.
- A scout and an implementer are a choice in `/flow`. The separate reviewer stays mandatory.
- `/flow` has no default track list and no default model table. `flow.tracks` and `flow.models` stay as project settings.
- The implementer has no reply limit of ten lines.
- Each rule in `/flow`, the agents and `context/AGENTS.md` has its reason.
- The reviewer has more read grants. The build fails on an agent grant of `git diff:*`, `git branch:*` or `find`.

## v3.0.0
- `python3` is a hard requirement. `jq` is optional.
- A guard that cannot parse its input asks or denies. It no longer lets the command through.
- The separator of `AGENTIC_CLAUDE_DIRS` is a colon, not a space.
- `agentic init`, `agentic update` and `agentic trust` write allow rules for the check and test commands into the project `.claude/settings.local.json`. The rules come from the trusted copy of `harness.yml`.
- The permission baseline allows `git add`, `git switch`, `git fetch`, `git merge-base` and `git stash list`.
- `guard-git` denies a forced `git switch` on a dirty tree. It asks on `git switch -C` and on a `git fetch` that is not plain.
- `guard-outbound` honours an allow rule when the last settings file is absent.
- Each hook ask goes into `~/.agentic/skill-runs.jsonl`. `agentic stats` prints a "Hook asks" table.
- Settings and JSONL writes are atomic. The formatter hook stays inside the project.
- Add CI on Ubuntu and macOS: the build, the suite, shellcheck, and one job with no `jq`.
- The README shows `/flow` as two top-down graphs.

## v2.0.2
- A final message starts with `ASK:` only when the session needs an answer from the user. `ASK: none` is gone.

## v2.0.1
- Add the `permission-mode` hook: the `/flow` brief shows the permission mode, not `unknown`.

## v2.0.0
- Each final message starts with `ASK: <what the session needs>`, or `ASK: none`. The `/flow` brief and report start with it.
- Add the `ask-status` hook: in Rex, a session shows its ask as a `blocked` status record until the next prompt.
- The hooks read a trusted copy of `.agentic/harness.yml`. Run `agentic trust` after a change to the file.
- Add `gates:` modes (`ask`, `task`, `off`) for push, PR and comment: `/flow` sends them in the run, and the report lists each one.

## v1.1.0
- Add `agentic release <version>`: tag HEAD, move `~/.agentic/release` to the tag, install from it.
- Add `agentic rollback [version]`: move `~/.agentic/release` to the version before, or to the one you name, and install from it.
- Add `agentic version`: print the live version. `agentic doctor` prints it on a `Version:` line.
- Add `install --dev`: link every config folder to the work tree for a test.
- Install links point at `~/.agentic/release` after the first release.

## v1.0.0
- The first stable version, commit `e1d0de6`.

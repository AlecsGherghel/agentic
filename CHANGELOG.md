# Changelog

Version rule:
- Major: changes how a session behaves, or what the user must do.
- Minor: adds a skill or a command.
- Patch: fixes a fault.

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

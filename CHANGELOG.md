# Changelog

Version rule:
- Major: changes how a session behaves, or what the user must do.
- Minor: adds a skill or a command.
- Patch: fixes a fault.

## v1.1.0 (not released yet)
- Add `agentic release <version>`: tag HEAD, move `~/.agentic/release` to the tag, install from it.
- Add `agentic rollback [version]`: move `~/.agentic/release` to the version before, or to the one you name, and install from it.
- Add `agentic version`: print the live version. `agentic doctor` prints it on a `Version:` line.
- Add `install --dev`: link every config folder to the work tree for a test.
- Install links point at `~/.agentic/release` after the first release.

## v1.0.0
- The first stable version, commit `e1d0de6`.

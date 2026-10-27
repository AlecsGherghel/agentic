# bash — practice checks
Flag where the new code departs from these even when the neighbour does the same; say so in
the finding. Style (naming, layout) is matched to the neighbour, not judged here.

## Errors and failure
- a script with neither `set -e` nor explicit status checks → `set -euo pipefail`; a hook that must fail open uses `set -uo pipefail` and checks statuses itself
- trusting `set -e` inside `$(…)`, `if`, `&&`/`||` lists or functions called from them → check the status explicitly; `-e` is suspended there
- a pipeline whose left side can fail under `set -o pipefail` → handle it; `grep -q` exits early and the writer's SIGPIPE fails the pipe
- `cmd | while read …` that sets variables → `while read …; done < <(cmd)`; the pipe runs the loop in a subshell and the values vanish
- `local x=$(cmd)` → `local x; x=$(cmd)`; `local` swallows the command's exit status

## Resources and I/O
- a fixed path in `/tmp` → `mktemp` (or `mktemp -d`) with `trap 'rm -rf "$tmp"' EXIT` set right after
- `read` without `-r`, or without `IFS=` when whitespace matters → `IFS= read -r line`
- `echo -e` or `echo` of data that may start with `-` → `printf '%s\n'`; `echo` flags differ across shells
- `sed -i` in a script that runs on macOS and Linux → write a temp file and `mv`; BSD needs `sed -i ''`, GNU rejects the separate `''`
- GNU-only flags (`sed -r`, `grep -P`, `date -d`, `awk` gensub) → POSIX forms or a checked fallback when the script runs on macOS

## Data and types
- an unquoted expansion (`$var`, `$(cmd)`, `$@`) → quote it: `"$var"`, `"$@"`; unquoted splits on IFS and globs
- a list held in a space-separated string → a bash array, expanded as `"${arr[@]}"`
- `[ … ]` with an unquoted operand, or where `=~` or a glob match is needed → `[[ … ]]`; quoted `[ ]` is fine
- backticks → `$(…)`; they nest and quote cleanly
- a variable assigned in a function without `local` → `local`, unless the function exists to set it for the caller

## Security
- `eval` of anything derived from input, arguments or files → parse with `jq` or `python3`, or a `case`
- JSON from stdin picked apart with `grep`/`sed`/`cut` → `jq -r '.field // empty'`
- a variable path in `rm -rf "$dir/"…` with no guard → `"${dir:?}"` so an empty value cannot hit `/`
- an argument passed to a command without `--` when it may start with `-` → put `--` before it

## Tooling
- `which` → `command -v`; `which` is external and its exit status is not portable
- a new script or hook that shellcheck flags → fix the warning or disable it inline with the reason

Sources: the language's own documentation and its standard linter (shellcheck, ruff, eslint/tsc, go vet); nothing project-specific lives here.

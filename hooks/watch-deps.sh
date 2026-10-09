#!/usr/bin/env bash
# Never blocks: a new dependency can be the right call. It asks for the reason
# while the agent still has the context to give one, once per dependency.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled watch-deps && exit 0

FILE="$(jqr '.tool_input.file_path')"
case "${FILE##*/}" in
  package.json|pyproject.toml|Cargo.toml|go.mod|Gemfile|requirements*.txt) ;;
  *) exit 0 ;;
esac
[ -f "$FILE" ] || exit 0
[ -z "${AGENTIC_NO_PYTHON:-}" ] && command -v python3 >/dev/null 2>&1 || exit 0
ROOT="$(git -C "${FILE%/*}" rev-parse --show-toplevel 2>/dev/null)"; [ -n "$ROOT" ] || exit 0

ADDED="$(python3 "$HOOK_DIR/_deps.py" "$ROOT" "$FILE" 2>/dev/null)"
if [ -n "$ADDED" ] && [ -n "$HOOK_SESSION" ]; then
  SEEN="$HOME/.agentic/sessions/$HOOK_SESSION.deps"
  mkdir -p "${SEEN%/*}"; touch "$SEEN"
  ADDED="$(printf '%s\n' "$ADDED" | grep -vxFf "$SEEN" || true)"
  [ -n "$ADDED" ] && printf '%s\n' "$ADDED" >> "$SEEN"
fi
[ -n "$ADDED" ] || exit 0

REL="$(printf '%s\n' "$ADDED" | head -1 | cut -f1)"
LIST="$(printf '%s\n' "$ADDED" | cut -f2 | paste -sd, - | sed 's/,/, /g')"
context "New dependency in $REL: $LIST. Lean code, rung 4: check whether the standard library, the platform, or an already-installed dependency does the job. Say in your reply why it is needed, or remove it." "PostToolUse"

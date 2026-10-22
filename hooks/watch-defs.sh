#!/usr/bin/env bash
# Never blocks: a near-duplicate can be deliberate. It asks once per name, and
# records removed definitions for on-stop's open-callers check.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled watch-defs && exit 0

FILE="$(jqr '.tool_input.file_path')"; [ -n "$FILE" ] || exit 0
[ -z "${AGENTIC_NO_PYTHON:-}" ] && command -v python3 >/dev/null 2>&1 || exit 0
[ -n "$HOOK_SESSION" ] || exit 0
ROOT="$(git -C "${FILE%/*}" rev-parse --show-toplevel 2>/dev/null)"; [ -n "$ROOT" ] || exit 0

MSG="$(printf '%s' "$HOOK_INPUT" | python3 "$HOOK_DIR/_defs.py" edit "$ROOT" "$HOME/.agentic/sessions/$HOOK_SESSION.json" 2>/dev/null)"
[ -n "$MSG" ] && context "$MSG" PostToolUse
exit 0

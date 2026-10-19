#!/usr/bin/env bash
# The only writer of TASK.md besides the driver: one >> append, never a rewrite.
# Runs after every skill in every repo, so it exits early.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled skill-run && exit 0

ROOT="$(repo_root)"; [ -n "$ROOT" ] || exit 0
ls "$ROOT"/.docs/*/TASK.md >/dev/null 2>&1 || exit 0

SKILL="$(jqr '.tool_input.skill')"; [ -n "$SKILL" ] || SKILL="$(jqr '.tool_input.name')"
SKILL="${SKILL#/}"; SKILL="${SKILL%%[[:space:]]*}"
[ -n "$SKILL" ] || exit 0

TARGET="$(task_for_branch "$ROOT")"
[ -n "$TARGET" ] || exit 0

NL=""; [ -s "$TARGET" ] && [ -n "$(tail -c 1 "$TARGET")" ] && NL=$'\n'
printf '%s- %s ran /%s\n' "$NL" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$SKILL" >> "$TARGET"
exit 0

#!/usr/bin/env bash
# The only writer of TASK.md besides the driver: one >> append, never a rewrite.
# Runs after every skill and agent spawn in every repo, so it exits early.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled skill-run && exit 0

ROOT="$(repo_root)"; [ -n "$ROOT" ] || exit 0
ls "$ROOT"/.docs/*/TASK.md >/dev/null 2>&1 || exit 0

if [ "$(jqr '.tool_name')" = Agent ]; then
  SUB="$(jqr '.tool_input.subagent_type')"; MODEL="$(jqr '.tool_input.model')"
  LINE="spawned ${SUB:-general-purpose}${MODEL:+ ($MODEL)}"
else
  SKILL="$(jqr '.tool_input.skill')"; [ -n "$SKILL" ] || SKILL="$(jqr '.tool_input.name')"
  SKILL="${SKILL#/}"; SKILL="${SKILL%%[[:space:]]*}"
  [ -n "$SKILL" ] || exit 0
  LINE="ran /$SKILL"
fi

TARGET="$(task_for_branch "$ROOT")"
[ -n "$TARGET" ] || exit 0

NL=""; [ -s "$TARGET" ] && [ -n "$(tail -c 1 "$TARGET")" ] && NL=$'\n'
printf '%s- %s %s\n' "$NL" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$LINE" >> "$TARGET"
exit 0

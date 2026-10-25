#!/usr/bin/env bash
# The only writer of TASK.md besides the driver: one >> append, never a rewrite.
# Runs after every skill, agent spawn and Bash call in every repo, so it exits early.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled skill-run && exit 0

ROOT="$(repo_root)"; [ -n "$ROOT" ] || exit 0
ls "$ROOT"/.docs/*/TASK.md >/dev/null 2>&1 || exit 0

case "$(jqr '.tool_name')" in
  Agent)
    SUB="$(jqr '.tool_input.subagent_type')"; MODEL="$(jqr '.tool_input.model')"
    LINES="spawned ${SUB:-general-purpose}${MODEL:+ ($MODEL)}" ;;
  Bash)
    # shortcut: a failed run is logged like a passing one, the payload has no exit code; upgrade when it does.
    # shortcut: a check run in another repo through cd or -C is logged here; upgrade by sharing the gate's target resolver.
    CMD="$(jqr '.tool_input.command')"; CMD="${CMD//$'\n'/ }"; CMD=" ${CMD//$'\t'/ } "; LINES=""
    for k in quick full; do
      c="$(harness_cmd "$ROOT" "$k")"; [ -n "$c" ] || continue
      case "$CMD" in *[\ \;\&\|\(/\>]"$c"[\ \;\&\|\)\>]*) LINES="$LINES${LINES:+
}ran check.$k" ;; esac
    done
    [ -n "$LINES" ] || exit 0 ;;
  *)
    SKILL="$(jqr '.tool_input.skill')"; [ -n "$SKILL" ] || SKILL="$(jqr '.tool_input.name')"
    SKILL="${SKILL#/}"; SKILL="${SKILL%%[[:space:]]*}"
    [ -n "$SKILL" ] || exit 0
    LINES="ran /$SKILL" ;;
esac

TARGET="$(task_for_branch "$ROOT")"
[ -n "$TARGET" ] || exit 0

NL=""; [ -s "$TARGET" ] && [ -n "$(tail -c 1 "$TARGET")" ] && NL=$'\n'
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
printf '%s%s\n' "$NL" "$(printf '%s\n' "$LINES" | sed "s/^/- $NOW /")" >> "$TARGET"
exit 0

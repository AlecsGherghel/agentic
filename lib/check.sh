#!/usr/bin/env bash
set -uo pipefail
case "${1:-full}" in quick|full) K="${1:-full}" ;; *) echo "usage: agentic check [quick|full]" >&2; exit 2 ;; esac
HERE="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$HERE/hooks/_common.sh" </dev/null
ROOT="$(repo_root)"; [ -n "$ROOT" ] || { echo "agentic check: not in a git repo" >&2; exit 2; }
CMD="$(harness_cmd "$ROOT" "$K")"
[ -n "$CMD" ] || { echo "agentic check: no check.$K in $(harness_file "$ROOT")" >&2; exit 2; }
TRUSTED=0; [ -n "$(trusted_harness "$ROOT")" ] && TRUSTED=1
[ "$TRUSTED" = 1 ] || [ "$(python3 "$HERE/hooks/_records.py" refuse "$CMD" 2>/dev/null)" != refused ] \
  || fault "the check runner refused the check command of an untrusted harness.yml"
exec python3 "$HERE/hooks/_records.py" check "$ROOT" "$K" "$CMD" "$TRUSTED" agentic

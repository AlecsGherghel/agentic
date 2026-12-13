#!/usr/bin/env bash
# The no-questions-mid-run rule lives here, not in the skill text: prose erodes, a deny does not.
# Only for a task this session advanced: one left mid-run by an earlier session must not silence this one.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled guard-ask && exit 0
need_payload guard-ask

ROOT="$(repo_root)"; [ -n "$ROOT" ] || exit 0
TASK="$(task_for_branch "$ROOT")"; [ -n "$TASK" ] || exit 0
STAGE="$(tfield stage "$TASK")"
case "$STAGE" in implementing|checked|reviewed) ;; *) exit 0 ;; esac

BASE="$HOME/.agentic/sessions/$HOOK_SESSION.json"; [ -f "$BASE" ] || exit 0
STARTED="$(sed -nE 's/.*"started": *([0-9]+).*/\1/p' "$BASE")"; [ -n "$STARTED" ] || exit 0
SINCE="$(date -u -r "$STARTED" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d "@$STARTED" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)"
[ "$(tfield updated_at "$TASK")" \< "$SINCE" ] && exit 0
deny "Task $(tfield key "$TASK") is mid-run (stage $STAGE): /flow asks nothing between the brief and the report. Take the plan's default, or record an Open item for REPORT.md. Outside a run, resume the task with /flow or set its stage to abandoned." mid-run

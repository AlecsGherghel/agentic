#!/usr/bin/env bash
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled on-stop && exit 0

# Detached with every stream closed, so a slow or broken index never holds the stop.
TRANSCRIPT="$(jqr '.transcript_path')"
[ -f "$TRANSCRIPT" ] && (node "$HOOK_DIR/../lib/sessions.mjs" index "$TRANSCRIPT" </dev/null >/dev/null 2>&1 &)

ACTIVE="$(jqr '.stop_hook_active')"
[ -n "$HOOK_SESSION" ] || exit 0
BASE="$HOME/.agentic/sessions/$HOOK_SESSION.json"
[ -f "$BASE" ] || exit 0

ROOT="$(repo_root)"
if command -v shasum >/dev/null 2>&1; then SHA="shasum -a 256"; else SHA="sha256sum"; fi
SIG=""
# The tree at this stop, however it was edited. Untracked files by size and
# mtime, not content: hashing them cost seconds on a large repo.
if [ "$ACTIVE" != true ] && [ -n "$ROOT" ] && { [ -d "$ROOT/.docs" ] || [ -d "$ROOT/.agentic" ] || [ -d "$(main_root "$ROOT")/.agentic" ]; }; then
  # No commits yet: diff HEAD fails, so staged and unstaged changes stand in for it.
  sig() { { git -C "$ROOT" rev-parse HEAD
    git -C "$ROOT" diff --no-ext-diff --no-textconv HEAD 2>/dev/null ||
      { git -C "$ROOT" diff --no-ext-diff --no-textconv --cached; git -C "$ROOT" diff --no-ext-diff --no-textconv; }
    git -C "$ROOT" ls-files -z --others --exclude-standard | python3 -I -c 'import os, sys
root = os.fsencode(sys.argv[1])
for rel in sys.stdin.buffer.read().split(b"\0"):
    if rel and not rel.endswith(b"/"):
        try: st = os.stat(os.path.join(root, rel))
        except OSError: continue
        sys.stdout.buffer.write(rel + b" %d %d\n" % (st.st_size, st.st_mtime_ns))' "$ROOT"; } 2>/dev/null | $SHA | cut -d' ' -f1; }
  SIG="$(sig)"
fi
bset() { python3 -I -c 'import json,sys
sys.dont_write_bytecode=True; sys.path.insert(0, sys.argv[1])
from _atomic import write_json
p=sys.argv[2]
d=json.load(open(p, encoding="utf-8")); d[sys.argv[3]]=sys.argv[4]; write_json(p,d,ensure_ascii=False)' "$HOOK_DIR" "$BASE" "$1" "$2" 2>/dev/null || fault "the stop state was not written"; }
bseen() { grep -qF "\"$1\": " "$BASE" 2>/dev/null; }

# The runner gives a shell only to the command of the trusted copy, so an edit of an untrusted harness.yml
# cannot chain a command onto the check. It writes the check record with the real exit code.
# AGENTIC_STOP_CHECK_TIMEOUT exists for the smoke test only.
run_quick() { CLAUDE_CODE_SESSION_ID="$HOOK_SESSION" python3 "$HOOK_DIR/_records.py" check "$ROOT" quick "$1" \
  "$QT" on-stop "${AGENTIC_STOP_CHECK_TIMEOUT:-120}"; }

NOTICE=""; QOUT=""; QRC=0
HF="$([ -n "$ROOT" ] && harness_file "$ROOT")"
if [ "$ACTIVE" = true ]; then :
elif [ -n "$ROOT" ] && harness_changed "$ROOT"; then
  bseen trust_noticed || { bset trust_noticed 1
    NOTICE="harness.yml changed since trusted; the hooks use the trusted copy. Run: agentic trust $ROOT"; }
elif [ -n "$SIG" ] && { [ "$(evidence_mode "$ROOT" check)" = enforce ] || { [ -f "$HF" ] && grep -qE '^[[:space:]]*stop_check:[[:space:]]*true' "$HF"; }; }; then
  if ! grep -qE "\"checked(_after)?\": \"$SIG\"" "$BASE" 2>/dev/null; then
    QUICK="$(harness_cmd "$ROOT" quick)"; QT="$([ -n "$(trusted_harness "$ROOT")" ] && echo 1 || echo 0)"
    case "$QT:$QUICK" in
      ?:) ;;
      0:*[\;\|\<\>\$\`]*)
        bseen quick_refused || { bset quick_refused 1; fault "the check runner refused the check command of an untrusted harness.yml"
          NOTICE="stop_check with no trusted copy needs a command with no shell operators; run agentic trust, or put it in a script"; } ;;
      *)
        QOUT="$(run_quick "$QUICK" 2>&1)"; QRC=$?
        # A check that changes the tree gives a new signature, which must not start the check again.
        bset checked "$SIG"; AFTER="$(sig)"; [ "$AFTER" = "$SIG" ] || bset checked_after "$AFTER"
        # The runner refused the command. Only the user can change it, so this is a notice and not a block.
        if [ "$QRC" = 2 ] && [[ "$QOUT" == *"Put the command in a script."* ]]; then
          QRC=0; QOUT=""
          bseen quick_refused || { bset quick_refused 1; fault "the check runner refused the check command of an untrusted harness.yml"
            NOTICE="stop_check with no trusted copy needs a command with no shell operators; run agentic trust, or put it in a script"; }
        fi ;;
    esac
  fi
fi

# A red record for this tree blocks 3 times, also when stop_hook_active is true: the stop directly
# after a block would pass otherwise. Claude Code ends a block chain after 8 in a row.
# With no bound task it blocks once, because a debug session can end on a red tree on purpose.
BOUND="$([ -n "$ROOT" ] && task_for_session "$ROOT" "$HOOK_SESSION")"
RED="$([ -n "$ROOT" ] && python3 "$HOOK_DIR/_records.py" red "$ROOT" "$HOOK_SESSION" "$([ -n "$BOUND" ] && echo 1 || echo 0)" 2>/dev/null)" || [ -z "$ROOT" ] || fault "the red check record was not read"
if [ -n "$RED" ]; then
  read -r RT RK RX <<<"$RED"
  RN="$(sed -n "s/.*\"red_blocks\": \"$RT \([0-9]*\)\".*/\1/p" "$BASE" | head -1)"; RN="${RN:-0}"
  if [ -z "$BOUND" ]; then
    [ "$RN" -gt 0 ] || { bset red_blocks "$RT 1"
      block "The project's $RK check failed for this tree (exit $RX).${QOUT:+

$QOUT}

If this change must be green, fix the failure. Then run agentic check $RK alone, from the repo root. A red result can be the finding of a debug session. Then stop, and report the red result."; }
  elif [ "$RN" -lt 3 ]; then
    bset red_blocks "$RT $((RN + 1))"
    block "The project's $RK check failed for this tree (exit $RX), so this work is not done yet. Attempt $((RN + 1)) of 3.${QOUT:+

$QOUT}

Fix the failure. Then run agentic check $RK alone, from the repo root."
  elif [ "$RN" -eq 3 ]; then
    bset red_blocks "$RT 4"
    [ -z "$(tail -c 1 "$BOUND")" ] || echo >> "$BOUND"
    printf -- '- %s stop — red check (3 attempts)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$BOUND"
  fi
elif [ "$QRC" -ne 0 ]; then
  block "The project's quick check failed, so this work is not done yet:

$QOUT"
fi
[ "$ACTIVE" = true ] && exit 0

TASK="$([ -n "$ROOT" ] && task_for_branch "$ROOT")"
if [ -n "$TASK" ]; then
  STAGE="$(tfield stage "$TASK")"
  case " $FLOW_STAGES " in
    *" $STAGE "*) ;;
    *) block "Task $(tfield key "$TASK"): stage '$STAGE' is not a /flow stage ($FLOW_STAGES). Fix stage: in $TASK before stopping." ;;
  esac
fi
[ -n "$NOTICE" ] && block "$NOTICE"
exit 0

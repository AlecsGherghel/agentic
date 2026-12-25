#!/usr/bin/env bash
# It writes TASK.md with one >> append, never a rewrite. The driver writes the file too, and agentic status closes a merged task.
# Runs after every skill, agent spawn, Bash call and file edit, failed or not, in every repo: Bash
# calls pay for the repeat counter before the early exits, so keep that path cheap.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
append() { local nl=""; [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ] && nl=$'\n'; printf '%s%s\n' "$nl" "$2" >> "$1"; }

# The stage line starts with the stage, so the line for implementing re-arms green_evidence in
# _common.sh the same way a fix round line does.
TOOL="$(jqr '.tool_name')"
case "$TOOL" in Edit|Write|MultiEdit)
  F="$(jqr '.tool_input.file_path')"
  case "$F" in */.docs/*/TASK.md) ;; *) exit 0 ;; esac
  disabled skill-run && exit 0
  STAGE="$(tfield stage "$F")"
  case " $FLOW_STAGES " in *" ${STAGE:-none} "*) ;; *) exit 0 ;; esac
  grep -q '^## Log' "$F" || append "$F" "## Log"
  LAST="$(awk -v s=" $FLOW_STAGES " '/^## Log/ { L = 1; next } L && /^- / && index(s, " " $3 " ") { v = $3 } END { print v }' "$F")"
  NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  if [ "$LAST" != "$STAGE" ]; then
    append "$F" "- $NOW $STAGE${HOOK_SESSION:+ (session $HOOK_SESSION)}"
    # The go freezes the terms here: a later edit of TASK.md changes no gate.
    # The actions come from the trusted modes, because a go: line that the model types opens nothing.
    if [ "$STAGE" = implementing ]; then
      R="${F%/.docs/*}"; GO=""
      for a in push pr; do [ "$(gate_mode "$R" "$a")" = task ] && GO="$GO${GO:+ }$a"; done
      python3 "$HOOK_DIR/_records.py" go "$R" "$(tfield key "$F")" "$HOOK_SESSION" "$(tfield branch "$F")" \
        "$(tfield scope "$F")" "$(tfield deps "$F")" "$(tfield budget "$F")" "$(tfield waive "$F")" "$GO" \
        "$(tfield risk "$F")" >/dev/null 2>&1 || fault "the go record was not written"
    fi
  elif [ -n "$HOOK_SESSION" ] && ! session_in_log "$F" "$HOOK_SESSION"; then
    append "$F" "- $NOW resumed (session $HOOK_SESSION)"
  fi
  exit 0 ;;
esac

disabled skill-run && exit 0

EVENT="$(jqr '.hook_event_name')"; [ -n "$EVENT" ] || EVENT="PostToolUse"
NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
# The reply of the reviewer is in SubagentStop only: tool_response of a background Agent call holds none.
# An append-only file of its own, because sput rewrites the .bash file and parallel reviewers start at once.
case "$EVENT" in SubagentStart|SubagentStop)
  AID="$(jqr '.agent_id' | tr -cd 'A-Za-z0-9_-')"
  [ "$(jqr '.agent_type')" = reviewer ] && [ -n "$HOOK_SESSION" ] && [ -n "$AID" ] || exit 0
  ROOT="$(repo_root)"; [ -n "$ROOT" ] || exit 0
  TARGET="$(task_for_branch "$ROOT")"; [ -n "$TARGET" ] || exit 0
  REV="$HOME/.agentic/sessions/$HOOK_SESSION.rev"
  if [ "$EVENT" = SubagentStart ]; then
    T="$(python3 "$HOOK_DIR/_records.py" tree "$ROOT" 2>/dev/null)"; [ -n "$T" ] || fault "the tree at the start of a review was not read"
    mkdir -p "${REV%/*}" && printf '%s %s\n' "$AID" "$T" >> "$REV"
  else
    LINE="$(printf '%s' "$HOOK_INPUT" | python3 "$HOOK_DIR/_records.py" review "$ROOT" "$(sed -n "s/^$AID //p" "$REV" 2>/dev/null | tail -1)" 2>/dev/null)" || fault "the review record was not written"
    [ -z "$LINE" ] || append "$TARGET" "- $NOW $LINE"
    case "$LINE" in "no review record"*) fault "a review ended with no review record" ;; esac
  fi
  exit 0 ;;
esac
FAILED=""; [ "$EVENT" = PostToolUseFailure ] && FAILED=1
# Esc raises PostToolUseFailure too; an interrupted run neither passed nor failed.
[ -n "$FAILED" ] && [ "$(jqr '.is_interrupt')" = true ] && exit 0
WARN=""
finish() { [ -n "$WARN" ] && context "$WARN" "$EVENT"; exit 0; }

SKILL=""
if [ "$TOOL" = Skill ]; then
  SKILL="$(jqr '.tool_input.skill')"; [ -n "$SKILL" ] || SKILL="$(jqr '.tool_input.name')"
  SKILL="${SKILL#/}"; SKILL="${SKILL%%[[:space:]]*}"
  # Name only: the log lives outside every repo, so no args, prompt text or paths reach it.
  NAME="$(printf '%s' "$SKILL" | tr -cd 'A-Za-z0-9:_-' | cut -c1-64)"
  if [ -n "$NAME" ] && mkdir -p "$HOME/.agentic"; then
    printf '{"ts":"%s","skill":"%s","outcome":"%s"}\n' "$NOW" "$NAME" "$([ -n "$FAILED" ] && echo failed || echo ok)" \
      >> "$HOME/.agentic/skill-runs.jsonl"
  fi
  [ -n "$FAILED" ] && exit 0
fi

# A sibling of <sid>.json, which session-context and on-stop own.
STATE=""; [ -n "$HOOK_SESSION" ] && STATE="$HOME/.agentic/sessions/$HOOK_SESSION.bash"
sget() { sed -n "s/^$1 //p" "$STATE" 2>/dev/null | tail -1; }
sput() { local T; T="$(mktemp "$STATE.XXXXXX")" || return; { grep -v "^$1 " "$STATE" 2>/dev/null; [ -z "$2" ] || printf '%s %s\n' "$1" "$2"; } > "$T" && mv "$T" "$STATE"; }
shas() { grep -qx "$1 $2" "$STATE" 2>/dev/null; }

FP=""; RAW=""; [ "$TOOL" = Bash ] && RAW="$(jqr '.tool_input.command')"
if [ "$TOOL" = Bash ] && [ -n "$STATE" ] && mkdir -p "${STATE%/*}"; then
  FP="$(printf '%s\n' "$RAW" | cksum | tr ' \t' __)"
  read -r LFP LN <<< "$(sget last)"
  N=1; [ "${LFP:-}" = "$FP" ] && N=$(( ${LN:-0} + 1 ))
  sput last "$FP $N"
  if [ "$N" -ge 5 ] && ! shas warned "$FP"; then
    printf 'warned %s\n' "$FP" >> "$STATE"
    WARN="This exact Bash command has now run $N times in a row. Another identical run will not change the result: read its output, change the approach, or stop and report what blocks you."
  fi
fi

ROOT="$(repo_root)"; [ -n "$ROOT" ] || finish
ls "$ROOT"/.docs/*/TASK.md >/dev/null 2>&1 || finish

RED=""
if [ "$EVENT" = PreCompact ]; then
  LINES="compacted"
else
  case "$TOOL" in
    Agent)
      SUB="$(jqr '.tool_input.subagent_type')"; MODEL="$(jqr '.tool_input.model')"
      LINES="spawned ${SUB:-general-purpose}${MODEL:+ ($MODEL)}" ;;
    Bash)
      # shortcut: a check run in another repo through cd or -C is logged here; upgrade by sharing the gate's target resolver.
      CMD="${RAW//$'\n'/ }"; CMD=" ${CMD//$'\t'/ } "; LINES=""; K=""
      # A background run (run_in_background or a trailing &) exits before the check does, and a pipe or || reports the status of what follows.
      # shortcut: other masking (check; true) is judged by the status of the whole line; parse the pipeline if agents run checks that way.
      HEAD='^ *([^ =]*/)?$'; TAIL='^([ )]|[0-9&]?>>?&? *[^ &|()<>]+)*$'
      for k in quick full; do
        c="$(harness_cmd "$ROOT" "$k")"; [ -n "$c" ] || continue
        case "$CMD" in *"$c"*) ;; *) continue ;; esac
        # Only the whole command counts: an argument (an area, --list) or an env prefix can narrow the check.
        # Text before it must be plain commands, so a mention in a quote, a $( ), a comment or a heredoc gives no line.
        # After || the check runs only when the command before it fails, so that gives no line also.
        PRE="${CMD%%"$c"*}"; case "$PRE" in *[\"\'\`\$#\\]*|*'<<'*|*'||'*) continue ;; esac
        [[ "${PRE##*[;&|(]}" =~ $HEAD ]] || continue
        REST="${CMD#*"$c"}"; REST="${REST%%;*}"; REST="${REST%%&&*}"
        [[ "$REST" =~ $TAIL ]] || continue
        K="$k"; LINES="$LINES${LINES:+
}ran check.$k"
      done
      BARE="$K"
      RUNNER='^ +([^ ]*/)?agentic +check( +(quick|full))? +$'
      if [[ "$CMD" =~ $RUNNER ]]; then K="${BASH_REMATCH[3]:-full}"; LINES="ran check.$K"; fi
      [ -n "$K" ] || finish
      [ "$(jqr '.tool_input.run_in_background')" = true ] && finish
      # A bare run keeps its Log line for the older gate rule, and gives no record. Once a session.
      if [ -n "$BARE" ] && [ -z "$FAILED" ] && [ -n "$STATE" ] && ! shas noted bare; then
        printf 'noted bare\n' >> "$STATE"
        WARN="${WARN:+$WARN }A bare run of the check command writes no check record. Run agentic check $BARE alone, from the repo root."
      fi
      # A failed run is not a check run: the commit gate counts only the lines written on success.
      if [ -n "$FAILED" ]; then
        LINES=""
        if [ -n "$FP" ]; then
          read -r FFP FN <<< "$(sget fail)"
          N=1; [ "${FFP:-}" = "$FP" ] && N=$(( ${FN:-0} + 1 ))
          sput fail "$FP $N"
          [ "$N" -ge 3 ] && ! shas red "$FP" && RED="$FP" && LINES="ended-red — check.$K failed $N times in a row"
        fi
      elif [ -n "$FP" ]; then
        sput fail ""
      fi
      [ -n "$LINES" ] || finish ;;
    *)
      [ -n "$SKILL" ] || finish
      LINES="ran /$SKILL" ;;
  esac
fi

TARGET="$(task_for_branch "$ROOT")"
[ -n "$TARGET" ] || finish

append "$TARGET" "$(printf '%s\n' "$LINES" | sed "s/^/- $NOW /")"
[ -n "$RED" ] && printf 'red %s\n' "$RED" >> "$STATE"
finish

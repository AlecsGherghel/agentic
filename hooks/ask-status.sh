#!/usr/bin/env bash
# Rex discards a whole OSC 7501 report whose decoded msg holds a control character, so only
# base64 of filtered text goes after msg=. Stdout stays empty: JSON from a Stop hook can block the stop.
set -uo pipefail
[ -n "${REX_BLOCK:-}" ] || exit 0
exec >/dev/null
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled ask-status && exit 0

EVENT="$(jqr '.hook_event_name')"
case "$EVENT" in Stop|UserPromptSubmit) ;; *) exit 0 ;; esac

tty_dev() {
  if [ -n "${AGENTIC_ASK_TTY:-}" ]; then printf '%s' "$AGENTIC_ASK_TTY"; return; fi
  local pid=$PPID t p
  while [ "$pid" -gt 1 ] 2>/dev/null; do
    read -r t p < <(ps -o tty=,ppid= -p "$pid" 2>/dev/null) || return 0
    case "$t" in ''|'?'|'??') pid="$p" ;; *) printf '/dev/%s' "$t"; return ;; esac
  done
}

MSG64=""
if [ "$EVENT" = Stop ]; then
  ASK="$(jqr '.last_assistant_message' | awk 'index($0, "ASK: ") == 1 { print substr($0, 6); exit }')"
  MSG64="$(printf '%s' "$ASK" | python3 -c 'import sys, base64, unicodedata
t = "".join(c for c in sys.stdin.buffer.read().decode("utf-8", "replace") if unicodedata.category(c) != "Cc").strip()
if t and t != "none": print(base64.b64encode(t[:160].encode()).decode())' 2>/dev/null)"
fi

if [ -n "$MSG64" ]; then REC="state=blocked:kind=question:id=ask:app=agentic:msg=$MSG64"
else REC="state=clear:id=ask"; fi

DEV="$(tty_dev)"; [ -n "$DEV" ] || exit 0
{ printf '\033]7501;%s\033\\' "$REC" > "$DEV"; } 2>/dev/null
exit 0

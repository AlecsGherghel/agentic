# Shared helpers for agentic hooks. Sourced, never executed.
# Contract (verified against Claude Code 2.1.266):
#   PreToolUse  -> hookSpecificOutput.permissionDecision = allow|deny|ask
#   Stop        -> {"decision":"block","reason":...}
#   SessionStart/CwdChanged -> hookSpecificOutput.additionalContext

HOOK_DIR="$(cd -P "${BASH_SOURCE[0]%/*}" 2>/dev/null && pwd)"
[ -n "$HOOK_DIR" ] || HOOK_DIR="${BASH_SOURCE[0]%/*}"
HOOK_INPUT="$(cat)"

# jqr <filter> — read a field from the event, empty string if unavailable.
jqr() {
  if command -v jq >/dev/null 2>&1; then printf '%s' "$HOOK_INPUT" | jq -r "$1 // empty" 2>/dev/null
  else python3 -c 'import json,sys
try:
    d=json.load(sys.stdin)
except Exception: print(""); raise SystemExit
p=sys.argv[1].lstrip(".").split(".")
for k in p:
    if not isinstance(d,dict): d=""; break
    d=d.get(k,"")
print(d if isinstance(d,str) else "")' "$1" <<<"$HOOK_INPUT" 2>/dev/null
  fi
}

# jstr <text> — JSON-encode a string (including quotes).
jstr() {
  if command -v jq >/dev/null 2>&1; then printf '%s' "$1" | jq -Rs .
  else python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))' <<<"$1"
  fi
}

HOOK_CWD="$(jqr '.cwd')"; [ -n "$HOOK_CWD" ] || HOOK_CWD="$PWD"
HOOK_SESSION="$(jqr '.session_id')"

# segments <command> — the commands this string would actually run, one per
# line, wrappers peeled and heredoc bodies dropped. Match against these, never
# against the raw string: prose that mentions a command is not that command.
segments() {
  if [ -z "${AGENTIC_NO_PYTHON:-}" ] && command -v python3 >/dev/null 2>&1; then
    printf '%s' "$1" | python3 "$HOOK_DIR/_segments.py" 2>/dev/null
  else
    # Degraded mode: no heredoc awareness, so prose about a command can trip a
    # guard. That errs toward asking, never toward letting a write through.
    printf '%s' "$1" | awk '{ gsub(/&&|\|\||;|\|/, "\n"); print }' | sed -E 's/^[[:space:]]+//'
  fi
}

# mentions <command> <extended-regex> — cheap pre-filter so ordinary commands
# never pay for segmentation.
mentions() { printf '%s' "$1" | grep -Eq "$2"; }

# repo_root — the git repo containing the session cwd, empty when there is none.
repo_root() { git -C "$HOOK_CWD" rev-parse --show-toplevel 2>/dev/null; }

# disabled <hook-name> — honour hooks.disable in the repo's .agentic/harness.yml.
disabled() {
  local root; root="$(repo_root)" || return 1
  [ -n "$root" ] || return 1
  local f="$root/.agentic/harness.yml"
  [ -f "$f" ] || return 1
  grep -A20 '^[[:space:]]*hooks:' "$f" 2>/dev/null | grep -A20 'disable:' | grep -qE "^[[:space:]]*-[[:space:]]*$1[[:space:]]*$"
}

deny()  { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":%s}}\n' "$(jstr "$1")"; exit 0; }
ask()   { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":%s}}\n'  "$(jstr "$1")"; exit 0; }
context(){ printf '{"hookSpecificOutput":{"hookEventName":%s,"additionalContext":%s}}\n' "$(jstr "$2")" "$(jstr "$1")"; exit 0; }
block() { printf '{"decision":"block","reason":%s}\n' "$(jstr "$1")"; exit 0; }

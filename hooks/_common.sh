# Output contract, verified against the Claude Code 2.1.266 binary rather than
# assumed: PreToolUse uses hookSpecificOutput.permissionDecision (allow|deny|
# ask), Stop uses top-level {"decision":"block"}, the rest additionalContext.

HOOK_DIR="$(cd -P "${BASH_SOURCE[0]%/*}" 2>/dev/null && pwd)"
[ -n "$HOOK_DIR" ] || HOOK_DIR="${BASH_SOURCE[0]%/*}"
HOOK_INPUT="$(cat)"

jqr() {
  if command -v jq >/dev/null 2>&1; then printf '%s' "$HOOK_INPUT" | jq -r "$1 // empty" 2>/dev/null
  else python3 -I -c 'import json,sys
try:
    d=json.load(sys.stdin)
except Exception: print(""); raise SystemExit
p=sys.argv[1].lstrip(".").split(".")
for k in p:
    if not isinstance(d,dict): d=""; break
    d=d.get(k,"")
print(d if isinstance(d,str) else ("true" if d is True else ""))' "$1" <<<"$HOOK_INPUT" 2>/dev/null
  fi
}

jstr() {
  if command -v jq >/dev/null 2>&1; then printf '%s' "$1" | jq -Rs .
  else python3 -I -c 'import json,sys; print(json.dumps(sys.stdin.read()))' <<<"$1"
  fi
}

HOOK_CWD="$(jqr '.cwd')"; [ -n "$HOOK_CWD" ] || HOOK_CWD="$PWD"
HOOK_SESSION="$(jqr '.session_id')"

# Match guards against these lines, never the raw string: prose that mentions
# a command is not that command. Python failing (an Xcode stub, an unset pyenv
# shim) must fall back, not return nothing, or every guard silently passes.
# Sets SEGS, and SEG_PARSED=1 only when the parser split it.
segments() {
  SEG_PARSED=""
  if [ -z "${AGENTIC_NO_PYTHON:-}" ] && SEGS="$(printf '%s' "$1" | python3 -I "$HOOK_DIR/_segments.py" 2>/dev/null)"; then
    SEG_PARSED=1; return
  fi
  # Degraded: no quote or heredoc awareness, so prose can trip a guard. It
  # errs toward asking; it still strips wrappers and git's global options.
  SEGS="$(printf '%s\n' "$1" \
    | awk '{ gsub(/&&|\|\||[;&|(){}`]|\$\(/, "\n"); print }' \
    | awk '{ gsub(/["\047]/, " "); gsub(/[[:space:]]+/, " ")
             if (match($0, /(^|[^[:alnum:]_.-])(git|gh|glab|curl|wget|http|xh|agentic)( |$)/)) {
               s = substr($0, RSTART); sub(/^[^[:alnum:]]/, "", s); print s }
             else if ($0 ~ /\.agentic\/trust|projects\.mjs/) print }' \
    | sed -E -e ':a' -e 's/^git (-C|-c|--git-dir|--work-tree|--namespace) [^ ]+/git/' -e 's/^git -[^ ]+/git/' -e 'ta' \
             -e 's/^(gh|glab) ([^ ]+) (-R|--repo) [^ ]+/\1 \2/' -e 's/^(gh|glab) ([^ ]+) --repo=[^ ]+/\1 \2/')"
}

# A cheap pre-filter, so ordinary commands never pay for segmentation.
mentions() { printf '%s' "$1" | grep -Eq "$2"; }

load_segments() {
  CMD="$(jqr '.tool_input.command')"
  [ -n "$CMD" ] && mentions "$CMD" "$1" || return 1
  segments "$CMD"
  [ -n "$SEGS" ]
}
seg() { printf '%s\n' "$SEGS" | grep -Eq "$1"; }

repo_root() { git -C "$HOOK_CWD" rev-parse --show-toplevel 2>/dev/null; }

tfield() {
  awk -v k="$1" 'NR==1 { if ($0 !~ /^---[[:space:]]*$/) exit; next }
    /^---[[:space:]]*$/ { exit }
    index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); sub(/^#.*$/, "", v)
      sub(/[ \t]+#.*$/, "", v); sub(/[ \t]+$/, "", v); gsub(/^["\047]|["\047]$/, "", v); print v; exit }' "$2" 2>/dev/null
}

# A goal (tier: steps) never wins: its step's TASK.md owns the branch. A
# TASK.md with no stage: is not open.
task_for_branch() {
  local branch f
  branch="$(git -C "$1" rev-parse --abbrev-ref HEAD 2>/dev/null)"; [ -n "$branch" ] || return 0
  while IFS= read -r f; do
    [ "$(tfield tier "$f")" = steps ] && continue
    case "$(tfield stage "$f")" in ''|merged|abandoned) continue ;; esac
    [ "$(tfield branch "$f")" = "$branch" ] && { printf '%s\n' "$f"; return 0; }
  done < <(ls -t "$1"/.docs/*/TASK.md 2>/dev/null)
  return 0
}

# The name must match trustedPath() in lib/projects.mjs: the physical root, each / as %.
harness_file() {
  local real t
  real="$(cd -P "$1" 2>/dev/null && pwd)" || real="$1"
  t="$HOME/.agentic/trusted/$(printf '%s' "$real" | tr / %).yml"
  if [ -f "$t" ]; then printf '%s' "$t"; else printf '%s' "$1/.agentic/harness.yml"; fi
}

harness_changed() {
  local f; f="$(harness_file "$1")"
  [ "$f" != "$1/.agentic/harness.yml" ] && ! cmp -s "$f" "$1/.agentic/harness.yml"
}

harness_cmd() {
  local f v; f="$(harness_file "$1")"; [ -f "$f" ] || return 0
  v="$(sed -n '/^check:/,/^[A-Za-z]/p' "$f" | sed -n "s/^[[:space:]][[:space:]]*$2:[[:space:]]*//p" | head -1 \
    | sed -E "s/(^|[[:space:]]+)#.*$//; s/[[:space:]]+$//; s/^[\"']//; s/[\"']$//")"
  [ "$v" = "~" ] || printf '%s' "$v"
}

flow_stages() {
  local f; f="$(harness_file "$1")"; [ -f "$f" ] || return 0
  sed -n '/^flow:/,/^[^[:space:]#]/p' "$f" | sed -n '/^[[:space:]]*stages:/,$p' | tr ',[]' '\n\n\n' \
    | sed -E "s/^[[:space:]]*(-|stages:)?[[:space:]]*//; s/[[:space:]]*(#.*)?$//; s/^[\"']//; s/[\"']$//" | grep -E '^[a-z-]+$'
}

# Exit 1: the Log lacks a check or a review since its last implement line. Exit 2: REVIEW.md
# holds an open Blocking finding, left in GREEN_OPEN. Only the exact lines skill-run.sh appends
# count, and check.quick stands in for the check only where the repo has no check.full.
green_evidence() {
  local stages nc=1 nr=1 ts revf
  stages="$(flow_stages "$1")"
  if [ -n "$stages" ]; then
    printf '%s\n' "$stages" | grep -qx check || nc=0
    printf '%s\n' "$stages" | grep -qx review || nr=0
  fi
  ts='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
  awk -v needc="$nc" -v needr="$nr" -v nofull="$([ -z "$(harness_cmd "$1" full)" ] && echo 1 || echo 0)" \
      -v ts="$ts" -v ran="^- $ts ran " '
    BEGIN { c = !needc; r = !needr } /^## Log/ { L = 1; next } !L { next }
    /^- [^ ]+ (step [0-9]+\/[0-9]+ )?implement/ { c = !needc; r = !needr; next }
    $0 ~ (ran "/check$") || $0 ~ (ran "check\\.full$") || (nofull && $0 ~ (ran "check\\.quick$")) { c = 1 }
    $0 ~ (ran "/review$") || $0 ~ ("^- " ts " spawned reviewer( [(][^)]*[)])?$") { r = 1 }
    END { exit !(c && r) }' "$2" || return 1
  GREEN_OPEN=""
  revf="$(dirname "$2")/REVIEW.md"
  [ "$nr" = 1 ] && [ -f "$revf" ] && GREEN_OPEN="$(grep -E '^- ([0-9]+)\. blocking · open · ' "$revf")"
  [ -z "$GREEN_OPEN" ] || return 2
}

# Any doubt prints ask. A tracked harness.yml is anyone's to write, so it sets no mode.
gate_mode() {
  local f m
  case "$2" in push|pr|comment) ;; *) echo ask; return ;; esac
  f="$(harness_file "$1")"
  if [ "$f" = "$1/.agentic/harness.yml" ] || [ ! -f "$f" ] \
     || git -C "$1" ls-files --error-unmatch .agentic/harness.yml >/dev/null 2>&1; then echo ask; return; fi
  m="$(sed -n '/^gates:/,/^[^[:space:]#]/p' "$f" | sed -n "s/^[[:space:]][[:space:]]*$2:[[:space:]]*//p" | head -1 \
    | sed -E "s/(^|[[:space:]]+)#.*$//; s/[[:space:]]+$//; s/^[\"']//; s/[\"']$//")"
  case "$m" in task|off) echo "$m" ;; *) echo ask ;; esac
}

# The two guards cannot be switched off from a repo: harness.yml can be
# committed by anyone, and the agent itself can write it.
disabled() {
  case "$1" in guard-outbound|guard-git) return 1 ;; esac
  local root f
  root="$(repo_root)"; [ -n "$root" ] || return 1
  f="$(harness_file "$root")"; [ -f "$f" ] || return 1
  sed -n '/^hooks:/,/^[^[:space:]#]/p' "$f" | sed -n '/disable:/,$p' | tr ',[]' '\n\n\n' \
    | sed -E "s/^[[:space:]]*(-|disable:)?[[:space:]]*//; s/[[:space:]]*(#.*)?$//; s/^[\"']//; s/[\"']$//" \
    | grep -qx "$1"
}

allow() { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":%s}}\n' "$(jstr "$1")"; exit 0; }
deny()  { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":%s}}\n' "$(jstr "$1")"; exit 0; }
ask()   { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":%s}}\n'  "$(jstr "$1")"; exit 0; }
context(){ printf '{"hookSpecificOutput":{"hookEventName":%s,"additionalContext":%s}}\n' "$(jstr "$2")" "$(jstr "$1")"; exit 0; }
block() { printf '{"decision":"block","reason":%s}\n' "$(jstr "$1")"; exit 0; }

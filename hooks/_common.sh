# shellcheck shell=bash
# Output contract, verified against the Claude Code 2.1.266 binary rather than
# assumed: PreToolUse uses hookSpecificOutput.permissionDecision (allow|deny|
# ask), Stop uses top-level {"decision":"block"}, the rest additionalContext.

HOOK_DIR="$(cd -P "${BASH_SOURCE[0]%/*}" 2>/dev/null && pwd)"
[ -n "$HOOK_DIR" ] || HOOK_DIR="${BASH_SOURCE[0]%/*}"
HOOK_INPUT="$(cat)"

if command -v jq >/dev/null 2>&1 && printf '%s' "$HOOK_INPUT" | jq -e 'type=="object"' >/dev/null 2>&1; then HOOK_PARSER=jq
elif printf '%s' "$HOOK_INPUT" | python3 -I -c 'import json,sys; sys.exit(not isinstance(json.load(sys.stdin), dict))' 2>/dev/null; then HOOK_PARSER=python3
else HOOK_PARSER=""; fi

# $1 is the reason, already a JSON string. $2 is the key of the line, ask when absent. $3 is a fixed tag of
# the evidence gate, so that stats can count a cause. A failed write must not change the decision, so the
# subshell drops its output and status. tr keeps the names valid JSON with no jq and no python3.
log_ask() {
  ( [ -n "$1" ] || exit
    h="${0##*/}"; p="$(repo_root)"; p="${p:-${HOOK_CWD:-$PWD}}"; g="$(printf '%s' "${3:-}" | tr -cd 'a-z0-9-')"
    mkdir -p "$HOME/.agentic" && printf '{"ts":"%s","hook":"%s","project":"%s","%s":%s%s}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
      "$(printf '%s' "${h%.sh}" | tr -cd 'A-Za-z0-9._-')" "$(printf '%s' "${p##*/}" | tr -cd 'A-Za-z0-9 ._-')" "${2:-ask}" "$1" \
      "${g:+,\"gate\":\"$g\"}" >> "$HOME/.agentic/skill-runs.jsonl"
  ) >/dev/null 2>&1
}
# The text is a fixed string of the hook. It must never hold the output of a command.
fault() { log_ask "\"$1\"" fault; }

# The reason is a fixed string, so plain printf gives valid JSON with no parser on the machine.
fail_closed() {
  log_ask "\"${1:0:160}\""
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"%s"}}\n' "$1"
  exit 0
}

need_payload() {
  [ -n "$HOOK_PARSER" ] || fail_closed "$1 could not read its input: jq and python3 are missing, or the payload is not a JSON object. Confirm this action yourself."
}

jqr() {
  case "$HOOK_PARSER" in
  jq) printf '%s' "$HOOK_INPUT" | jq -r "$1 // empty" 2>/dev/null ;;
  python3) python3 -I -c 'import json,sys
d=json.load(sys.stdin)
p=sys.argv[1].lstrip(".").split(".")
for k in p:
    if not isinstance(d,dict): d=""; break
    d=d.get(k,"")
print(d if isinstance(d,str) else ("true" if d is True else ""))' "$1" <<<"$HOOK_INPUT" 2>/dev/null ;;
  esac
}

jstr() {
  if command -v jq >/dev/null 2>&1; then printf '%s' "$1" | jq -Rs .
  else python3 -I -c 'import json,os,sys
sys.stdout.buffer.write(json.dumps(os.fsencode(sys.argv[1]).decode("utf-8", "replace"), ensure_ascii=False).encode() + b"\n")' "$1"
  fi
}

HOOK_CWD="$(jqr '.cwd')"; [ -n "$HOOK_CWD" ] || HOOK_CWD="$PWD"
# shellcheck disable=SC2034  # read by the hooks that source this file
HOOK_SESSION="$(jqr '.session_id')"

# Match guards against these lines, never the raw string: prose that mentions
# a command is not that command. A parser that fails (an Xcode stub, an unset
# pyenv shim, a quote it cannot close) asks, or every guard silently passes.
segments() {
  SEGS="$(printf '%s' "$1" | python3 -I "$HOOK_DIR/_segments.py" 2>/dev/null)" \
    || fail_closed "The command parser could not split this command, or python3 is missing. Confirm this command yourself."
}

# A cheap pre-filter, so ordinary commands never pay for segmentation.
mentions() { grep -Eq "$2" <<<"$1"; }

load_segments() {
  CMD="$(jqr '.tool_input.command')"
  [ -n "$CMD" ] && mentions "$CMD" "$1" || return 1
  segments "$CMD"
  [ -n "$SEGS" ]
}
seg() { grep -Eq "$1" <<<"$SEGS"; }

repo_root() { git -C "$HOOK_CWD" rev-parse --show-toplevel 2>/dev/null; }

tfield() {
  awk -v k="$1" 'NR==1 { if ($0 !~ /^---[[:space:]]*$/) exit; next }
    /^---[[:space:]]*$/ { exit }
    index($0, k ":") == 1 { v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); sub(/^#.*$/, "", v)
      sub(/[ \t]+#.*$/, "", v); sub(/[ \t]+$/, "", v); gsub(/^["\047]|["\047]$/, "", v); print v; exit }' "$2" 2>/dev/null
}

# shellcheck disable=SC2034  # read by the hooks that source this file
FLOW_STAGES="sized planned implementing checked reviewed committed in-pr ci-red ci-green review-requested merged abandoned"

session_in_log() {
  awk -v s="(session $2)" '/^## Log/ { L = 1; next } L && /^- / && substr($0, length($0) - length(s) + 1) == s { f = 1 }
    END { exit !f }' "$1" 2>/dev/null
}

# A goal (tier: steps) never wins: its step's TASK.md owns the branch. A
# TASK.md with no stage: is not open. With a session id, only a task that the session is bound to.
task_for_branch() {
  local branch f
  branch="$(git -C "$1" rev-parse --abbrev-ref HEAD 2>/dev/null)"; [ -n "$branch" ] || return 0
  while IFS= read -r f; do
    [ "$(tfield tier "$f")" = steps ] && continue
    case "$(tfield stage "$f")" in ''|merged|abandoned) continue ;; esac
    [ "$(tfield branch "$f")" = "$branch" ] || continue
    [ -z "${2:-}" ] || session_in_log "$f" "$2" || continue
    printf '%s\n' "$f"; return 0
  done < <(ls -t "$1"/.docs/*/TASK.md 2>/dev/null)
  return 0
}

task_for_session() { [ -z "$2" ] || task_for_branch "$1" "$2"; }

# A linked worktree has the trusted copy, the live harness.yml and the records of its main checkout.
# Each other root stays as it is. Same rule as main_root in _defs.py.
# Exactly two absolute lines: a git older than 2.31 prints --path-format=absolute as a line.
main_root() {
  local d c
  d="$(git -C "$1" rev-parse --path-format=absolute --git-dir --git-common-dir 2>/dev/null)"
  c="${d#*$'\n'}"; d="${d%%$'\n'*}"
  case "$d:$c" in *$'\n'*) ;; /*:/*/.git) [ "$d" = "$c" ] || { printf '%s' "${c%/.git}"; return; } ;; esac
  printf '%s' "$1"
}

# The name must match trustedPath() in lib/projects.mjs: the physical main root, each / as %.
harness_file() {
  local m real t
  m="$(main_root "$1")"
  real="$(cd -P "$m" 2>/dev/null && pwd)" || real="$m"
  t="$HOME/.agentic/trusted/$(printf '%s' "$real" | tr / %).yml"
  if [ -f "$t" ]; then printf '%s' "$t"; else printf '%s' "$m/.agentic/harness.yml"; fi
}

harness_changed() {
  local f live; f="$(harness_file "$1")"; live="$(main_root "$1")/.agentic/harness.yml"
  [ "$f" != "$live" ] && ! cmp -s "$f" "$live"
}

harness_cmd() {
  local f v; f="$(harness_file "$1")"; [ -f "$f" ] || return 0
  v="$(sed -n '/^check:/,/^[A-Za-z]/p' "$f" | sed -n "s/^[[:space:]][[:space:]]*$2:[[:space:]]*//p" | head -1 \
    | sed -E "s/(^|[[:space:]]+)#.*$//; s/[[:space:]]+$//; s/^\"(.*)\"$|^'(.*)'$/\1\2/")"
  [ "$v" = "~" ] || printf '%s' "$v"
}

flow_stages() {
  local f; f="$(harness_file "$1")"; [ -f "$f" ] || return 0
  sed -n '/^flow:/,/^[^[:space:]#]/p' "$f" | sed -n '/^[[:space:]]*stages:/,$p' | tr ',[]' '\n\n\n' \
    | sed -E "s/^[[:space:]]*(-|stages:)?[[:space:]]*//; s/[[:space:]]*(#.*)?$//; s/^[\"']//; s/[\"']$//" | grep -E '^[a-z-]+$'
}

# Exit 1: the Log lacks a check or a review since its last implement line. Exit 2: REVIEW.md
# holds an open Blocking finding, left in GREEN_OPEN. Only the exact check and spawned reviewer lines
# of skill-run.sh count, or a passed check record of the present tree for the check. ran /check and
# ran /review only say that a skill loaded. check.quick stands in where the repo has no check.full.
# With enforce as $3 the review half is off: the review record of guard-git replaces it.
green_evidence() {
  local stages nc=1 nr=1 ts revf k c
  stages="$(flow_stages "$1")"
  [ "${3:-}" != enforce ] || nr=0
  # With no check command nothing can write check evidence, as the record rule of guard-git also says.
  [ -n "$(harness_cmd "$1" full)$(harness_cmd "$1" quick)" ] || nc=0
  if [ -n "$stages" ]; then
    grep -qx check <<<"$stages" || nc=0
    grep -qx review <<<"$stages" || nr=0
  fi
  ts='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
  until awk -v needc="$nc" -v needr="$nr" -v nofull="$([ -z "$(harness_cmd "$1" full)" ] && echo 1 || echo 0)" \
      -v ts="$ts" -v ran="^- $ts ran " '
    BEGIN { c = !needc; r = !needr } /^## Log/ { L = 1; next } !L { next }
    /^- [^ ]+ (step [0-9]+\/[0-9]+ )?implement/ { c = !needc; r = !needr; next }
    $0 ~ (ran "check\\.full$") || (nofull && $0 ~ (ran "check\\.quick$")) { c = 1 }
    $0 ~ ("^- " ts " spawned reviewer( [(][^)]*[)])?$") { r = 1 }
    END { exit !(c && r) }' "$2"; do
    # A check run with a pipe after it leaves no Log line. Its record names the tree and the real exit, so it counts.
    [ "$nc" = 1 ] || return 1
    k=full; c="$(harness_cmd "$1" full)"; [ -n "$c" ] || { k=quick; c="$(harness_cmd "$1" quick)"; }
    [ -n "$c" ] && [ -z "$(python3 "$HOOK_DIR/_records.py" miss "$1" "$k" "$c" 2>/dev/null || echo unread)" ] || return 1
    nc=0
  done
  GREEN_OPEN=""
  revf="$(dirname "$2")/REVIEW.md"
  [ "$nr" = 1 ] && [ -f "$revf" ] && GREEN_OPEN="$(grep -E '^- ([0-9]+)\. blocking · open · ' "$revf")"
  [ -z "$GREEN_OPEN" ] || return 2
}

# Any doubt prints nothing. The whole folder, because git lists a committed .agentic symlink or
# submodule and not the file under it. The mark outlives a later git rm of a committed file.
trusted_harness() {
  local f; f="$(harness_file "$1")"
  [ "$f" != "$(main_root "$1")/.agentic/harness.yml" ] && [ -f "$f" ] && [ ! -e "$f.shared" ] || return 0
  [ -z "$(GIT_LITERAL_PATHSPECS=0 git -C "$(main_root "$1")" ls-files -s -- ':(icase).agentic' 2>/dev/null || echo unknown)" ] && printf '%s' "$f"
}

default_branch() {
  local d c
  d="$(git -C "$1" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')"
  [ -n "$d" ] || for c in main master; do
    git -C "$1" show-ref --verify --quiet "refs/heads/$c" && d="$c" && break
  done
  printf '%s' "$d"
}

# A tracked harness.yml is anyone's to write, so it sets nothing: only the trusted copy has a value.
gates_value() {
  local f; f="$(trusted_harness "$1")"; [ -n "$f" ] || return 0
  sed -n '/^gates:/,/^[^[:space:]#]/p' "$f" | sed -n "s/^[[:space:]][[:space:]]*$2:[[:space:]]*//p" | head -1 \
    | sed -E "s/(^|[[:space:]]+)#.*$//; s/[[:space:]]+$//; s/^[\"']//; s/[\"']$//"
}

# Any doubt prints ask. direct prints task, so a /flow task keeps its gate and its go record names the action.
gate_mode() {
  case "$2" in push|pr) ;; *) echo ask; return ;; esac
  case "$2:$(gates_value "$1" "$2")" in *:task|*:direct) echo task ;; *) echo ask ;; esac
}

# Not the tag no-task of gate_ready: an open task of any stage or session keeps the branch on its own gate.
action_direct() { [ "$(gates_value "$1" "$2")" = direct ] && [ -z "$(task_for_branch "$1")" ]; }

# The tests before the items of the evidence gate, for ROOT ACTION BRANCH SESSION. Only the trusted
# copy turns the gate on: a mode of task, and enforce for each evidence key. A failure
# leaves its reason in GATE_WHY and a fixed tag for the ask log in GATE_TAG, both empty for mode ask.
# With no session, the binding is not tested.
# shellcheck disable=SC2034  # read by the callers
gate_ready() {
  local def k
  GATE_WHY=""; GATE_TAG=""
  GATE_MODE="$(gate_mode "$1" "$2")"; [ "$GATE_MODE" != ask ] || return 1
  # push_ok passes only a push of the current branch, so the branch is the target.
  # With no origin/HEAD the default is a guess between main and master, so both count as default.
  if [ "$2" = push ]; then
    GATE_WHY="Evidence gate: no default branch is known (no origin/HEAD, main or master)."; GATE_TAG=no-default-branch
    def="$(default_branch "$1")"; [ -n "$def" ] || return 1
    GATE_WHY="Evidence gate: this is the default branch, and gates.default is ask."; GATE_TAG=default-branch
    case "$3" in "$def"|main|master) [ "$(gates_value "$1" default)" = gate ] || return 1 ;; esac
  fi
  GATE_WHY="Evidence gate: this session is not bound to an open task on the branch, at stage committed or later."
  GATE_TAG=no-task
  GATE_TASK="$(task_for_branch "$1" "$4")"; [ -n "$GATE_TASK" ] || return 1
  case "$(tfield stage "$GATE_TASK")" in committed|in-pr|ci-red|ci-green|review-requested) ;; *) return 1 ;; esac
  for k in check review measures; do
    GATE_WHY="Evidence gate: evidence.$k is not enforce in the trusted copy."; GATE_TAG="evidence-$k"
    [ "$(evidence_mode "$1" "$k")" = enforce ] || return 1
  done
  GATE_WHY=""; GATE_TAG=""
}

# Any doubt prints observe: only the user's trusted copy turns a new deny on.
evidence_mode() {
  local f; f="$(trusted_harness "$1")"
  [ -n "$f" ] && sed -n '/^evidence:/,/^[^[:space:]#]/p' "$f" | grep -Eq "^[[:space:]]+$2:[[:space:]]*[\"']?enforce[\"']?[[:space:]]*(#.*)?$" \
    && echo enforce || echo observe
}

# In observe the commit passes by the older rule, and the log holds what enforce would refuse.
evidence_deny() {
  log_ask "$(jstr "${2:0:160}" 2>/dev/null)" "$([ "$1" = enforce ] && echo deny || echo would_deny)"
  [ "$1" != enforce ] || deny "$2" -
}

# The two guards cannot be switched off from a repo: harness.yml can be
# committed by anyone, and the agent itself can write it.
disabled() {
  case "$1" in guard-outbound|guard-git) return 1 ;; esac
  local root f
  root="$(repo_root)"; [ -n "$root" ] || return 1
  f="$(harness_file "$root")"; [ -f "$f" ] || return 1
  grep -qx "$1" < <(sed -n '/^hooks:/,/^[^[:space:]#]/p' "$f" | sed -n '/disable:/,$p' | tr ',[]' '\n\n\n' \
    | sed -E "s/^[[:space:]]*(-|disable:)?[[:space:]]*//; s/[[:space:]]*(#.*)?$//; s/^[\"']//; s/[\"']$//")
}

allow() { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":%s}}\n' "$(jstr "$1")"; exit 0; }
# $2 is a fixed tag of the rule for the block line. The reason stays out of the log: it can hold a file name,
# a path or text of a review. The tag - writes no block line: the evidence gate logs its own deny line.
deny()  { [ "${2:-deny}" = - ] || log_ask "\"${2:-deny}\"" block; printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":%s}}\n' "$(jstr "$1")"; exit 0; }
# $2 is the fixed tag of an evidence gate miss, for the ask line.
ask()   { log_ask "$(jstr "${1:0:160}" 2>/dev/null)" ask "${2:-}"; printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":%s}}\n'  "$(jstr "$1")"; exit 0; }
context(){ printf '{"hookSpecificOutput":{"hookEventName":%s,"additionalContext":%s}}\n' "$(jstr "$2")" "$(jstr "$1")"; exit 0; }
# Keep block last: the guards test for it, so an empty or cut copy of this file blocks.
block() { printf '{"decision":"block","reason":%s}\n' "$(jstr "$1")"; exit 0; }

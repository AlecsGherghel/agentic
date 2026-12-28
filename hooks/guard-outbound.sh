#!/usr/bin/env bash
# "ask" prompts even when the command is otherwise allowed, which is the
# point: auto mode had been posting PR comments on its own. Matching is per
# command segment, so a bash -c wrapper is caught and prose about one is not.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh" && declare -F block >/dev/null || { echo "guard-outbound could not load, so it blocks. The owner repairs it with: agentic rollback, in a separate terminal." >&2; exit 2; }
disabled guard-outbound && exit 0
need_payload guard-outbound

# A tool name carries a prefix that is not a verb (splunk_, ZohoMail_, amp_),
# so judging the first word alone made every mcp__gateway__splunk_* read ask.
# Any word can decide instead, writes first: splunk_delete_saved_search must
# not pass on the later word "search", and get_or_create must not pass on
# "get". A name with no verb we know asks.
#
# start and run are in neither list on purpose. They only say that something
# is being kicked off, not whether it writes: splunk_start_search is a read,
# start_deploy is not. Left unlisted they decide nothing, so the name passes
# only when it also carries a read verb, and asks otherwise.
# Space separated, and matched with in_list: a "|" coming from a variable is a
# literal character to case, not a pattern separator, so these cannot be case
# patterns.
WRITE_VERBS='create add new insert delete remove destroy drop purge clear update edit modify set put patch replace rename move copy duplicate send post reply forward comment share invite publish upload import apply execute trigger stop cancel close reopen merge approve reject assign transition schedule archive restore trash untrash star unstar pin unpin flag unflag label unlabel mark unmark subscribe unsubscribe grant revoke authenticate complete manage write save sync rotate reset install uninstall enable disable use'
READ_VERBS='get list search read query fetch find lookup view browse show describe download export render count status diff log history preview info analyze aggregate load check whoami guide inspect validate'
# These reach other people, so they ask even when permissions.allow has the
# tool: the outbound rule in context/AGENTS.md wants a yes every time.
PEOPLE_VERBS='send post reply forward comment share invite publish schedule'

in_list() { case " $2 " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

has_verb() {
  local word
  for word in $(printf '%s' "${1##*__}" | sed -E 's/([a-z0-9])([A-Z])/\1_\2/g' | tr '[:upper:]' '[:lower:]' | tr '_' ' '); do
    in_list "$word" "$2" && return 0
  done
  return 1
}

read_only() { ! has_verb "$1" "$WRITE_VERBS" && has_verb "$1" "$READ_VERBS"; }

allow_rules() {
  if [ "$HOOK_PARSER" = jq ]; then jq -r '.permissions.allow[]?' "$1" 2>/dev/null
  else python3 -I -c 'import json,sys
try: a=json.load(open(sys.argv[1]))["permissions"]["allow"]
except Exception: a=[]
print("\n".join(x for x in a if isinstance(x,str)) if isinstance(a,list) else "")' "$1" 2>/dev/null
  fi
}

# A hook's ask fires even after "don't ask again", which only writes an allow
# rule; without this every unlisted tool asked on every call, forever.
allowed() {
  local proj="${CLAUDE_PROJECT_DIR:-$(repo_root)}" f
  grep -Fqx -e "$1" -e "${1%__*}" -e "${1%__*}__*" < <(
    for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" "${proj:-$HOOK_CWD}/.claude/settings.json" "${proj:-$HOOK_CWD}/.claude/settings.local.json"; do
      [ -f "$f" ] && allow_rules "$f"
    done)
}

forge_reads() {
  local line="$1" group="${2:-}" verb="${3:-}"
  case "$group" in
    ""|auth|config|alias|extension|completion|help|version|status|search|browse|-*) return 0 ;;
    api)
      if grep -Eq ' graphql( |$)' <<<"$line"; then
        ! grep -Eiq 'mutation' <<<"$line"
      else
        ! grep -Eiq ' (-X|--method)( |=)?(POST|PUT|PATCH|DELETE)( |$)| (-[fF]|--field|--raw-field|--input)( |=|[^ -])' <<<"$line"
      fi
      return ;;
  esac
  case "$verb" in
    ""|view|list|ls|diff|checks|check|status|search|browse|download|watch|checkout|clone|verify|trace|get|item-list|field-list|-*) return 0 ;;
  esac
  return 1
}

# host:path, user@host:path, host::module or a URL. A path with a / before its first colon is local.
remote_arg() {
  local w
  for w in "$@"; do
    case "$w" in -*) ;; *://*) return 0 ;; *) [[ "$w" =~ ^[^/]*: ]] && return 0 ;; esac
  done
  return 1
}

local_only() {
  local hosts
  hosts="$(printf '%s' "$1" | grep -oiE 'https?://[^/: ]+' | sed -E 's#^[a-zA-Z]+://##')"
  [ -n "$hosts" ] || hosts="$(printf '%s' "$1" | grep -oE ' (localhost|127\.[0-9.]+|0\.0\.0\.0)(:|/| |$)' | tr -d ' :/')"
  [ -n "$hosts" ] || return 1
  ! grep -vEiq '^(localhost|127\.[0-9.]+|0\.0\.0\.0|\[::1\]|host\.docker\.internal|.*\.(localhost|local|test))$' <<<"$hosts"
}

TOOL="$(jqr '.tool_name')"
case "$TOOL" in
  "") fail_closed "guard-outbound could not read the tool name. Confirm this action yourself." ;;
  CodeHost) ask "CodeHost posts a comment, resolves a thread or re-runs a check under your name. Confirm the target and the content first." ;;
  mcp__claude-in-chrome__*) exit 0 ;;   # the extension asks per site itself
  # The Mac app's own harness tools pass, by the user's choice: they drive its
  # window and sessions, and wrap_up runs every turn. These three leave the
  # machine, so the outbound rule in context/AGENTS.md still asks. A ccd tool the
  # app adds later passes too, until it is listed here.
  mcp__ccd_pr__set_auto_merge|mcp__ccd_session__move_to_cloud|mcp__ccd_session_mgmt__set_remote_control)
    ask "${TOOL} acts outside this machine. Confirm the target first." ;;
  mcp__ccd_*) exit 0 ;;
  mcp__*)
    read_only "$TOOL" && exit 0
    has_verb "$TOOL" "$PEOPLE_VERBS" && ask "${TOOL} reaches other people. Confirm the target and the content first."
    allowed "$TOOL" || ask "${TOOL} can act outside this machine. Confirm the target and the content first. \"Don't ask again\" stops this prompt for it."
    exit 0 ;;
esac

load_segments '(^|[^A-Za-z])(git|gh|glab|curl|wget|http|xh|scp|sftp|rsync|nc|ncat|npm|pnpm|yarn|docker|twine|cargo|gem)([^A-Za-z]|$)' || exit 0

ROOT="$(repo_root)"
BRANCH="$([ -n "$ROOT" ] && git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
PUSHASK="This pushes to a remote. Show the branch and the commits, then get an explicit yes."
GATED=""

# Only the plain forms: segments() drops -C, --git-dir, -R and env assignments, so a push or a
# PR aimed elsewhere looks like one here. The raw text can only take a pass away, never give one.
elsewhere() {
  mentions "$CMD" '(^|[[:space:]])(-C|-R[^[:space:]]*|--repo|--git-dir|--work-tree|--namespace)([[:space:]=]|$)|(^|[[:space:];&|(])(GIT_[A-Z_]*|GH_REPO|GH_HOST|GITLAB_HOST)='
}

# Prints the plain push for one that differs only by -q, a -C into ROOT, 2>&1 or a pipe into tail, head or cat.
# Each test below then reads that text. A character that a shell could expand gives no match.
plain_push() { python3 -I - "$CMD" "$ROOT" "$HOOK_CWD" <<'PY'
import re, shlex, subprocess, sys
raw, root, cwd = sys.argv[1:]
word = r"""(?:"[^"]*"|'[^']*'|[^ "'&|>]+)"""
m = re.fullmatch(rf"""(cd +{word} *&& *)?git +(?:-C +({word}) +)?push((?: [^&|>]*)?)"""
                 r"""(?: 2>&1)?(?: *\| *(?:cat|(?:tail|head)(?: +-(?:n *)?[0-9]+)?))? *""", raw.strip(" \n"))
if not m or not re.fullmatch(r"""[\w ./:@%+=,~"'&|>-]+""", raw.strip(" \n")):
    sys.exit(1)
cd, path, args = m.groups()
if path:
    top = subprocess.run(["git", "-C", root if cd else cwd, "-C", *shlex.split(path), "rev-parse", "--show-toplevel"],
                         capture_output=True, text=True)
    if top.returncode or top.stdout.rstrip("\n") != root:
        sys.exit(1)
print((cd or "") + shlex.join(["git", "push"] + [a for a in shlex.split(args) if a not in ("-q", "--quiet")]))
PY
}

# Each raw segment must be a bare git push, gh or glab: segments() hides git -c, --config-env,
# env assignments, wrappers such as xargs, paths and quoting, which can redirect a push.
# A URL can name another repo as a comment target; a PR create takes no positional target.
# One leading `cd <absolute path of ROOT> &&` passes: a relative path follows CDPATH, and after a `;`
# a failed cd leaves the push in the folder of the hook.
plain_gated() { python3 -I - "$HOOK_DIR" "$CMD" "$ROOT" <<'PY'
import os, re, shlex, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from _segments import split
raw = sys.argv[2].replace("\\\n", " ")
segs, subs = split(raw)
if subs:
    sys.exit(1)
def redirects(s):
    lex = shlex.shlex(s, posix=True, punctuation_chars=True)
    lex.whitespace_split, lex.commenters = True, ""
    return any(set(w) <= set("();<>|&") and set(w) & set("<>") for w in lex)
if segs and shlex.split(segs[0])[:1] == ["cd"]:
    t, raw = shlex.split(segs[0]), raw.lstrip()
    if (len(t) != 2 or not os.path.isabs(t[1]) or redirects(segs[0]) or not raw.startswith(segs[0])
            or not raw[len(segs[0]):].lstrip().startswith("&&")
            or os.path.realpath(os.path.normpath(t[1])) != os.path.realpath(sys.argv[3])):
        sys.exit(1)
    segs = segs[1:]
for s in segs:
    t = shlex.split(s)
    if not t or redirects(s):
        sys.exit(1)
    if t[:2] == ["git", "push"]:
        continue
    if t[0] not in ("gh", "glab") or any(a.startswith(("-R", "--repo")) for a in t):
        sys.exit(1)
    if t[1:3] not in (["pr", "create"], ["mr", "create"]) and any("://" in a for a in t):
        sys.exit(1)
    # The evidence is for the tree of HEAD, so a PR of another branch has none.
    if any(re.match(r"-[A-Za-z]*[Hs]|--head|--source-branch", a) for a in t):
        sys.exit(1)
PY
}

# Prints the base branch that a PR create names, and nothing when it names none. Exit 1 on any doubt: two PR
# commands, two base flags, an empty value, a cluster such as -fB, or an unquoted comment, $ or {, because each
# can hide a base. After a flag that is not a known switch, the word can be the value of that flag.
pr_base() { python3 -I - "$HOOK_DIR" "$CMD" <<'PY'
import re, shlex, sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
from _segments import split
SWITCHES = {
    "gh": "-d --draft --dry-run -e --editor -f --fill --fill-first --fill-verbose --no-maintainer-edit -w --web",
    "glab": "--allow-collaboration --auto-merge --copy-issue-labels --create-source-branch --draft -f --fill --fill-commit-body"
            " --no-editor --push --recover --remove-source-branch --signoff --squash-before-merge -w --web --wip -y --yes",
}
found, seen = [], 0
for s in split(sys.argv[2].replace("\\\n", ""))[0]:
    t = shlex.split(s)
    if t[0] not in ("gh", "glab"):
        continue
    seen += 1
    if re.search(r"\s#|[${]", re.sub(r"""'[^']*'|"(?:\\.|[^"\\])*"|\\.""", "_", s, flags=re.S)):
        sys.exit(1)
    name, short = ("--base", "B") if t[0] == "gh" else ("--target-branch", "b")
    for i, w in enumerate(t):
        before = t[i - 1]
        if (w == name or w.startswith((name + "=", "-" + short))) and re.match("--?[A-Za-z]", before) and "=" not in before and before not in SWITCHES[t[0]].split():
            sys.exit(1)
        if w in (name, "-" + short):
            found.append("".join(t[i + 1:i + 2]))
        elif w.startswith(name + "="):
            found.append(w[len(name) + 1:])
        elif w.startswith("-" + short):
            found.append(re.sub("^=", "", w[2:]))
        elif re.match("-[A-Za-z]+" + short, w):
            sys.exit(1)
if seen > 1 or len(found) > 1 or found == [""]:
    sys.exit(1)
print(*found)
PY
}

# push.default=matching or upstream, or a configured refspec, can send a push to other branches.
# git maps the <branch> of `git push <remote> <branch>` through upstream and the refspecs too.
implicit_push_ok() {
  case "$(git -C "$ROOT" config push.default)" in ''|simple|current|nothing) ;; *) return 1 ;; esac
  ! git -C "$ROOT" config --get-regexp '^remote\..*\.(push|mirror)$' >/dev/null 2>&1
}

push_remote() {
  local r
  set -f; set -- $1; set +f; shift 2
  case "${1:-}" in -u|--set-upstream) shift ;; esac
  # The order of git push: with no remote in the command, these two win over branch.<name>.remote.
  r="${1:-$(git -C "$ROOT" config "branch.$BRANCH.pushRemote" || git -C "$ROOT" config remote.pushDefault || git -C "$ROOT" config "branch.$BRANCH.remote")}"
  printf '%s' "${r:-origin}"
}

push_ok() {
  [ -n "$BRANCH" ] && [ "$BRANCH" != HEAD ] || return 1
  set -f; set -- $1; set +f; shift 2
  case "${1:-}" in -u|--set-upstream) shift ;; esac
  case $# in
    0) implicit_push_ok ;;
    1) grep -Fqx -- "$1" < <(git -C "$ROOT" remote) && implicit_push_ok ;;
    2) grep -Fqx -- "$1" < <(git -C "$ROOT" remote) && [ "$2" = "$BRANCH" ] ;;
    *) return 1 ;;
  esac
}

# A comment is a message to people, so it has no gate action: it always asks.
forge_action() {
  case "$1 ${2:-} ${3:-}" in "gh pr create"|"glab mr create") echo pr ;; esac
}

# The branch and config tests of a direct push or PR, before its items. A failure leaves GATE_WHY and GATE_TAG.
direct_ready() {
  local def; def="$(default_branch "$ROOT")"
  GATE_WHY="Evidence gate: no default branch is known (no origin/HEAD, main or master)."; GATE_TAG=direct-no-default
  [ -n "$def" ] || return 1
  GATE_WHY="Evidence gate: this is a shared branch, and a push or a PR of it with no open /flow task always needs a yes."; GATE_TAG=direct-branch
  case "$BRANCH" in "$def"|main|master|develop|staging|prod|production|release*) return 1 ;; esac
  [ "$1" = push ] || return 0
  GATE_WHY="Evidence gate: push.followTags is set, so this push can send tags."; GATE_TAG=direct-tags
  [ "$(git -C "$ROOT" config --type=bool push.followTags 2>/dev/null)" != true ]
}

# Each failure past mode ask leaves its reason in GATE_WHY and its tag in GATE_TAG, and gives the ask.
# The tag of a miss holds only the item names: the text can hold a task key or a path.
gate_passes() {
  local out base prefix="" action="$1" line="${2:-}"
  GATE_WHY=""; GATE_TAG=""
  [ -n "$ROOT" ] || return 1
  if [ -z "$HOOK_SESSION" ]; then
    [ "$(gate_mode "$ROOT" "$1")" = ask ] && return 1
    GATE_WHY="Evidence gate: the hook input has no session id, so no task binding can be tested."; GATE_TAG=no-session
    return 1
  fi
  if action_direct "$ROOT" "$1"; then
    direct_ready "$1" || return 1
    prefix="direct-"; GATE_MODE=direct; GATE_TASK=""; GATE_ITEMS="check tests risk"
    set -- direct "$ROOT" "$(harness_cmd "$ROOT" full)" "$(trusted_harness "$ROOT")" "$([ "$1" = push ] && push_remote "$2")"
    if [ "$action" = pr ]; then
      GATE_WHY="Evidence gate: the base branch of the PR cannot be read from the command; give it one time, as --base <branch> or --target-branch <branch>."; GATE_TAG=direct-pr-base
      base="$(pr_base 2>/dev/null)" || return 1
      # With no base flag, gh takes this config before the default branch.
      [ -n "$base" ] || [[ "$line" != "gh "* ]] || [ -z "$(git -C "$ROOT" config "branch.$BRANCH.gh-merge-base")" ] || return 1
      set -- "$@" "${base:-$(default_branch "$ROOT")}"
    fi
  else
    gate_ready "$ROOT" "$1" "$BRANCH" "$HOOK_SESSION" || return 1
    GATE_ITEMS="check review measures tests scope risk"
    set -- gate "$ROOT" "$(tfield key "$GATE_TASK")" "$(harness_cmd "$ROOT" full)" \
      "$(trusted_harness "$ROOT")" "$1" "$([ "$1" = push ] && push_remote "$2")"
  fi
  if [ "$action" = push ] && ! implicit_push_ok; then
    GATE_WHY="Evidence gate: push.default or a remote.<name>.push or mirror setting can send this push to another branch."; GATE_TAG="${prefix}push-config"
    return 1
  fi
  GATE_WHY="Evidence gate: guard-outbound could not compute the items."; GATE_TAG="${prefix}items-error"
  out="$(python3 "$HOOK_DIR/_measures.py" "$@" 2>/dev/null)"
  case "$?" in
    0) [[ "$out" == "  "?* ]] || return 1 ;;
    1) [ -n "$out" ] || return 1
       GATE_WHY="$out"; GATE_TAG="${prefix}gate-other"
       case "$out" in
         "Evidence gate miss"*) GATE_TAG="${prefix:-miss-}$(printf '%s' "${out%% (*}" | sed 's/.*— //; s/, /-/g' | tr 'A-Z' 'a-z')" ;;
         *"has no go record"*) GATE_TAG=no-go ;;
         *"does not name"*) GATE_TAG=go-action ;;
         *"not the tree of HEAD"*) GATE_TAG="${prefix}dirty-tree" ;;
         *"is not on the remote"*) GATE_TAG=direct-pr-remote ;;
         *"no known commit of the remote"*|*"no fetched ref of the base"*) GATE_TAG=direct-range ;;
         *"no open task judges"*) GATE_TAG=direct-task ;;
         *"older than the task base"*) GATE_TAG=old-commits ;;
       esac
       return 1 ;;
    *) return 1 ;;
  esac
  GATE_WHY=""; GATE_TAG=""; GATE_VALUES="$out"
}

# A miss in mode task denies once for each action and HEAD in a session, so an unattended run reports
# instead of waiting at a prompt. The repeat asks, so the user's yes has a path. Both lines keep the tag.
gate_miss() {
  local seen head next why
  seen="$HOME/.agentic/sessions/$HOOK_SESSION.gate"; head="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null)"
  if [ -n "$HOOK_SESSION" ] && [ -n "$head" ] && ! grep -qxF "$1 $head" "$seen" 2>/dev/null \
    && mkdir -p "${seen%/*}" && printf '%s %s\n' "$1" "$head" >> "$seen"; then
    log_ask "$(jstr "${2:0:160}" 2>/dev/null)" ask "$3"
    notice "$1 waits for a yes. ${2:0:200}"
    why="$2"; next="Do not retry now: put the push or PR proposal and this reason in the report, and run the same command again only after the user says yes, when it will ask."
    # The first sentence names the plain command. The rest asks for a yes first, which the plain command does not need.
    [ "$3" != not-plain ] || { why="${2%%. *}."; next="Run that plain command alone, now. If the work needs this other form, such as a tag push, put the push or PR proposal and this reason in the report, and run this form again only after the user says yes, when it will ask."; }
    deny "$why $next" -
  fi
  ask "$2" "$3"
}

# With a mode of task, the miss says why the gate could not judge the command. With ask the text stays.
plain_ask() {
  [ -n "$ROOT" ] && [ "$(gate_mode "$ROOT" "$1")" != ask ] || ask "$2"
  case "$1" in
    push) gate_miss push "Evidence gate: the command is not one plain push; run \`git push -u <remote> <branch>\` alone. $2" not-plain ;;
    *) gate_miss pr "Evidence gate: the command is not one plain PR create; run \`gh pr create\` or \`glab mr create\` alone. $2" not-plain ;;
  esac
}

notice() {
  ( if command -v osascript >/dev/null; then
      osascript -e 'on run a' -e 'display notification (item 1 of a) with title "agentic"' -e 'end run' "$1"
    elif command -v notify-send >/dev/null; then notify-send agentic "$1"; fi ) >/dev/null 2>&1 &
}

if seg '^git push( |$)'; then
  PLAIN="$([ -n "$ROOT" ] && plain_push 2>/dev/null)" && { CMD="$PLAIN"; segments "$CMD"; }
  elsewhere && plain_ask push "$PUSHASK"
  while IFS= read -r line; do
    case "$line" in "git push"|"git push "*) push_ok "$line" || plain_ask push "$PUSHASK"; GATED+="push"$'\t'"$line"$'\t'"$PUSHASK"$'\n' ;; esac
  done <<< "$SEGS"
fi
seg '^git send-email( |$)' && ask "This sends email. Confirm the recipients and the patch first."

while IFS= read -r line; do
  set -f; set -- $line; set +f
  case "${1:-}" in
    gh|glab)
      forge_reads "$line" "${2:-}" "${3:-}" && continue
      # For api, $3 is the API path, which would put a repo name in the global ask log.
      FORGECMD="$1 ${2:-}"; [ "${2:-}" = api ] || FORGECMD+=" ${3:-}"
      FORGEASK="'$FORGECMD' can write to $([ "$1" = gh ] && echo GitHub || echo GitLab), where others will see it. Confirm the exact target and content first."
      ACTION="$(forge_action "$1" "${2:-}" "${3:-}" "$line")"
      [ -n "$ACTION" ] || ask "$FORGEASK"
      elsewhere && plain_ask "$ACTION" "$FORGEASK"
      GATED+="$ACTION"$'\t'"$line"$'\t'"$FORGEASK"$'\n' ;;
    curl|wget|http|xh)
      grep -Eiq ' (-d|--data[a-z-]*|-F|--form[a-z-]*|-T|--upload-file|--json|--post-data|--post-file|--body-data)( |=|$)| (-X|--request|--method)( |=)?(POST|PUT|PATCH|DELETE)( |$)|^(http|xh) (POST|PUT|PATCH|DELETE) ' <<<"$line" \
        && ! local_only "$line" \
        && ask "This sends data to a remote API. Confirm the endpoint and the payload first." ;;
    # ssh alone passes: it is mostly a read, and a remote command it runs is out of reach here.
    scp|rsync)
      remote_arg "${@:2}" && ! local_only "$line" \
        && ask "This copies files to another machine. Confirm the host and the files first." ;;
    sftp)
      ask "This copies files to another machine. Confirm the host and the files first." ;;
    nc|ncat)
      # A listener names only ports; a word that is not a number is a host. A redirect is no host.
      NCARGS="$(sed -E 's/ [0-9]*[<>]+(&[0-9-]*| *[^ ]*)//g' <<<" ${*:2}")"
      grep -Eq ' [^- 0-9/][^ ]*| [0-9][^ ]*[^ 0-9]' <<<"$NCARGS" && ! local_only "$line" \
        && ask "This sends data to another machine. Confirm the host and the data first." ;;
    npm|pnpm|yarn|cargo|twine|gem|docker)
      case "$1 ${2:-} ${3:-}" in
        "npm publish "*|"pnpm publish "*|"yarn publish "*|"yarn npm publish"|"cargo publish "*|"twine upload "*|"gem push "*)
          [[ " $line " == *" --dry-run "* ]] || ask "This publishes a package. Confirm the package and the registry first." ;;
        "docker push "*|"docker image push")
          ask "This pushes an image to a registry. Confirm the image and the registry first." ;;
      esac ;;
  esac
done <<< "$SEGS"

[ -n "$GATED" ] || exit 0

# An allow covers the whole command, so every segment must be a gated action, past one leading cd
# that plain_gated judges.
FIRSTWHY="$(printf '%s' "$GATED" | head -1 | cut -f3)"
NSEGS="$(printf '%s\n' "$SEGS" | grep -c .)"; [[ "$SEGS" != "cd "* ]] || NSEGS=$((NSEGS - 1))
{ [ "$NSEGS" = "$(printf '%s' "$GATED" | grep -c .)" ] \
  && plain_gated 2>/dev/null; } || plain_ask "$(printf '%s' "$GATED" | head -1 | cut -f1)" "$FIRSTWHY"

# Judged in full before anything is written: one asking segment means no Log line and no allow.
PASSED=""
while IFS=$'\t' read -r action line why; do
  [ -n "$action" ] || continue
  gate_passes "$action" "$line" || { [ -z "$GATE_WHY" ] || gate_miss "$action" "$GATE_WHY $why" "$GATE_TAG"; ask "$why"; }
  PASSED+="$action"$'\t'"$GATE_MODE"$'\t'"$line"$'\n'
done <<< "$GATED"

NOW="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
GHEAD="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null)"
[ -z "$GATE_TASK" ] || [ -z "$(tail -c1 "$GATE_TASK")" ] || printf '\n' >> "$GATE_TASK"
while IFS=$'\t' read -r action mode line; do
  [ -n "$action" ] || continue
  WHAT="${line:0:80}"; REMOTE=""
  if [ "$action" = push ]; then
    REMOTE="$(push_remote "$line")"
    OLD="$(git -C "$ROOT" rev-parse -q --verify "refs/remotes/$REMOTE/$BRANCH" 2>/dev/null)"
    WHAT="$REMOTE $BRANCH ${OLD:+${OLD:0:7}..}${GHEAD:0:7}${OLD:+ ($(git -C "$ROOT" rev-list --count "$OLD..$GHEAD" 2>/dev/null) commits)}"
  fi
  WHAT+=", tree $(python3 "$HOOK_DIR/_records.py" tree "$ROOT" HEAD 2>/dev/null | cut -c1-7)"
  [ -z "$GATE_TASK" ] || printf -- '- %s gate — %s passed, mode %s: %s\n%s\n' "$NOW" "$action" "$mode" "$WHAT" "$GATE_VALUES" >> "$GATE_TASK"
  python3 "$HOOK_DIR/_measures.py" passed "$ROOT" "$action" "$GHEAD" "$BRANCH" "$REMOTE" "$GATE_ITEMS" >/dev/null 2>&1
  notice "$action passed the evidence gate with no yes: $WHAT"
done <<< "$PASSED"
allow "Gate passed for $([ -n "$GATE_TASK" ] && printf 'task %s' "$(tfield key "$GATE_TASK")" || printf 'a branch with no task'): $(printf '%s' "$PASSED" | cut -f1 | tr '\n' ' ')"

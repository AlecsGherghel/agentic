#!/usr/bin/env bash
# "ask" prompts even when the command is otherwise allowed, which is the
# point: auto mode had been posting PR comments on its own. Matching is per
# command segment, so a bash -c wrapper is caught and prose about one is not.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled guard-outbound && exit 0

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

# A hook's ask fires even after "don't ask again", which only writes an allow
# rule; without this every unlisted tool asked on every call, forever.
allowed() {
  local proj="${CLAUDE_PROJECT_DIR:-$(repo_root)}" f
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" "${proj:-$HOOK_CWD}/.claude/settings.json" "${proj:-$HOOK_CWD}/.claude/settings.local.json"; do
    [ -f "$f" ] && jq -r '.permissions.allow[]?' "$f" 2>/dev/null
  done | grep -Fqx -e "$1" -e "${1%__*}" -e "${1%__*}__*"
}

forge_reads() {
  local line="$1" group="${2:-}" verb="${3:-}"
  case "$group" in
    ""|auth|config|alias|extension|completion|help|version|status|search|browse|-*) return 0 ;;
    api)
      if printf '%s' "$line" | grep -Eq ' graphql( |$)'; then
        ! printf '%s' "$line" | grep -Eiq 'mutation'
      else
        ! printf '%s' "$line" | grep -Eiq ' (-X|--method)( |=)?(POST|PUT|PATCH|DELETE)( |$)| (-[fF]|--field|--raw-field|--input)( |=|[^ -])'
      fi
      return ;;
  esac
  case "$verb" in
    ""|view|list|ls|diff|checks|check|status|search|browse|download|watch|checkout|clone|verify|trace|get|-*) return 0 ;;
  esac
  return 1
}

local_only() {
  local hosts
  hosts="$(printf '%s' "$1" | grep -oiE 'https?://[^/: ]+' | sed -E 's#^[a-zA-Z]+://##')"
  [ -n "$hosts" ] || hosts="$(printf '%s' "$1" | grep -oE ' (localhost|127\.[0-9.]+|0\.0\.0\.0)(:|/| |$)' | tr -d ' :/')"
  [ -n "$hosts" ] || return 1
  ! printf '%s\n' "$hosts" | grep -vEiq '^(localhost|127\.[0-9.]+|0\.0\.0\.0|\[::1\]|host\.docker\.internal|.*\.(localhost|local|test))$'
}

TOOL="$(jqr '.tool_name')"
case "$TOOL" in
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

load_segments '(^|[^A-Za-z])(git|gh|glab|curl|wget|http|xh)([^A-Za-z]|$)' || exit 0

seg '^git push( |$)' && ask "This pushes to a remote. Show the branch and the commits, then get an explicit yes."
seg '^git send-email( |$)' && ask "This sends email. Confirm the recipients and the patch first."

while IFS= read -r line; do
  set -f; set -- $line; set +f
  case "${1:-}" in
    gh|glab)
      forge_reads "$line" "${2:-}" "${3:-}" \
        || ask "'$1 ${2:-} ${3:-}' can write to $([ "$1" = gh ] && echo GitHub || echo GitLab), where others will see it. Confirm the exact target and content first." ;;
    curl|wget|http|xh)
      printf '%s' "$line" | grep -Eiq ' (-d|--data[a-z-]*|-F|--form[a-z-]*|-T|--upload-file|--json|--post-data|--post-file|--body-data)( |=|$)| (-X|--request|--method)( |=)?(POST|PUT|PATCH|DELETE)( |$)|^(http|xh) (POST|PUT|PATCH|DELETE) ' \
        && ! local_only "$line" \
        && ask "This sends data to a remote API. Confirm the endpoint and the payload first." ;;
  esac
done <<< "$SEGS"

exit 0

#!/usr/bin/env bash
# "ask" prompts even when the command is otherwise allowed, which is the
# point: auto mode had been posting PR comments on its own. Matching is per
# command segment, so a bash -c wrapper is caught and prose about one is not.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled guard-outbound && exit 0

# Allow-lists of read verbs, not deny-lists of write verbs: a deny-list let
# calendar invites, Jira comments and `gh label create` through because their
# verbs were not on it. Leading words that repeat the server name are skipped.
read_only() {
  local server="${1#mcp__}" word
  server="_$(printf '%s' "${server%%__*}" | tr '[:upper:]' '[:lower:]' | tr '-' '_')_"
  for word in $(printf '%s' "${1##*__}" | sed -E 's/([a-z0-9])([A-Z])/\1_\2/g' | tr '[:upper:]' '[:lower:]' | tr '_' ' '); do
    case "$server" in *"_${word}_"*) continue ;; esac
    case "$word" in get|list|search|read|query|fetch|find|lookup|view|download|export|render) return 0 ;; esac
    return 1
  done
  return 1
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
  mcp__*)
    read_only "$TOOL" || ask "${TOOL} can act outside this machine. Confirm the target and the content first."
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

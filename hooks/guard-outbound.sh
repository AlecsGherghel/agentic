#!/usr/bin/env bash
# "ask" prompts even when the command is otherwise allowed, which is the
# point: auto mode had been posting PR comments on its own. Matching is per
# command segment, so a bash -c wrapper is caught and prose about one is not.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled guard-outbound && exit 0

# An allow-list of read verbs, not a deny-list of write verbs: a deny-list let
# calendar invites and Jira comments through because their verbs were not on
# it. Leading words that repeat the server name (slack_, ZohoMail_) are skipped.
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

TOOL="$(jqr '.tool_name')"
case "$TOOL" in
  mcp__claude-in-chrome__*) exit 0 ;;   # the extension asks per site itself
  mcp__*)
    read_only "$TOOL" || ask "${TOOL} can act outside this machine. Confirm the target and the content first."
    exit 0 ;;
esac

CMD="$(jqr '.tool_input.command')"
[ -n "$CMD" ] || exit 0
mentions "$CMD" '(^|[^A-Za-z])(git|gh|glab)([^A-Za-z]|$)' || exit 0   # fast path

SEGS="$(segments "$CMD")"
[ -n "$SEGS" ] || exit 0
seg() { printf '%s\n' "$SEGS" | grep -Eq "$1"; }

if   seg '^git[[:space:]]+([-a-zA-Z0-9=/._]+[[:space:]]+)*push'; then
  ask "This pushes to a remote. Show the branch and the commits, then get an explicit yes."
elif seg '^gh[[:space:]]+pr[[:space:]]+(comment|review|merge|close|reopen|edit|ready|create)'; then
  ask "This writes to a pull request on GitHub, where others will see it. Confirm the exact text and target first."
elif seg '^gh[[:space:]]+issue[[:space:]]+(comment|close|reopen|edit|create|delete|transfer|pin)'; then
  ask "This writes to a GitHub issue, where others will see it. Confirm the exact text and target first."
elif seg '^gh[[:space:]]+api' && seg '^gh[[:space:]]+api.*((-X|--method)[[:space:]]+(POST|PATCH|PUT|DELETE)|[[:space:]](-f|-F|--input|--raw-field)[[:space:]])'; then
  ask "This is a writing GitHub API call. Confirm the endpoint and the payload first."
elif seg '^gh[[:space:]]+(release|gist|secret|variable|ssh-key|gpg-key)[[:space:]]+(create|upload|delete|edit|set|add)'; then
  ask "This publishes to GitHub. Confirm before running it."
elif seg '^gh[[:space:]]+repo[[:space:]]+(create|delete|edit|rename|archive|sync|set-default|deploy-key)'; then
  ask "This changes a GitHub repository. Confirm before running it."
elif seg '^gh[[:space:]]+(workflow[[:space:]]+run|run[[:space:]]+(rerun|cancel)|cache[[:space:]]+delete)'; then
  ask "This triggers or cancels CI on GitHub. Confirm before running it."
elif seg '^glab[[:space:]]+(mr|issue)[[:space:]]+(create|note|comment|close|merge|update)'; then
  ask "This writes to GitLab, where others will see it. Confirm the exact text and target first."
fi

exit 0

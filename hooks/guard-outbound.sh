#!/usr/bin/env bash
# guard-outbound — PreToolUse (Bash and MCP tools). Forces an explicit
# confirmation for anything that leaves this machine: GitHub and GitLab writes,
# pushes, and chat or email sends.
#
# "ask" means the tool prompts even when the command is otherwise allowed —
# the point being that auto mode must never post on its own.
#
# Matching is per command segment (see _segments.py), so a wrapper like
# bash -c is still caught while prose that merely mentions a command is not.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled guard-outbound && exit 0

TOOL="$(jqr '.tool_name')"
case "$TOOL" in
  mcp__*send*|mcp__*post*|mcp__*reply*|mcp__*create_draft*|mcp__*forward*)
    ask "Outbound message via ${TOOL}. Confirm the recipient and the text before sending." ;;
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

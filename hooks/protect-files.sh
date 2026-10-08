#!/usr/bin/env bash
# protect-files — PreToolUse (Edit|Write). Blocks edits to secrets, lockfiles,
# git internals, and whatever the repo lists under `protected` in harness.yml.
#
# It deliberately does NOT try to tell a "harness write" from a normal edit:
# the event carries no skill identity (see ROADMAP 1.2). Skills limit their own
# write paths.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled protect-files && exit 0

FILE="$(jqr '.tool_input.file_path')"
[ -n "$FILE" ] || exit 0
BASE="$(basename "$FILE")"

case "$BASE" in
  .env.example|.env.sample|.env.template|.env.dist) exit 0 ;;
  .env|.env.*)
    deny "$BASE holds secrets. Edit it yourself, or put the change in .env.example instead." ;;
esac

case "$BASE" in
  package-lock.json|yarn.lock|pnpm-lock.yaml|poetry.lock|Cargo.lock|Gemfile.lock|composer.lock|uv.lock)
    deny "$BASE is generated. Change the manifest and let the package manager rewrite the lockfile." ;;
esac

case "$FILE" in
  */.git/*|.git/*) deny "That is inside .git/. Use git commands rather than editing repository internals." ;;
esac

ROOT="$(repo_root)"
if [ -n "$ROOT" ] && [ -f "$ROOT/.agentic/harness.yml" ]; then
  REL="${FILE#"$ROOT"/}"
  while IFS= read -r pat; do
    [ -n "$pat" ] || continue
    # shellcheck disable=SC2254
    case "$REL" in $pat) deny "$REL is listed under 'protected' in .agentic/harness.yml. Change it yourself, or remove it from that list." ;; esac
  done < <(sed -n '/^[[:space:]]*protected:/,/^[[:alpha:]]/p' "$ROOT/.agentic/harness.yml" | sed -n 's/^[[:space:]]*-[[:space:]]*//p' | tr -d '"'"'"'')
fi
exit 0

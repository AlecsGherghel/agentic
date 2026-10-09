#!/usr/bin/env bash
# Every rule matches a real command segment, never raw text: writing about a
# destructive command must not be treated as running it. Pushing is
# guard-outbound's job, not this one's.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled guard-git && exit 0

CMD="$(jqr '.tool_input.command')"
[ -n "$CMD" ] || exit 0
mentions "$CMD" '(^|[^A-Za-z])git([^A-Za-z]|$)' || exit 0     # fast path

SEGS="$(segments "$CMD")"
[ -n "$SEGS" ] || exit 0
seg() { printf '%s\n' "$SEGS" | grep -Eq "$1"; }

ROOT="$(repo_root)"
BRANCH=""; DEFAULT=""
if [ -n "$ROOT" ]; then
  BRANCH="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
  DEFAULT="$(git -C "$ROOT" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')"
  [ -n "$DEFAULT" ] || for c in main master; do
    git -C "$ROOT" show-ref --verify --quiet "refs/heads/$c" && DEFAULT="$c" && break
  done
fi
on_default() { [ -n "$BRANCH" ] && [ -n "$DEFAULT" ] && [ "$BRANCH" = "$DEFAULT" ]; }
dirty() { [ -n "$ROOT" ] && [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]; }

# --- rewriting history others rely on --------------------------------------
if seg '^git[[:space:]]+([-a-zA-Z0-9=/._]+[[:space:]]+)*push' && seg '^git[[:space:]]+.*(--force([[:space:]]|$)|[[:space:]]-f([[:space:]]|$))'; then
  if [ -n "$DEFAULT" ] && seg "^git[[:space:]]+push.*[[:space:]]$DEFAULT([[:space:]]|$)"; then
    deny "Force-pushing $DEFAULT rewrites history other people have. Push a feature branch, or use --force-with-lease on a branch only you use."
  elif on_default; then
    deny "You are on $DEFAULT and this force-pushes it, rewriting shared history. Switch to a feature branch first."
  fi
fi
[ -n "$DEFAULT" ] && seg "^git[[:space:]]+push.*[[:space:]]\+([^[:space:]]*:)?(refs/heads/)?$DEFAULT([[:space:]]|$)" \
  && deny "A leading + force-pushes $DEFAULT, rewriting history other people have. Push a feature branch instead."
seg '^git[[:space:]]+push.*--mirror' && deny "A mirror push can delete remote refs. Push the specific branch instead."
seg '^git[[:space:]]+push.*--delete' && ask  "This deletes a branch on the remote. Confirm the name first."

# --- destroying local work -------------------------------------------------
seg '^git[[:space:]]+reset.*--hard' \
  && deny "That discards uncommitted work irreversibly. Use 'git stash' to set it aside, or reset without the hard flag."
seg '^git[[:space:]]+clean.*[[:space:]]-[a-zA-Z]*f' \
  && deny "That deletes untracked files for good. List them with the dry-run flag first, then remove only what you mean to."
seg '^git[[:space:]]+checkout[[:space:]]+(--[[:space:]]+)?\.([[:space:]]|$)' && dirty \
  && deny "That throws away every uncommitted change in the tree. Stash them instead if they might matter."
seg '^git[[:space:]]+restore([[:space:]]+--[a-z]+)*[[:space:]]+\.([[:space:]]|$)' && dirty \
  && deny "That throws away every uncommitted change in the tree. Stash them instead if they might matter."
seg '^git[[:space:]]+stash[[:space:]]+clear' \
  && deny "That deletes every stash for good. Drop the specific one you no longer need with 'git stash drop'."
seg '^git[[:space:]]+branch.*[[:space:]]-D([[:space:]]|$)' \
  && deny "Deleting an unmerged branch loses its commits. Use the lowercase -d, which refuses when the branch is unmerged."

# --- the conventions this setup promises -----------------------------------
# Search the raw command, heredoc bodies included: the usual message form is
# -m "$(cat <<'EOF' ... EOF)", and segments() drops that body. Requiring a real
# commit segment is what keeps documentation about trailers from tripping this.
if seg '^git[[:space:]]+commit' && printf '%s\n' "$CMD" | grep -Eq 'Co-Authored-By|Co-authored-by|Generated with'; then
  deny "This machine's conventions forbid co-author and 'Generated with' trailers. Write the message without them."
fi

exit 0

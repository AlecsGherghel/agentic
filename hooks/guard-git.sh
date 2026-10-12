#!/usr/bin/env bash
# Every rule matches a real command segment, never raw text: writing about a
# destructive command must not be treated as running it. Pushing is
# guard-outbound's job, not this one's.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled guard-git && exit 0

load_segments '(^|[^A-Za-z])git([^A-Za-z]|$)' || exit 0

ROOT="$(repo_root)"
dirty() { [ -n "$ROOT" ] && [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]; }
has() { printf '%s' "$1" | grep -Eq "$2"; }
FORCE=' (--force|-[a-zA-Z]*f[a-zA-Z]*)( |$)'
DISCARD="That throws away every uncommitted change in the tree. Stash them instead if they might matter."

if seg '^git push( |$)'; then
  BRANCH=""; DEFAULT=""
  if [ -n "$ROOT" ]; then
    BRANCH="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
    DEFAULT="$(git -C "$ROOT" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')"
    [ -n "$DEFAULT" ] || for c in main master; do
      git -C "$ROOT" show-ref --verify --quiet "refs/heads/$c" && DEFAULT="$c" && break
    done
  fi
  if [ -n "$DEFAULT" ]; then
    TARGET="( |:)(refs/heads/)?$DEFAULT( |$)"
    seg "^git push( .*)?$FORCE" && seg "^git push .*$TARGET" \
      && deny "Force-pushing $DEFAULT rewrites history other people have. Push a feature branch, or use --force-with-lease on a branch only you use."
    seg "^git push( .*)?$FORCE" && [ "$BRANCH" = "$DEFAULT" ] \
      && deny "You are on $DEFAULT and this force-pushes it, rewriting shared history. Switch to a feature branch first."
    seg "^git push .* \+([^ ]*:)?(refs/heads/)?$DEFAULT( |$)" \
      && deny "A leading + force-pushes $DEFAULT, rewriting history other people have. Push a feature branch instead."
  fi
  seg '^git push( .*)? --mirror( |$)' && deny "A mirror push can delete remote refs. Push the specific branch instead."
  seg '^git push( .*)? (--delete|-d)( |$)|^git push .* :[^ ]+( |$)' && ask "This deletes a branch on the remote. Confirm the name first."
fi

seg '^git reset( .*)? --hard( |$)' \
  && deny "That discards uncommitted work irreversibly. Use 'git stash' to set it aside, or reset without the hard flag."
seg '^git stash clear( |$)' \
  && deny "That deletes every stash for good. Drop the specific one you no longer need with 'git stash drop'."

while IFS= read -r line; do
  case "$line" in
    "git clean "*)
      has "$line" "$FORCE" && ! has "$line" ' (--dry-run|-[a-zA-Z]*n[a-zA-Z]*)( |$)' \
        && deny "That deletes untracked files for good. List them with the dry-run flag first, then remove only what you mean to." ;;
    "git branch "*)
      { has "$line" ' -[a-zA-Z]*D'; } || { has "$line" ' (--delete|-[a-zA-Z]*d[a-zA-Z]*)( |$)' && has "$line" "$FORCE"; } \
        && deny "Deleting an unmerged branch loses its commits. Use the lowercase -d alone, which refuses when the branch is unmerged." ;;
    "git checkout "*)
      { has "$line" ' (-f|--force)( |$)' || has "$line" ' (\.|:/)( |$)'; } && dirty && deny "$DISCARD" ;;
    "git restore "*)
      has "$line" ' (\.|:/)( |$)' || continue
      has "$line" ' (--staged|-S)( |$)' && ! has "$line" ' (--worktree|-W)( |$)' && continue
      dirty && deny "$DISCARD" ;;
  esac
done <<< "$SEGS"

# The raw command, heredoc bodies included: the usual message form is
# -m "$(cat <<'EOF' ... EOF)", whose body segments() drops. Anchored to the
# start of a line or a -m value, so a subject that mentions trailers passes.
if seg '^git commit( |$)' && printf '%s\n' "$CMD" \
   | grep -Eiq "(^|-m[[:space:]]*[\"']?|--message[= ][\"']?)[^[:alnum:]]*(co-authored-by:|generated with|claude-session:|(https?://)?claude\.ai/[^[:space:]]*session)"; then
  deny "This machine's conventions forbid attribution trailers: co-author, 'Generated with', and session or transcript links. Write the message without them."
fi

exit 0

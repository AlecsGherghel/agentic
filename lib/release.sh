#!/usr/bin/env bash
# A rollback only moves the release worktree; it must never write to the main
# work tree, and a release sends nothing to a remote.
set -euo pipefail

TREE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RELEASE_DIR="$HOME/.agentic/release"

main_tree() { git -C "$TREE" worktree list --porcelain | awk '/^worktree /{print substr($0, 10); exit}'; }
physical() { (cd "$1" 2>/dev/null && pwd -P); }

version() {
  local live
  live="$(cat "$HOME/.agentic/repo" 2>/dev/null)" || { echo "not installed"; return; }
  if [ -d "$RELEASE_DIR" ] && [ "$(physical "$live")" = "$(physical "$RELEASE_DIR")" ]; then
    echo "$(git -C "$RELEASE_DIR" describe --tags --always)$([ -z "$(git -C "$RELEASE_DIR" status --porcelain)" ] || echo ' (changed)')"
  else
    echo "dev ($live)"
  fi
}

release() {
  local v="${1:-}" main head tagged
  [[ "$v" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: agentic release vMAJOR.MINOR.PATCH" >&2; exit 1; }
  main="$(main_tree)"
  git -C "$main" diff --quiet HEAD || { echo "release: $main has changes to tracked files; commit or stash them first" >&2; exit 1; }
  [ -z "$(git -C "$main" ls-files --others --exclude-standard)" ] || { echo "release: $main has untracked files that are not ignored; commit or remove them first" >&2; exit 1; }
  head="$(git -C "$main" rev-parse HEAD)"
  if tagged="$(git -C "$main" rev-parse -q --verify "refs/tags/$v^{commit}")" && [ "$tagged" != "$head" ]; then
    echo "release: tag $v is on another commit; to go back to it, run: agentic rollback $v" >&2; exit 1
  fi
  bash "$main/bin/agentic" build || { echo "release: build failed; no tag added" >&2; exit 1; }
  bash "$main/bin/agentic" test || { echo "release: tests failed; no tag added" >&2; exit 1; }
  [ -n "$tagged" ] || git -C "$main" tag "$v"
  if [ -d "$RELEASE_DIR" ]; then
    git -C "$RELEASE_DIR" checkout -q --detach "$v"
  else
    mkdir -p "$(dirname "$RELEASE_DIR")"
    git -C "$main" worktree add -q --detach "$RELEASE_DIR" "$v"
  fi
  bash "$RELEASE_DIR/install.sh"
  echo "released $v"
  echo "Restart the agent sessions that run now, so they load $v."
}

rollback() {
  local current target main
  [ -d "$RELEASE_DIR" ] || { echo "rollback: no release folder at $RELEASE_DIR; run agentic release <version> first" >&2; exit 1; }
  current="$(git -C "$RELEASE_DIR" describe --tags --exact-match 2>/dev/null)" || current=""
  if [ -n "${1:-}" ]; then target="$1"
  else
    target="$(git -C "$RELEASE_DIR" tag --list 'v*' --sort=v:refname | awk -v c="$current" '$0==c {print prev; exit} {prev=$0}')"
  fi
  [ -n "$target" ] || { echo "rollback: no version before ${current:-the current one}" >&2; exit 1; }
  git -C "$RELEASE_DIR" rev-parse -q --verify "refs/tags/$target" >/dev/null || { echo "rollback: no tag $target" >&2; exit 1; }
  git -C "$RELEASE_DIR" checkout -q -f --detach "$target"
  bash "$RELEASE_DIR/install.sh" || { echo "rollback: the install of $target failed; fix it, then run: agentic install" >&2; exit 1; }
  main="$(main_tree)"
  echo "rolled back ${current:-unknown} -> $target"
  echo "Not covered by the rollback:"
  echo "  agentic update    refresh the .agentic/ files of each project"
  echo "  restart the agent sessions that run now"
  echo "  $main/bin/agentic   use it when the old CLI has no release command"
}

case "${1:-}" in
  release)  release "${2:-}" ;;
  rollback) rollback "${2:-}" ;;
  version)  version ;;
  *) echo "usage: release.sh release <version> | rollback [version] | version" >&2; exit 1 ;;
esac

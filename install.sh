#!/usr/bin/env bash
# Must stay idempotent and must only ever remove what it created — people run
# this repeatedly over config dirs holding settings they care about. The
# environment variables are documented in README.md.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE="install"; PURGE=0; PROJECTS=0; DEV=0
for arg in "$@"; do
  case "$arg" in
    --doctor)    MODE="doctor" ;;
    --uninstall) MODE="uninstall" ;;
    --purge)     PURGE=1 ;;
    --projects)  PROJECTS=1 ;;
    --dev)       DEV=1 ;;
    *) echo "unknown option: $arg (use --doctor, --uninstall, --purge, --projects, --dev)" >&2; exit 1 ;;
  esac
done

CODEX_DIR="$HOME/.codex"
GEMINI_DIR="$HOME/.gemini"
AGENTIC_HOME="$HOME/.agentic"
RELEASE_DIR="$AGENTIC_HOME/release"
PREV_ROOT="$(cat "$AGENTIC_HOME/repo" 2>/dev/null || true)"
BIN_DIR="${AGENTIC_BIN_DIR:-$HOME/.local/bin}"
BIN_LINK="$BIN_DIR/agentic"
TOOLS="${AGENTIC_TOOLS:-claude,codex}"
BEGIN="# >>> agentic >>>"
END="# <<< agentic <<<"
IMPORT="@$REPO_ROOT/context/AGENTS.md"

want() { case ",$TOOLS," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }

. "$REPO_ROOT/lib/claude-dirs.sh"

# A skills/ that is a symlink already points at another managed dir's skills;
# that arrangement is the user's, so leave it alone.
inherited_skills() { [ -L "$1/skills" ]; }

link_file() {
  local target="$1" link="$2"
  mkdir -p "$(dirname "$link")"
  if [ -L "$link" ]; then ln -sfn "$target" "$link"
  elif [ -e "$link" ]; then
    mv "$link" "$link.pre-agentic.bak"; echo "  backed up $link -> $link.pre-agentic.bak"
    ln -s "$target" "$link"
  else ln -s "$target" "$link"; fi
}

# Written with cat, not mv, so a CLAUDE.md that is a symlink into dotfiles
# stays a symlink. Without both markers the block's extent is unknown, and
# rewriting would drop whatever follows the begin marker.
rewrite_block() {
  local file="$1"; shift
  awk "$@" "$file" > "$file.agentic.tmp" && cat "$file.agentic.tmp" > "$file"
  rm -f "$file.agentic.tmp"
}
has_block() {
  grep -qF "$BEGIN" "$1" 2>/dev/null || return 1
  grep -qF "$END" "$1" && return 0
  echo "  WARN $1 has '$BEGIN' but no '$END'; left untouched. Fix the markers by hand." >&2
  return 2
}

ensure_import() {
  local file="$1" rc=0
  mkdir -p "$(dirname "$file")"; touch "$file"
  has_block "$file" || rc=$?
  if [ "$rc" = 0 ]; then
    rewrite_block "$file" -v b="$BEGIN" -v e="$END" -v line="$IMPORT" '
      $0==b {print; print line; skip=1; next}
      $0==e {skip=0; print; next}
      skip!=1 {print}'
  elif [ "$rc" = 1 ]; then
    printf '\n%s\n%s\n%s\n' "$BEGIN" "$IMPORT" "$END" >> "$file"
  fi
}

report() {
  local link="$1"
  if [ -L "$link" ]; then echo "  ok   $link -> $(readlink "$link")"
  elif [ -e "$link" ]; then echo "  WARN $link exists, not a symlink"
  else echo "  MISS $link"; fi
}

# Links into the release folder or the last installed tree are ours too, so a
# switch between the work tree and the release folder leaves no dead link.
ours_target() {
  case "$1" in "$REPO_ROOT"/*|"$RELEASE_DIR"/*) return 0 ;; esac
  [ -n "$PREV_ROOT" ] && case "$1" in "$PREV_ROOT"/*) return 0 ;; esac
  return 1
}

remove_if_ours() {
  local link="$1"
  [ -L "$link" ] || return 0
  if ours_target "$(readlink "$link")"; then
    rm -f "$link"; echo "  removed $link"
    if [ -e "$link.pre-agentic.bak" ]; then mv "$link.pre-agentic.bak" "$link"; echo "    restored backup -> $link"; fi
  else echo "  kept    $link (not ours)"; fi
}

prune_dead_links() {
  local link
  for link in "$1"/*; do
    [ -L "$link" ] && [ ! -e "$link" ] || continue
    ours_target "$(readlink "$link")" && { rm -f "$link"; echo "  removed dead link $link"; }
  done
  return 0
}

purge_dir_links() {
  local dir="$1" link
  [ -d "$dir" ] || return 0
  for link in "$dir"/*; do [ -L "$link" ] && remove_if_ours "$link"; done
  rmdir "$dir" 2>/dev/null || true
}

remove_import_block() {
  local file="$1"
  [ -f "$file" ] && has_block "$file" || return 0
  rewrite_block "$file" -v b="$BEGIN" -v e="$END" '$0==b {skip=1; next} $0==e {skip=0; next} skip!=1 {print}'
  echo "  cleaned agentic import from $file"
  grep -q '[^[:space:]]' "$file" || { rm -f "$file"; echo "    $file emptied -> removed"; }
}

doctor() {
  echo "agentic doctor (repo: $REPO_ROOT, tools: $TOOLS)"
  echo "Version: $(bash "$REPO_ROOT/lib/release.sh" version 2>/dev/null || echo unknown)"
  # A --dev install links a work tree, whose changes are the point.
  if [ -n "$PREV_ROOT" ] && [ -d "$RELEASE_DIR" ] && [ "$(cd -P "$PREV_ROOT" 2>/dev/null && pwd)" = "$(cd -P "$RELEASE_DIR" && pwd)" ]; then
    n="$(git -C "$RELEASE_DIR" status --porcelain | grep -c .)" || true
    if [ "$n" = 0 ]; then echo "  ok   $RELEASE_DIR matches its release tag"
    else echo "  MISS $RELEASE_DIR has $n changed file(s), live in every session; see git -C $RELEASE_DIR status, then put the change in the repo and run agentic release <version>, or undo it and run agentic rollback <version>"; fi
  fi
  echo "Dependencies:"
  for dep in node git python3 jq; do
    if [ "$dep" = python3 ] && ! python3 -c 'import json' >/dev/null 2>&1; then echo "  MISS python3 is required — the guard hooks ask for every command they cannot parse"
    elif command -v "$dep" >/dev/null 2>&1; then echo "  ok   $dep ($(command -v "$dep"))"
    elif [ "$dep" = "jq" ]; then echo "  WARN jq missing — hooks fall back to python3 for parsing"
    else echo "  MISS $dep is required"; fi
  done
  if want claude; then
    while IFS= read -r dir; do
      [ -n "$dir" ] || continue
      echo "Claude config dir: $dir"
      if inherited_skills "$dir"; then
        echo "  ok   $dir/skills -> $(readlink "$dir/skills") (inherited, left alone)"
      else
        for d in "$REPO_ROOT"/skills/*/; do [ -d "$d" ] && report "$dir/skills/$(basename "$d")"; done
      fi
      if [ -f "$dir/CLAUDE.md" ] && grep -qF "$BEGIN" "$dir/CLAUDE.md"; then echo "  ok   $dir/CLAUDE.md has agentic import"
      else echo "  MISS $dir/CLAUDE.md import"; fi
      for f in "$REPO_ROOT"/agents/*.md; do [ -e "$f" ] && report "$dir/agents/$(basename "$f")"; done
      report "$dir/output-styles/ste.md"
      node "$REPO_ROOT/lib/settings.mjs" status "$dir/settings.json" "$REPO_ROOT" || echo "  MISS $dir/settings.json could not be read"
    done < <(claude_dirs)
  fi
  if want codex; then
    echo "Codex skills:"
    for d in "$REPO_ROOT"/skills/*/; do [ -d "$d" ] && report "$CODEX_DIR/skills/$(basename "$d")"; done
    report "$CODEX_DIR/AGENTS.md"
    for f in "$REPO_ROOT"/agents/*.md; do [ -e "$f" ] && report "$CODEX_DIR/agents/$(basename "$f")"; done
    for f in "$CODEX_DIR"/prompts/*.md; do
      [ -L "$f" ] && case "$(readlink "$f")" in "$REPO_ROOT"/*) echo "  WARN stale prompt link $f (run install to migrate)" ;; esac
    done
  fi
  if want gemini; then
    echo "Gemini commands:"
    for f in "$REPO_ROOT"/dist/gemini/*.toml; do [ -e "$f" ] && report "$GEMINI_DIR/commands/$(basename "$f")"; done
    if [ -f "$GEMINI_DIR/GEMINI.md" ] && grep -qF "$BEGIN" "$GEMINI_DIR/GEMINI.md"; then echo "  ok   $GEMINI_DIR/GEMINI.md has agentic import"
    else echo "  MISS $GEMINI_DIR/GEMINI.md import"; fi
  fi
  echo "CLI:"
  report "$BIN_LINK"
  if [ "$PROJECTS" = "1" ]; then
    echo "Projects:"
    node "$REPO_ROOT/lib/projects.mjs" doctor
  fi
}

if [ "$MODE" = "doctor" ]; then
  # Exit 1 when any line is a MISS, so a script or CI can trust the exit code.
  doctor | awk '{ print } /^[[:space:]]*MISS / { miss = 1 } END { exit miss }' || exit 1
  exit 0
fi

if [ "$MODE" = "uninstall" ]; then
  echo "Uninstalling agentic (repo: $REPO_ROOT)"
  while IFS= read -r dir; do
    [ -n "$dir" ] || continue
    echo "Claude config dir: $dir"
    inherited_skills "$dir" || purge_dir_links "$dir/skills"
    purge_dir_links "$dir/agents"
    purge_dir_links "$dir/output-styles"
    remove_import_block "$dir/CLAUDE.md"
    node "$REPO_ROOT/lib/settings.mjs" remove "$dir/settings.json" "$REPO_ROOT" || FAILED=1
  done < <(claude_dirs)
  purge_dir_links "$CODEX_DIR/skills"
  purge_dir_links "$CODEX_DIR/agents"
  purge_dir_links "$CODEX_DIR/prompts"
  purge_dir_links "$GEMINI_DIR/commands"
  remove_if_ours "$CODEX_DIR/AGENTS.md"
  remove_if_ours "$BIN_LINK"
  remove_import_block "$GEMINI_DIR/GEMINI.md"
  if [ "$PROJECTS" = "1" ]; then
    echo "Registered projects:"
    node "$REPO_ROOT/lib/projects.mjs" remove --all
  fi
  rm -f "$AGENTIC_HOME/repo"
  if [ "$PURGE" = "1" ]; then
    # Read before the rm: REPO_ROOT can be the release folder that it deletes.
    MAIN="$(git -C "$REPO_ROOT" worktree list --porcelain 2>/dev/null | awk '/^worktree /{print substr($0, 10); exit}' || true)"
    rm -rf "$AGENTIC_HOME"; echo "  purged $AGENTIC_HOME"
    [ -z "$MAIN" ] || git -C "$MAIN" worktree prune 2>/dev/null || true
  elif [ -e "$AGENTIC_HOME/create-pr.defaults.yml" ]; then echo "  kept $AGENTIC_HOME/create-pr.defaults.yml (use --purge to remove)"; fi
  [ "$PROJECTS" = "1" ] || echo "Done. Project-level .agentic configs in your repos are untouched."
  exit "${FAILED:-0}"
fi

if ! python3 -c 'import json' >/dev/null 2>&1; then
  echo "install: python3 is required, and python3 -c 'import json' failed. Install python3, then run install again." >&2
  exit 1
fi

if [ "$DEV" = 0 ] && [ -d "$RELEASE_DIR" ] && [ "$(cd -P "$REPO_ROOT" && pwd)" != "$(cd -P "$RELEASE_DIR" && pwd)" ]; then
  echo "install: $RELEASE_DIR exists, so this tree is not the live one." >&2
  echo "  Run agentic release <version> to ship this tree, or install --dev to link it for a test." >&2
  exit 1
fi

echo "Installing agentic from $REPO_ROOT (tools: $TOOLS)"

if command -v git >/dev/null 2>&1 && [ ! -e "$REPO_ROOT/.git" ]; then
  ( cd "$REPO_ROOT" && git init -q ) && echo "  initialized git repo"
fi

node "$REPO_ROOT/lib/build.mjs"

if want claude; then
  while IFS= read -r dir; do
    [ -n "$dir" ] || continue
    echo "Claude config dir: $dir"
    if inherited_skills "$dir"; then
      echo "  skills inherited via $(readlink "$dir/skills") — left as is"
    else
      prune_dead_links "$dir/skills"
      for d in "$REPO_ROOT"/skills/*/; do [ -d "$d" ] && link_file "${d%/}" "$dir/skills/$(basename "$d")"; done
      echo "  linked skills"
    fi
    prune_dead_links "$dir/agents"
    for f in "$REPO_ROOT"/agents/*.md; do [ -e "$f" ] && link_file "$f" "$dir/agents/$(basename "$f")"; done
    link_file "$REPO_ROOT/output-styles/ste.md" "$dir/output-styles/ste.md"
    ensure_import "$dir/CLAUDE.md"
    node "$REPO_ROOT/lib/settings.mjs" merge "$dir/settings.json" "$REPO_ROOT" || FAILED=1
  done < <(claude_dirs)
fi

if want codex; then
  # Codex 0.134+ reads ~/.codex/skills/<name>/SKILL.md natively.
  prune_dead_links "$CODEX_DIR/skills"
  for d in "$REPO_ROOT"/skills/*/; do [ -d "$d" ] && link_file "${d%/}" "$CODEX_DIR/skills/$(basename "$d")"; done
  prune_dead_links "$CODEX_DIR/agents"
  for f in "$REPO_ROOT"/agents/*.md; do [ -e "$f" ] && link_file "$f" "$CODEX_DIR/agents/$(basename "$f")"; done
  link_file "$REPO_ROOT/context/AGENTS.md" "$CODEX_DIR/AGENTS.md"
  purge_dir_links "$CODEX_DIR/prompts"   # migrate off the old prompt translation
  echo "  linked Codex skills and agents"
fi

if want gemini; then
  prune_dead_links "$GEMINI_DIR/commands"
  for f in "$REPO_ROOT"/dist/gemini/*.toml; do [ -e "$f" ] && link_file "$f" "$GEMINI_DIR/commands/$(basename "$f")"; done
  ensure_import "$GEMINI_DIR/GEMINI.md"
  echo "  linked Gemini commands"
fi

if [ "$PROJECTS" = "1" ]; then
  echo "Registered projects:"
  node "$REPO_ROOT/lib/projects.mjs" update
fi

if [ -e "$BIN_LINK" ] && { [ ! -L "$BIN_LINK" ] || ! ours_target "$(readlink "$BIN_LINK")"; }; then
  echo "  WARN $BIN_LINK exists and is not our symlink; left untouched"
else
  mkdir -p "$BIN_DIR"; ln -sfn "$REPO_ROOT/bin/agentic" "$BIN_LINK"; echo "  linked CLI -> $BIN_LINK"
  case ":$PATH:" in *":$BIN_DIR:"*) ;; *) echo "  add $BIN_DIR to your PATH to run: agentic" ;; esac
fi

mkdir -p "$AGENTIC_HOME"
printf '%s\n' "$REPO_ROOT" > "$AGENTIC_HOME/repo"
if [ ! -f "$AGENTIC_HOME/create-pr.defaults.yml" ]; then
  cp "$REPO_ROOT/config/create-pr.defaults.yml" "$AGENTIC_HOME/create-pr.defaults.yml"
  echo "  installed defaults -> $AGENTIC_HOME/create-pr.defaults.yml"
fi

if [ -n "${FAILED:-}" ]; then echo "Done, with errors above. Fix them and re-run."; exit 1; fi
echo "Done. Verify with: $REPO_ROOT/bin/agentic doctor"

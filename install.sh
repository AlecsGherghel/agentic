#!/usr/bin/env bash
# Install (or verify) the agentic config at the user level for Claude Code,
# Codex CLI, and Gemini CLI. Idempotent: safe to re-run.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE="install"; PURGE=0
for arg in "$@"; do
  case "$arg" in
    --doctor)    MODE="doctor" ;;
    --uninstall) MODE="uninstall" ;;
    --purge)     PURGE=1 ;;
  esac
done

CLAUDE_DIR="$HOME/.claude"
CODEX_DIR="$HOME/.codex"
GEMINI_DIR="$HOME/.gemini"
AGENTIC_HOME="$HOME/.agentic"
BEGIN="# >>> agentic >>>"
END="# <<< agentic <<<"
IMPORT="@$REPO_ROOT/context/AGENTS.md"

# link_file <target> <linkpath> — create/refresh a symlink, backing up real files.
link_file() {
  local target="$1" link="$2"
  mkdir -p "$(dirname "$link")"
  if [ -L "$link" ]; then
    ln -sfn "$target" "$link"
  elif [ -e "$link" ]; then
    mv "$link" "$link.pre-agentic.bak"
    echo "  backed up $link -> $link.pre-agentic.bak"
    ln -s "$target" "$link"
  else
    ln -s "$target" "$link"
  fi
}

# ensure_import <file> — keep a managed @AGENTS.md import block in a context file.
ensure_import() {
  local file="$1"
  mkdir -p "$(dirname "$file")"; touch "$file"
  if grep -qF "$BEGIN" "$file"; then
    awk -v b="$BEGIN" -v e="$END" -v line="$IMPORT" '
      $0==b {print; print line; skip=1; next}
      $0==e {skip=0; print; next}
      skip!=1 {print}
    ' "$file" > "$file.agentic.tmp" && mv "$file.agentic.tmp" "$file"
  else
    printf '\n%s\n%s\n%s\n' "$BEGIN" "$IMPORT" "$END" >> "$file"
  fi
}

report() {
  local link="$1"
  if [ -L "$link" ]; then echo "  ok   $link -> $(readlink "$link")"
  elif [ -e "$link" ]; then echo "  WARN $link exists, not a symlink"
  else echo "  MISS $link"; fi
}

if [ "$MODE" = "doctor" ]; then
  echo "agentic doctor (repo: $REPO_ROOT)"
  echo "Claude skills:"
  for d in "$REPO_ROOT"/skills/*/; do [ -d "$d" ] && report "$CLAUDE_DIR/skills/$(basename "$d")"; done
  echo "Gemini commands:"
  for f in "$REPO_ROOT"/dist/gemini/*.toml; do [ -e "$f" ] && report "$GEMINI_DIR/commands/$(basename "$f")"; done
  echo "Codex prompts:"
  for f in "$REPO_ROOT"/dist/codex/*.md; do [ -e "$f" ] && report "$CODEX_DIR/prompts/$(basename "$f")"; done
  echo "Context files:"
  report "$CODEX_DIR/AGENTS.md"
  for f in "$CLAUDE_DIR/CLAUDE.md" "$GEMINI_DIR/GEMINI.md"; do
    if [ -f "$f" ] && grep -qF "$BEGIN" "$f"; then echo "  ok   $f has agentic import"; else echo "  MISS $f import"; fi
  done
  exit 0
fi

# remove_if_ours <linkpath> — remove a symlink only if it points into this repo,
# restoring a *.pre-agentic.bak backup if present. Leaves anything else alone.
remove_if_ours() {
  local link="$1"
  [ -L "$link" ] || return 0
  case "$(readlink "$link")" in
    "$REPO_ROOT"/*)
      rm -f "$link"; echo "  removed $link"
      if [ -e "$link.pre-agentic.bak" ]; then
        mv "$link.pre-agentic.bak" "$link"; echo "    restored backup -> $link"
      fi
      ;;
    *) echo "  kept    $link (not ours)" ;;
  esac
}

# purge_dir_links <dir> — remove every symlink in <dir> that points into this repo.
purge_dir_links() {
  local dir="$1" link
  [ -d "$dir" ] || return 0
  for link in "$dir"/*; do [ -L "$link" ] && remove_if_ours "$link"; done
}

# remove_import_block <file> — strip the managed @AGENTS.md block; delete the file
# if only whitespace remains.
remove_import_block() {
  local file="$1"
  [ -f "$file" ] || return 0
  grep -qF "$BEGIN" "$file" || return 0
  awk -v b="$BEGIN" -v e="$END" '
    $0==b {skip=1; next}
    $0==e {skip=0; next}
    skip!=1 {print}
  ' "$file" > "$file.agentic.tmp" && mv "$file.agentic.tmp" "$file"
  echo "  cleaned agentic import from $file"
  grep -q '[^[:space:]]' "$file" || { rm -f "$file"; echo "    $file emptied -> removed"; }
}

if [ "$MODE" = "uninstall" ]; then
  echo "Uninstalling agentic (repo: $REPO_ROOT)"
  purge_dir_links "$CLAUDE_DIR/skills"
  purge_dir_links "$GEMINI_DIR/commands"
  purge_dir_links "$CODEX_DIR/prompts"
  remove_if_ours "$CODEX_DIR/AGENTS.md"
  remove_import_block "$CLAUDE_DIR/CLAUDE.md"
  remove_import_block "$GEMINI_DIR/GEMINI.md"
  rm -f "$AGENTIC_HOME/repo"
  if [ "$PURGE" = "1" ]; then
    rm -rf "$AGENTIC_HOME"; echo "  purged $AGENTIC_HOME (incl. create-pr defaults)"
  elif [ -e "$AGENTIC_HOME/create-pr.defaults.yml" ]; then
    echo "  kept $AGENTIC_HOME/create-pr.defaults.yml (use --purge to remove)"
  fi
  echo "Done. Project-level .agentic configs in your repos are untouched."
  exit 0
fi

echo "Installing agentic from $REPO_ROOT"

# 0. make the source dir a git repo so it can be cloned to other machines.
if command -v git >/dev/null 2>&1 && [ ! -d "$REPO_ROOT/.git" ]; then
  ( cd "$REPO_ROOT" && git init -q ) && echo "  initialized git repo"
fi

# 1. build per-tool artifacts.
node "$REPO_ROOT/lib/build.mjs"

# 2. Claude skills — symlink source dirs (source is already SKILL.md).
for d in "$REPO_ROOT"/skills/*/; do [ -d "$d" ] && link_file "${d%/}" "$CLAUDE_DIR/skills/$(basename "$d")"; done

# 3. Gemini commands.
for f in "$REPO_ROOT"/dist/gemini/*.toml; do [ -e "$f" ] && link_file "$f" "$GEMINI_DIR/commands/$(basename "$f")"; done

# 4. Codex prompts.
for f in "$REPO_ROOT"/dist/codex/*.md; do [ -e "$f" ] && link_file "$f" "$CODEX_DIR/prompts/$(basename "$f")"; done

# 5. Shared context — Codex reads AGENTS.md directly; Claude/Gemini import it.
link_file "$REPO_ROOT/context/AGENTS.md" "$CODEX_DIR/AGENTS.md"
ensure_import "$CLAUDE_DIR/CLAUDE.md"
ensure_import "$GEMINI_DIR/GEMINI.md"

# 6. Global state: record the repo location + create-pr defaults.
mkdir -p "$AGENTIC_HOME"
printf '%s\n' "$REPO_ROOT" > "$AGENTIC_HOME/repo"   # so skills can find the framework
if [ ! -f "$AGENTIC_HOME/create-pr.defaults.yml" ]; then
  cp "$REPO_ROOT/config/create-pr.defaults.yml" "$AGENTIC_HOME/create-pr.defaults.yml"
  echo "  installed defaults -> $AGENTIC_HOME/create-pr.defaults.yml"
fi

echo "Done. Verify with: $REPO_ROOT/bin/agentic doctor"

#!/usr/bin/env bash
# Install (or verify) the agentic config at the user level for Claude Code,
# Codex CLI, and Gemini CLI. Idempotent: safe to re-run.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE="install"; [ "${1:-}" = "--doctor" ] && MODE="doctor"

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

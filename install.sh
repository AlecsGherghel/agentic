#!/usr/bin/env bash
# Must stay idempotent and must only ever remove what it created — people run
# this repeatedly over config dirs holding settings they care about. The
# environment variables are documented in README.md.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MODE="install"; PURGE=0; PROJECTS=0
for arg in "$@"; do
  case "$arg" in
    --doctor)    MODE="doctor" ;;
    --uninstall) MODE="uninstall" ;;
    --purge)     PURGE=1 ;;
    --projects)  PROJECTS=1 ;;
  esac
done

CODEX_DIR="$HOME/.codex"
GEMINI_DIR="$HOME/.gemini"
AGENTIC_HOME="$HOME/.agentic"
TOOLS="${AGENTIC_TOOLS:-claude,codex}"
BEGIN="# >>> agentic >>>"
END="# <<< agentic <<<"
IMPORT="@$REPO_ROOT/context/AGENTS.md"

want() { case ",$TOOLS," in *",$1,"*) return 0 ;; *) return 1 ;; esac; }

# claude_dirs — every Claude config dir we manage on this machine.
claude_dirs() {
  if [ -n "${AGENTIC_CLAUDE_DIRS:-}" ]; then printf '%s\n' ${AGENTIC_CLAUDE_DIRS}; return; fi
  local d
  for d in "$HOME/.claude" "$HOME"/.claude-*; do
    [ -d "$d" ] || continue
    [ -e "$d/.agentic-ignore" ] && continue
    if [ -f "$d/settings.json" ] || [ -f "$d/.claude.json" ] || [ -d "$d/sessions" ] || [ -d "$d/projects" ]; then
      printf '%s\n' "$d"
    fi
  done
}

# inherited_skills <dir> — true when <dir>/skills is a symlink (it already
# points at another managed dir's skills; leave the user's arrangement alone).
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

remove_if_ours() {
  local link="$1"
  [ -L "$link" ] || return 0
  case "$(readlink "$link")" in
    "$REPO_ROOT"/*)
      rm -f "$link"; echo "  removed $link"
      if [ -e "$link.pre-agentic.bak" ]; then mv "$link.pre-agentic.bak" "$link"; echo "    restored backup -> $link"; fi ;;
    *) echo "  kept    $link (not ours)" ;;
  esac
}

prune_dead_links() {
  local link
  for link in "$1"/*; do
    [ -L "$link" ] && [ ! -e "$link" ] || continue
    case "$(readlink "$link")" in "$REPO_ROOT"/*) rm -f "$link"; echo "  removed dead link $link" ;; esac
  done
  return 0
}

purge_dir_links() {
  local dir="$1" link
  [ -d "$dir" ] || return 0
  for link in "$dir"/*; do [ -L "$link" ] && remove_if_ours "$link"; done
  return 0
}

remove_import_block() {
  local file="$1"
  [ -f "$file" ] || return 0
  grep -qF "$BEGIN" "$file" || return 0
  awk -v b="$BEGIN" -v e="$END" '$0==b {skip=1; next} $0==e {skip=0; next} skip!=1 {print}' \
    "$file" > "$file.agentic.tmp" && mv "$file.agentic.tmp" "$file"
  echo "  cleaned agentic import from $file"
  grep -q '[^[:space:]]' "$file" || { rm -f "$file"; echo "    $file emptied -> removed"; }
}

# ---------------------------------------------------------------- doctor ---
if [ "$MODE" = "doctor" ]; then
  echo "agentic doctor (repo: $REPO_ROOT, tools: $TOOLS)"
  echo "Dependencies:"
  for dep in node git python3 jq; do
    if command -v "$dep" >/dev/null 2>&1; then echo "  ok   $dep ($(command -v "$dep"))"
    elif [ "$dep" = "jq" ]; then echo "  WARN jq missing — hooks fall back to python3 for parsing"
    elif [ "$dep" = "python3" ]; then echo "  WARN python3 missing — guards run in a noisier degraded mode"
    else echo "  MISS $dep is required"; fi
  done
  if want claude; then
    while read -r dir; do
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
      node "$REPO_ROOT/lib/settings.mjs" status "$dir/settings.json" "$REPO_ROOT"
    done < <(claude_dirs)
  fi
  if want codex; then
    echo "Codex skills:"
    for d in "$REPO_ROOT"/skills/*/; do [ -d "$d" ] && report "$CODEX_DIR/skills/$(basename "$d")"; done
    report "$CODEX_DIR/AGENTS.md"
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
  if [ "$PROJECTS" = "1" ]; then
    echo "Projects:"
    node "$REPO_ROOT/lib/projects.mjs" doctor
  fi
  exit 0
fi

# ------------------------------------------------------------- uninstall ---
if [ "$MODE" = "uninstall" ]; then
  echo "Uninstalling agentic (repo: $REPO_ROOT)"
  while read -r dir; do
    [ -n "$dir" ] || continue
    echo "Claude config dir: $dir"
    inherited_skills "$dir" || purge_dir_links "$dir/skills"
    purge_dir_links "$dir/agents"
    remove_import_block "$dir/CLAUDE.md"
    node "$REPO_ROOT/lib/settings.mjs" remove "$dir/settings.json" "$REPO_ROOT"
  done < <(claude_dirs)
  purge_dir_links "$CODEX_DIR/skills"
  purge_dir_links "$CODEX_DIR/prompts"
  purge_dir_links "$GEMINI_DIR/commands"
  remove_if_ours "$CODEX_DIR/AGENTS.md"
  remove_import_block "$GEMINI_DIR/GEMINI.md"
  rm -f "$AGENTIC_HOME/repo"
  if [ "$PURGE" = "1" ]; then rm -rf "$AGENTIC_HOME"; echo "  purged $AGENTIC_HOME"
  elif [ -e "$AGENTIC_HOME/create-pr.defaults.yml" ]; then echo "  kept $AGENTIC_HOME/create-pr.defaults.yml (use --purge to remove)"; fi
  echo "Done. Project-level .agentic configs in your repos are untouched."
  exit 0
fi

# ---------------------------------------------------------------- install --
echo "Installing agentic from $REPO_ROOT (tools: $TOOLS)"

if command -v git >/dev/null 2>&1 && [ ! -d "$REPO_ROOT/.git" ]; then
  ( cd "$REPO_ROOT" && git init -q ) && echo "  initialized git repo"
fi

node "$REPO_ROOT/lib/build.mjs"   # lints every skill; builds Gemini artifacts

if want claude; then
  while read -r dir; do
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
    ensure_import "$dir/CLAUDE.md"
    node "$REPO_ROOT/lib/settings.mjs" merge "$dir/settings.json" "$REPO_ROOT"
  done < <(claude_dirs)
fi

if want codex; then
  # Codex 0.134+ reads ~/.codex/skills/<name>/SKILL.md natively.
  prune_dead_links "$CODEX_DIR/skills"
  for d in "$REPO_ROOT"/skills/*/; do [ -d "$d" ] && link_file "${d%/}" "$CODEX_DIR/skills/$(basename "$d")"; done
  link_file "$REPO_ROOT/context/AGENTS.md" "$CODEX_DIR/AGENTS.md"
  purge_dir_links "$CODEX_DIR/prompts"   # migrate off the old prompt translation
  echo "  linked Codex skills"
fi

if want gemini; then
  for f in "$REPO_ROOT"/dist/gemini/*.toml; do [ -e "$f" ] && link_file "$f" "$GEMINI_DIR/commands/$(basename "$f")"; done
  ensure_import "$GEMINI_DIR/GEMINI.md"
  echo "  linked Gemini commands"
fi

if [ "$PROJECTS" = "1" ]; then
  echo "Registered projects:"
  node "$REPO_ROOT/lib/projects.mjs" update
fi

mkdir -p "$AGENTIC_HOME"
printf '%s\n' "$REPO_ROOT" > "$AGENTIC_HOME/repo"
if [ ! -f "$AGENTIC_HOME/create-pr.defaults.yml" ]; then
  cp "$REPO_ROOT/config/create-pr.defaults.yml" "$AGENTIC_HOME/create-pr.defaults.yml"
  echo "  installed defaults -> $AGENTIC_HOME/create-pr.defaults.yml"
fi

echo "Done. Verify with: $REPO_ROOT/bin/agentic doctor"

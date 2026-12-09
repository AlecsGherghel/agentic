# shellcheck shell=bash
claude_dirs() {
  local d list
  if [ -n "${AGENTIC_CLAUDE_DIRS:-}" ]; then
    IFS=: read -ra list <<< "$AGENTIC_CLAUDE_DIRS"
    for d in ${list[@]+"${list[@]}"}; do [ -n "$d" ] && printf '%s\n' "$d"; done
    return 0
  fi
  for d in "$HOME/.claude" "$HOME"/.claude-*; do
    [ -d "$d" ] || continue
    [ -e "$d/.agentic-ignore" ] && continue
    if [ -f "$d/settings.json" ] || [ -f "$d/.claude.json" ] || [ -d "$d/sessions" ] || [ -d "$d/projects" ]; then
      printf '%s\n' "$d"
    fi
  done
}

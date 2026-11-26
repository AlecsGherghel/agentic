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

#!/usr/bin/env bash
# The baseline goes under ~/.agentic/sessions/, outside every repo, so on-stop
# can tell whether a session changed anything without writing into the project.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled session-context && exit 0

EVENT="$(jqr '.hook_event_name')"; [ -n "$EVENT" ] || EVENT="SessionStart"
ROOT="$(repo_root)"
[ -n "$ROOT" ] || exit 0          # not a git repo (e.g. a workspace root): nothing to say

# Moving within the same repo must not re-baseline: that would hide this
# session's changes from on-stop.
if [ "$EVENT" = "CwdChanged" ] && [ -n "$HOOK_SESSION" ] \
   && grep -qF "\"root\": \"$ROOT\"" "$HOME/.agentic/sessions/$HOOK_SESSION.json" 2>/dev/null; then
  exit 0
fi

BRANCH="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
HEAD_SHA="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null)"
DIRTY="$(git -C "$ROOT" status --porcelain 2>/dev/null)"
DIRTY_N=$(printf '%s' "$DIRTY" | grep -c . || true)
TICKET="$(printf '%s' "$BRANCH" | grep -oE '[A-Z]+-[0-9]+' | head -1 || true)"

OUT="Repo $(basename "$ROOT") on branch ${BRANCH:-?}"
[ -n "$TICKET" ] && OUT="$OUT (ticket $TICKET)"
OUT="$OUT
Uncommitted files: ${DIRTY_N:-0}"
[ "${DIRTY_N:-0}" -gt 0 ] && OUT="$OUT
$(printf '%s' "$DIRTY" | head -10 | sed 's/^/  /')"
OUT="$OUT

Recent commits:
$(git -C "$ROOT" log --oneline -5 2>/dev/null | sed 's/^/  /')"

if [ -f "$ROOT/.agentic/context.md" ]; then
  OUT="$OUT

Project context: .agentic/context.md is present — read it before changing code."
fi

# /init-context records sources: as "file: sha256 of its first 4096 bytes";
# a stored prefix of any length counts as a match.
HY="$ROOT/.agentic/harness.yml"
if [ -f "$HY" ] && { command -v shasum || command -v sha256sum; } >/dev/null 2>&1; then
  STALE=""
  while read -r src want; do
    have="$([ -f "$ROOT/$src" ] && head -c 4096 "$ROOT/$src" | { shasum -a 256 2>/dev/null || sha256sum; })"
    case "$have" in "$want"*) ;; *) STALE="$STALE $src" ;; esac
  done < <(sed -n '/^sources:/,/^[^[:space:]#]/p' "$HY" | sed -nE 's/^[[:space:]]+([^:#[:space:]]+):[[:space:]]*"?([0-9a-f]{8,})"?.*/\1 \2/p')
  [ -n "$STALE" ] && OUT="$OUT

Project config may be stale — changed since .agentic/harness.yml was written:$STALE. Run /init-context --refresh."
fi

if [ -f "$ROOT/.docs/SESSION.md" ]; then
  OUT="$OUT

Handoff from the previous session (.docs/SESSION.md):
$(head -60 "$ROOT/.docs/SESSION.md" | sed 's/^/  /')"
fi

HANDOVERS="$(grep -l -E '^status:[[:space:]]*(in_progress|blocked)' "$ROOT"/.docs/*/HANDOVER_*.md 2>/dev/null || true)"
if [ -n "$HANDOVERS" ]; then
  OUT="$OUT

Tracks still open:"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    OUT="$OUT
  ${f#"$ROOT"/} — $(grep -m1 -E '^status:' "$f" | sed 's/^status:[[:space:]]*//')"
  done <<< "$HANDOVERS"
fi

# --- baseline, outside the repo -------------------------------------------
if [ -n "$HOOK_SESSION" ]; then
  mkdir -p "$HOME/.agentic/sessions"
  python3 - "$HOME/.agentic/sessions/$HOOK_SESSION.json" "$ROOT" "$BRANCH" "$HEAD_SHA" "$TICKET" <<'PY' 2>/dev/null || true
import json, os, sys, time, subprocess
path, root, branch, head, ticket = sys.argv[1:6]
prev = {}
if os.path.exists(path):
    try: prev = json.load(open(path))
    except Exception: prev = {}
dirty = subprocess.run(["git","-C",root,"status","--porcelain"],capture_output=True,text=True).stdout
entry = {"root": root, "branch": branch, "head": head, "ticket": ticket,
         "dirty": dirty, "started": prev.get("started", time.time()), "nudged": prev.get("nudged", False)}
json.dump(entry, open(path, "w"))
PY
fi

# --- session index, only where the harness is already in use ---------------
if [ -d "$ROOT/.docs" ] && [ -n "$HOOK_SESSION" ]; then
  EX="$ROOT/.git/info/exclude"
  if [ -f "$EX" ] && ! grep -qE '^/?\.docs/?$' "$EX"; then printf '/.docs/\n' >> "$EX"; fi
  mkdir -p "$ROOT/.docs/sessions"
  printf '{"session_id":"%s","branch":"%s","ticket":"%s","at":"%s"}\n' \
    "$HOOK_SESSION" "$BRANCH" "$TICKET" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ROOT/.docs/sessions/index.jsonl"
fi

context "$OUT" "$EVENT"

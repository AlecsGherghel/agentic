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

kb_index() {
  local f n line=""
  for f in "$1"/*.md; do
    [ -f "$f" ] || continue
    n="$(grep -cvE '^(#|[[:space:]]*$)' "$f" || true)"
    f="${f##*/}"; line="$line, ${f%.md} $n"
  done
  printf '%s' "${line#, }"
}
KB=""; IDX="$(kb_index "$ROOT/.agentic/kb")"
[ -n "$IDX" ] && KB="
  .agentic/kb: $IDX"
# Stop below $HOME: ~/.agentic belongs to the harness, not to a project group.
# git prints the resolved path, so compare it with the resolved $HOME.
H="$(cd "$HOME" 2>/dev/null && pwd -P)"; d="${ROOT%/*}"
while [ -n "$H" ] && [[ $d == "$H"/?* ]]; do
  IDX="$(kb_index "$d/.agentic/kb")"
  if [ -n "$IDX" ]; then KB="$KB
  ~${d#"$H"}/.agentic/kb: $IDX"; break; fi
  d="${d%/*}"
done
[ -n "$KB" ] && OUT="$OUT

Knowledge base, topic and fact count; read a topic file when the task needs it:$KB"

# An unread inbox is the only reason to nudge a kb that was never tended:
# a fresh kb from /init-context has nothing to tend yet.
if [ -d "$ROOT/.agentic/kb" ]; then
  TENDED="$(head -1 "$ROOT/.agentic/kb/.tended" 2>/dev/null | tr -d '[:space:]')"
  WEEK_AGO="$(date -u -v-7d +%F 2>/dev/null || date -u -d '7 days ago' +%F 2>/dev/null)"
  INBOX_N="$(grep -cvE '^(#|[[:space:]]*$)' "$ROOT/.agentic/kb/inbox.md" 2>/dev/null || true)"
  if { [ -n "$TENDED" ] && [[ $TENDED < $WEEK_AGO ]]; } || { [ -z "$TENDED" ] && [ "${INBOX_N:-0}" -gt 0 ]; }; then
    OUT="$OUT

The kb was last tended ${TENDED:-never}, and the inbox holds ${INBOX_N:-0} fact(s). Offer to run /kb-tend in this session."
  fi
fi

# settings.local.json wins over settings.json, so the first file that sets the key decides.
for f in settings.local.json settings.json; do
  [ -f "$ROOT/.claude/$f" ] || continue
  STYLE="$(jq -r '.outputStyle // empty' "$ROOT/.claude/$f" 2>/dev/null \
    || python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1])).get("outputStyle") or "")' "$ROOT/.claude/$f" 2>/dev/null)"
  [ -n "$STYLE" ] || continue
  [ "$STYLE" != ste ] && OUT="$OUT

Output style override: .claude/$f sets outputStyle \"$STYLE\", so this project does not use the ste style. Tell the user, and offer to delete the key."
  break
done

harness_changed "$ROOT" && OUT="$OUT

harness.yml changed since trusted; the hooks use the trusted copy. Run: agentic trust $ROOT"

# /init-context records sources: as "file: sha256 of its first 4096 bytes";
# a stored prefix of any length counts as a match. Read from the live file: it
# says how fresh that file is, not a setting a hook obeys.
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

TASKS=""; MINE="$(task_for_branch "$ROOT")"
while IFS= read -r f; do
  stage="$(tfield stage "$f")"; tier="$(tfield tier "$f")"
  case "$stage" in ''|merged|abandoned) continue ;; esac
  case "$stage" in
    sized) [ "$tier" = quick ] && next=edit || next=/workon ;;
    planned) next=implement ;; implementing) next=check ;; checked) next=review ;;
    reviewed) next='commit' ;; committed) next='pr' ;; in-pr) next='ci' ;; ci-red) next='/watch' ;;
    ci-green) next="comments or merge" ;; review-requested) next=/watch ;;
    *) next="" ;;
  esac
  pr="$(tfield pr "$f")"; case "$pr" in ''|null|'~') pr=none ;; esac
  line="  ${f#"$ROOT"/} — $(tfield key "$f") · $tier · stage $stage · pr $pr${next:+ · next: $next}"
  if [ "$tier" = steps ]; then
    step="$(tfield step "$f")"
    rows="$(awk -F'|' '/^## Steps/ { s = 1; next } /^## / { s = 0 }
      s && /^\|/ && $2 !~ /^[[:space:]]*-/ { if (n++) { k = $2; gsub(/^[ \t]+|[ \t]+$/, "", k); print k } }' "$f")"
    k="$([ -n "$step" ] && printf '%s\n' "$rows" | grep -nxF -- "$step" | head -1 | cut -d: -f1)"
    [ -n "$k" ] && line="$line · step $k of $(printf '%s\n' "$rows" | grep -c .): $step"
  elif [ "$f" = "$MINE" ]; then
    line="$line (this branch)"
  fi
  TASKS="$TASKS
$line"
done < <(ls -t "$ROOT"/.docs/*/TASK.md 2>/dev/null)
if [ -n "$TASKS" ]; then
  OUT="$OUT

Open /flow tasks:$TASKS
Resume with /flow."
fi

if [ "$EVENT" = SessionStart ] && [ "$(jqr '.source')" = compact ] && [ -n "$MINE" ]; then
  OUT="$OUT

Context was just compacted. Task $(tfield key "$MINE") on this branch is at stage $(tfield stage "$MINE"); its last Log lines:
$(awk '/^## Log/ { L = 1; next } L && /^## / { L = 0 } L && /^- / && !/ compacted$/ { print }' "$MINE" | tail -3 | sed 's/^/  /')"
fi

if [ -n "$HOOK_SESSION" ]; then
  mkdir -p "$HOME/.agentic/sessions"
  TREE=""
  if { [ -d "$ROOT/.agentic" ] || [ -d "$ROOT/.docs" ]; } && command -v python3 >/dev/null 2>&1; then
    TREE="$(python3 "$HOOK_DIR/_defs.py" tree "$ROOT" 2>/dev/null)"
  fi
  python3 -I - "$HOME/.agentic/sessions/$HOOK_SESSION.json" "$ROOT" "$BRANCH" "$HEAD_SHA" "$TICKET" "$DIRTY" "$TREE" "$HOOK_DIR" <<'PY' 2>/dev/null || true
import json, os, sys, time
path, root, branch, head, ticket, dirty, tree, hook_dir = sys.argv[1:9]
sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
sys.path.insert(0, hook_dir)
from _atomic import write_json
prev = {}
if os.path.exists(path):
    try: prev = json.load(open(path, encoding="utf-8"))
    except Exception: prev = {}
# Claude Code repeats SessionStart with the same id after a compaction; a new
# baseline then would hide every edit made before it from on-stop, and each
# once-per-session check would fire again. Another repo starts fresh.
same = prev.get("root") == root
if same:
    tree = prev.get("tree") or tree
    head = prev.get("head", head)
    dirty = prev.get("dirty", dirty)
entry = {"root": root, "branch": branch, "head": head, "ticket": ticket, "tree": tree,
         "dirty": dirty, "started": prev.get("started", time.time()), "nudged": prev.get("nudged", False)}
if same:
    entry.update((k, v) for k, v in prev.items() if k.endswith("_flagged"))
write_json(path, entry, ensure_ascii=False)
# The definitions index and the once-per-name files belong to the previous repo.
if prev.get("root") and prev["root"] != root:
    for ext in (".defs", ".dupes", ".callers_done"):
        try: os.remove(path[:-5] + ext)
        except OSError: pass
PY
  if [ -d "$ROOT/.agentic" ] && command -v python3 >/dev/null 2>&1; then
    MAP="$(python3 "$HOOK_DIR/_defs.py" map "$ROOT" "$HOME/.agentic/sessions/$HOOK_SESSION.defs" 2>/dev/null)"
    [ -n "$MAP" ] && OUT="$OUT

$MAP"
  fi
fi

if [ -d "$ROOT/.docs" ] && [ -n "$HOOK_SESSION" ]; then
  # Not when the repo tracks `.docs/`: it committed the folder on purpose, and
  # an exclude entry then hides every new `<KEY>/` folder, so a plan or handover
  # written this session goes uncommitted with nothing saying so. This fires on
  # SessionStart and on CwdChanged, so without the check it comes back as fast
  # as anyone deletes it.
  if ! git -C "$ROOT" ls-files --error-unmatch .docs >/dev/null 2>&1; then
    EX="$(git -C "$ROOT" rev-parse --path-format=absolute --git-path info/exclude 2>/dev/null)"
    if [ -f "$EX" ] && ! grep -qE '^/?\.docs/?$' "$EX"; then printf '/.docs/\n' >> "$EX"; fi
  fi
  mkdir -p "$ROOT/.docs/sessions"
  printf '{"session_id":%s,"branch":%s,"ticket":%s,"at":"%s"}\n' \
    "$(jstr "$HOOK_SESSION")" "$(jstr "$BRANCH")" "$(jstr "$TICKET")" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$ROOT/.docs/sessions/index.jsonl"
fi

context "$OUT" "$EVENT"

#!/usr/bin/env bash
# Nudges at most once per session, and only in repos that use the harness:
# an unrelated repo must not be asked about a file it does not keep.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled on-stop && exit 0

[ "$(jqr '.stop_hook_active')" = "true" ] && exit 0
[ -n "$HOOK_SESSION" ] || exit 0
BASE="$HOME/.agentic/sessions/$HOOK_SESSION.json"
[ -f "$BASE" ] || exit 0          # no baseline recorded: nothing to compare

# --- optional: the project's own quick check (opt in per repo) ------------
ROOT="$(repo_root)"
HY="$ROOT/.agentic/harness.yml"
if [ -n "$ROOT" ] && [ -f "$HY" ] && grep -qE '^[[:space:]]*stop_check:[[:space:]]*true' "$HY"; then
  if ! grep -q '"checked": *true' "$BASE" 2>/dev/null; then
    QUICK="$(sed -n '/^check:/,/^[A-Za-z]/p' "$HY" | sed -n 's/^[[:space:]]*quick:[[:space:]]*//p' | head -1 | sed 's/^"//; s/"$//')"
    if [ -n "$QUICK" ] && [ "$QUICK" != "~" ]; then
      OUT="$(cd "$ROOT" && eval "$QUICK" 2>&1)"; RC=$?
      python3 -c 'import json,sys
p=sys.argv[1]
d=json.load(open(p)); d["checked"]=True; json.dump(d,open(p,"w"))' "$BASE" 2>/dev/null || true
      if [ "$RC" -ne 0 ]; then
        block "The project's quick check failed, so this work is not done yet:

$(printf '%s' "$OUT" | tail -40)

Fix it, or say you are leaving it red on purpose — this will not ask again."
      fi
    fi
  fi
fi

REASON="$(python3 - "$BASE" <<'PY' 2>/dev/null
import json, os, subprocess, sys
p = sys.argv[1]
try: b = json.load(open(p))
except Exception: raise SystemExit
if b.get("nudged"): raise SystemExit
root = b.get("root") or ""
if not root or not os.path.isdir(root): raise SystemExit
# Only nudge where the harness is actually in use. A repo that has never been
# onboarded should not have every session end with a question about a handoff
# file it does not keep.
if not (os.path.isdir(os.path.join(root, ".docs")) or os.path.isdir(os.path.join(root, ".agentic"))):
    raise SystemExit
def git(*a):
    return subprocess.run(["git","-C",root,*a],capture_output=True,text=True).stdout
head, dirty = git("rev-parse","HEAD").strip(), git("status","--porcelain")
changed = head != (b.get("head") or "") or dirty != (b.get("dirty") or "")
if not changed: raise SystemExit
note = os.path.join(root, ".docs", "SESSION.md")
if os.path.exists(note) and os.path.getmtime(note) >= float(b.get("started", 0)): raise SystemExit
n_commits = len([l for l in git("log","--oneline",f'{b.get("head","")}..HEAD').splitlines() if l]) if b.get("head") else 0
n_dirty = len([l for l in dirty.splitlines() if l.strip()])
b["nudged"] = True
json.dump(b, open(p, "w"))
bits = []
if n_commits: bits.append(f"{n_commits} new commit(s)")
if n_dirty: bits.append(f"{n_dirty} uncommitted file(s)")
print(os.path.basename(root) + " now has " + " and ".join(bits) +
      " since this session started (from here or elsewhere), and .docs/SESSION.md "
      "was not updated. Run /handoff so the next session "
      "(or the next tool) starts from where you stopped. If the handoff is not "
      "wanted here, say so and finish — this will not ask again.")
PY
)"
[ -n "$REASON" ] && block "$REASON"
exit 0

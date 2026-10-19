#!/usr/bin/env bash
# Nudges at most once per session, and only in repos that use the harness:
# an unrelated repo must not be asked about a file it does not keep.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled on-stop && exit 0

[ "$(jqr '.stop_hook_active')" = "true" ] && exit 0
[ -n "$HOOK_SESSION" ] || exit 0
BASE="$HOME/.agentic/sessions/$HOOK_SESSION.json"
[ -f "$BASE" ] || exit 0

ROOT="$(repo_root)"
HY="$ROOT/.agentic/harness.yml"
if [ -n "$ROOT" ] && [ -f "$HY" ] && grep -qE '^[[:space:]]*stop_check:[[:space:]]*true' "$HY"; then
  if ! grep -q '"checked": *true' "$BASE" 2>/dev/null; then
    QUICK="$(sed -n '/^check:/,/^[A-Za-z]/p' "$HY" | sed -n 's/^[[:space:]]*quick:[[:space:]]*//p' | head -1 | sed 's/^"//; s/"$//')"
    if [ -n "$QUICK" ] && [ "$QUICK" != "~" ]; then
      OUT="$(cd "$ROOT" && eval "$QUICK" 2>&1)"; RC=$?
      python3 -c 'import json,sys
p=sys.argv[1]
d=json.load(open(p, encoding="utf-8")); d["checked"]=True; json.dump(d,open(p,"w",encoding="utf-8"),ensure_ascii=False)' "$BASE" 2>/dev/null || true
      if [ "$RC" -ne 0 ]; then
        block "The project's quick check failed, so this work is not done yet:

$(printf '%s' "$OUT" | tail -40)

Fix it, or say you are leaving it red on purpose — this will not ask again."
      fi
    fi
  fi
fi

LEAD=""; MIDRUN=""; UPDATED=""; TASK="$([ -n "$ROOT" ] && task_for_branch "$ROOT")"
if [ -n "$TASK" ]; then
  KEY="$(tfield key "$TASK")"; STAGE="$(tfield stage "$TASK")"; UPDATED="$(tfield updated_at "$TASK")"
  LEAD="Task $KEY is at stage $STAGE ($(tfield tier "$TASK") tier). "
  case "$STAGE" in sized|planned|implementing|checked|reviewed|committed) MIDRUN=1 ;; esac
  STAGES="sized planned implementing checked reviewed committed in-pr ci-red ci-green review-requested merged abandoned"
  case " $STAGES " in
    *" $STAGE "*) ;;
    *) block "Task $KEY: stage '$STAGE' is not a /flow stage ($STAGES). Fix stage: in $TASK before stopping." ;;
  esac
  TS='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
  BACK="$(awk -v ts="^- $TS " '/^## Log/ { L = 1; next } !L || $0 !~ ts { next }
    $2 < prev { print NR ": " $0; exit } { prev = $2 }' "$TASK")"
  [ -n "$BACK" ] && block "Task $KEY: Log timestamps run backwards at line ${BACK%%: *}: ${BACK#*: }. Every timestamp comes from date -u; fix $TASK before stopping."
fi

# No apostrophes anywhere in this heredoc: bash 3.2, which is what macOS ships,
# fails to parse one inside a quoted heredoc inside $( ).
REASON="$(python3 - "$BASE" "$LEAD" "$MIDRUN" "$UPDATED" "$HOOK_DIR" <<'PY' 2>/dev/null
import datetime, json, os, re, subprocess, sys
p, lead, midrun, updated, hook_dir = sys.argv[1:6]
try: b = json.load(open(p, encoding="utf-8"))
except Exception: raise SystemExit
root = b.get("root") or ""
if not root or not os.path.isdir(root): raise SystemExit
# Only speak where the harness is in use. A repo that has never been onboarded
# should not have every session end with a question about files it does not keep.
if not (os.path.isdir(os.path.join(root, ".docs")) or os.path.isdir(os.path.join(root, ".agentic"))):
    raise SystemExit

def git(*a):
    return subprocess.run(["git", "-C", root, *a], capture_output=True, text=True).stdout

base = b.get("head") or ""
head, dirty = git("rev-parse", "HEAD").strip(), git("status", "--porcelain")
if head == base and dirty.rstrip("\n") == (b.get("dirty") or "").rstrip("\n"): raise SystemExit
# After a rebase or a branch switch the baseline is not behind HEAD, so a diff
# against it would measure commits from another branch.
comparable = bool(base) and subprocess.run(["git", "-C", root, "merge-base", "--is-ancestor", base, "HEAD"],
                                           capture_output=True).returncode == 0
parts, save = [], False

added = removed = files = new = 0
if comparable:
    for line in git("diff", "--numstat", base, "--").splitlines():
        cols = line.split("\t")
        if len(cols) >= 2 and cols[0].isdigit():
            added += int(cols[0]); removed += int(cols[1] or 0); files += 1
    for rel in git("ls-files", "--others", "--exclude-standard").splitlines():
        if rel.startswith((".agentic/", ".docs/")): continue   # ours, not the project growing
        try:
            blob = open(os.path.join(root, rel), "rb").read(1 << 20)
        except OSError:
            continue
        if b"\0" in blob: continue
        added += blob.count(b"\n") + (1 if blob and not blob.endswith(b"\n") else 0)
        files += 1; new += 1

budget = 300
hy = os.path.join(root, ".agentic", "harness.yml")
if os.path.exists(hy):
    m = re.search(r"^budget:[ \t]*\n(?:[ \t]*#.*\n)*[ \t]+lines:[ \t]*([0-9]+|~)", open(hy).read(), re.M)
    if m and m.group(1) != "~": budget = int(m.group(1))
    if budget == 0: budget = None   # the only way to switch this off

if comparable and budget and added > budget and not b.get("growth_flagged"):
    b["growth_flagged"] = True; save = True
    parts.append(f"{os.path.basename(root)} grew by +{added} -{removed} lines across {files} file(s) "
                 f"({new} of them new) since this session started, over the {budget}-line budget. "
                 "Say whether that size is needed, or name what could come out — the lean pass "
                 "in /review finds specifics. This will not ask again.")

if not b.get("comments_flagged"):
    sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
    sys.path.insert(0, hook_dir)
    try:
        import _comments
        ac, at, bc, bt = _comments.measure(root)
    except Exception:
        ac = at = bc = bt = 0   # a broken measure must not cost the handoff nudge below
    base_share = bc / bt if bt else 0
    # With no baseline the doubling test is always true, so a share floor stands in for it.
    if at and ac / at > 2 * base_share and ac - 2 * base_share * at > 10 and (base_share or ac / at >= 0.10):
        b["comments_flagged"] = True; save = True
        parts.append(f"Comments are {ac / at:.0%} of the lines added since HEAD ({ac} of {at}), against "
                     f"{base_share:.0%} in those files at HEAD ({bc} of {bt}). Keep a comment only when "
                     "the code cannot say it: why the obvious way is wrong, a workaround, an invariant, "
                     "or a deliberate deviation; delete the rest. This will not ask again.")

# From the brief to the end gate a /flow run ends a turn at every subagent
# spawn and at both gates, and /flow runs /handoff itself after the end gate,
# so the nudge waits and keeps its one shot for between runs. Only for a task
# this session advanced: one left at a gate must not silence later sessions.
try:
    advanced = datetime.datetime.strptime(updated, "%Y-%m-%dT%H:%M:%SZ").replace(
        tzinfo=datetime.timezone.utc).timestamp() >= int(float(b.get("started", 0)))
except ValueError:
    advanced = False
note = os.path.join(root, ".docs", "SESSION.md")
if not (midrun and advanced) and not (os.path.exists(note) and os.path.getmtime(note) >= float(b.get("started", 0))) and not b.get("nudged"):
    n_commits = len([l for l in git("log", "--oneline", f"{base}..HEAD").splitlines() if l]) if comparable else 0
    bits = []
    if n_commits: bits.append(f"{n_commits} new commit(s)")
    n_dirty = len([l for l in dirty.splitlines() if l.strip()])
    if n_dirty: bits.append(f"{n_dirty} uncommitted file(s)")
    if bits:
        b["nudged"] = True; save = True
        parts.append(lead + os.path.basename(root) + " now has " + " and ".join(bits) +
                     " since this session started (from here or elsewhere), and .docs/SESSION.md "
                     "was not updated. Run /handoff so the next session (or the next tool) starts "
                     "from where you stopped. If the handoff is not wanted here, say so and finish "
                     "— this will not ask again.")

if save: json.dump(b, open(p, "w", encoding="utf-8"), ensure_ascii=False)
print("\n\n".join(parts))
PY
)"
[ -n "$REASON" ] && block "$REASON"
exit 0

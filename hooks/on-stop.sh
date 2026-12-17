#!/usr/bin/env bash
# Nudges at most once per session, and only in repos that use the harness:
# an unrelated repo must not be asked about a file it does not keep.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled on-stop && exit 0

# Detached with every stream closed, so a slow or broken index never holds the stop.
TRANSCRIPT="$(jqr '.transcript_path')"
[ -f "$TRANSCRIPT" ] && (node "$HOOK_DIR/../lib/sessions.mjs" index "$TRANSCRIPT" </dev/null >/dev/null 2>&1 &)

ACTIVE="$(jqr '.stop_hook_active')"
[ -n "$HOOK_SESSION" ] || exit 0
BASE="$HOME/.agentic/sessions/$HOOK_SESSION.json"
[ -f "$BASE" ] || exit 0

ROOT="$(repo_root)"
if command -v shasum >/dev/null 2>&1; then SHA="shasum -a 256"; else SHA="sha256sum"; fi
SIG=""
# The tree at this stop, however it was edited. Untracked files by size and
# mtime, not content: hashing them cost seconds on a large repo.
if [ "$ACTIVE" != true ] && [ -n "$ROOT" ] && { [ -d "$ROOT/.docs" ] || [ -d "$ROOT/.agentic" ] || [ -d "$(main_root "$ROOT")/.agentic" ]; }; then
  # No commits yet: diff HEAD fails, so staged and unstaged changes stand in for it.
  SIG="$({ git -C "$ROOT" rev-parse HEAD
    git -C "$ROOT" diff --no-ext-diff --no-textconv HEAD 2>/dev/null ||
      { git -C "$ROOT" diff --no-ext-diff --no-textconv --cached; git -C "$ROOT" diff --no-ext-diff --no-textconv; }
    git -C "$ROOT" ls-files -z --others --exclude-standard | python3 -I -c 'import os, sys
root = os.fsencode(sys.argv[1])
for rel in sys.stdin.buffer.read().split(b"\0"):
    if rel and not rel.endswith(b"/"):
        try: st = os.stat(os.path.join(root, rel))
        except OSError: continue
        sys.stdout.buffer.write(rel + b" %d %d\n" % (st.st_size, st.st_mtime_ns))' "$ROOT"; } 2>/dev/null | $SHA | cut -d' ' -f1)"
fi
bset() { python3 -I -c 'import json,sys
sys.dont_write_bytecode=True; sys.path.insert(0, sys.argv[1])
from _atomic import write_json
p=sys.argv[2]
d=json.load(open(p, encoding="utf-8")); d[sys.argv[3]]=sys.argv[4]; write_json(p,d,ensure_ascii=False)' "$HOOK_DIR" "$BASE" "$1" "$2" 2>/dev/null || fault "the stop state was not written"; }
bseen() { grep -qF "\"$1\": " "$BASE" 2>/dev/null; }

# The runner gives a shell only to the command of the trusted copy, so an edit of an untrusted harness.yml
# cannot chain a command onto the check. It writes the check record with the real exit code.
# AGENTIC_STOP_CHECK_TIMEOUT exists for the smoke test only.
run_quick() { CLAUDE_CODE_SESSION_ID="$HOOK_SESSION" python3 "$HOOK_DIR/_records.py" check "$ROOT" quick "$1" \
  "$QT" on-stop "${AGENTIC_STOP_CHECK_TIMEOUT:-120}"; }

NOTICE=""; QOUT=""; QRC=0
HY="$ROOT/.agentic/harness.yml"; HF="$([ -n "$ROOT" ] && harness_file "$ROOT")"
if [ "$ACTIVE" = true ]; then :
elif [ -n "$ROOT" ] && harness_changed "$ROOT"; then
  bseen trust_noticed || { bset trust_noticed 1
    NOTICE="harness.yml changed since trusted; the hooks use the trusted copy. Run: agentic trust $ROOT"; }
elif [ -n "$SIG" ] && [ -f "$HF" ] && grep -qE '^[[:space:]]*stop_check:[[:space:]]*true' "$HF"; then
  if ! grep -qF "\"checked\": \"$SIG\"" "$BASE" 2>/dev/null; then
    QUICK="$(harness_cmd "$ROOT" quick)"; QT="$([ -n "$(trusted_harness "$ROOT")" ] && echo 1 || echo 0)"
    case "$QT:$QUICK" in
      ?:) ;;
      0:*[\;\|\<\>\$\`]*)
        bseen quick_refused || { bset quick_refused 1; fault "the check runner refused the check command of an untrusted harness.yml"
          NOTICE="stop_check with no trusted copy needs a command with no shell operators; run agentic trust, or put it in a script"; } ;;
      *)
        QOUT="$(run_quick "$QUICK" 2>&1)"; QRC=$?
        bset checked "$SIG"
        # The runner refused the command. Only the user can change it, so this is a notice and not a block.
        if [ "$QRC" = 2 ] && [[ "$QOUT" == *"Put the command in a script."* ]]; then
          QRC=0; QOUT=""
          bseen quick_refused || { bset quick_refused 1; fault "the check runner refused the check command of an untrusted harness.yml"
            NOTICE="stop_check with no trusted copy needs a command with no shell operators; run agentic trust, or put it in a script"; }
        fi ;;
    esac
  fi
fi

# A red record for this tree blocks 3 times, also when stop_hook_active is true: the stop directly
# after a block would pass otherwise. Claude Code ends a block chain after 8 in a row.
BOUND="$([ -n "$ROOT" ] && task_for_session "$ROOT" "$HOOK_SESSION")"
RED="$([ -n "$ROOT" ] && python3 "$HOOK_DIR/_records.py" red "$ROOT" "$HOOK_SESSION" "$([ -n "$BOUND" ] && echo 1 || echo 0)" 2>/dev/null)" || [ -z "$ROOT" ] || fault "the red check record was not read"
if [ -n "$RED" ]; then
  read -r RT RK RX <<<"$RED"
  RN="$(sed -n "s/.*\"red_blocks\": \"$RT \([0-9]*\)\".*/\1/p" "$BASE" | head -1)"; RN="${RN:-0}"
  if [ "$RN" -lt 3 ]; then
    bset red_blocks "$RT $((RN + 1))"
    block "The project's $RK check failed for this tree (exit $RX), so this work is not done yet. Attempt $((RN + 1)) of 3.${QOUT:+

$QOUT}

Fix the failure. Then run agentic check $RK alone, from the repo root."
  elif [ "$RN" -eq 3 ]; then
    bset red_blocks "$RT 4"
    RTASK="${BOUND:-$(task_for_branch "$ROOT")}"
    if [ -n "$RTASK" ]; then
      [ -z "$(tail -c 1 "$RTASK")" ] || echo >> "$RTASK"
      printf -- '- %s stop — red check (3 attempts)\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$RTASK"
    fi
  fi
elif [ "$QRC" -ne 0 ]; then
  block "The project's quick check failed, so this work is not done yet:

$QOUT"
fi
[ "$ACTIVE" = true ] && exit 0

LEAD=""; MIDRUN=""; UPDATED=""; TASK="$([ -n "$ROOT" ] && task_for_branch "$ROOT")"
BKEY="$([ -n "$BOUND" ] && tfield key "$BOUND")"
if [ -n "$TASK" ]; then
  KEY="$(tfield key "$TASK")"; STAGE="$(tfield stage "$TASK")"; UPDATED="$(tfield updated_at "$TASK")"
  LEAD="Task $KEY is at stage $STAGE ($(tfield tier "$TASK") tier). "
  case "$STAGE" in sized|planned|implementing|checked|reviewed|committed) MIDRUN=1 ;; esac
  case " $FLOW_STAGES " in
    *" $STAGE "*) ;;
    *) block "Task $KEY: stage '$STAGE' is not a /flow stage ($FLOW_STAGES). Fix stage: in $TASK before stopping." ;;
  esac
fi

# A pass on an unchanged tree finds nothing new: every finding it could make is
# already marked once-only. The task fields and the handoff note count because they
# gate the handoff nudge; .docs/SESSION.md and harness.yml are git-excluded, so SIG
# misses them. The root counts because a clean worktree of the session repo has the
# same SIG as the session repo had, while the session repo itself may have changed.
STOP_SIG=""
NOTE=""; [ -e "$ROOT/.docs/SESSION.md" ] && NOTE=1
HYSTAT="$(for f in "$HY" "$HF"; do stat -c '%s %Y' "$f" 2>/dev/null || stat -f '%z %m' "$f" 2>/dev/null; done)"
[ -n "$SIG" ] && STOP_SIG="$(printf '%s\n%s\n%s %s %s %s\n%s\n' "$SIG" "$ROOT" "$MIDRUN" "$UPDATED" "$NOTE" "$BKEY" "$HYSTAT" | $SHA | cut -d' ' -f1)"
[ -z "$NOTICE" ] && [ -n "$STOP_SIG" ] && grep -qF "\"last_stop_sig\": \"$STOP_SIG\"" "$BASE" 2>/dev/null && exit 0

# No apostrophes anywhere in this heredoc: bash 3.2, which is what macOS ships,
# fails to parse one inside a quoted heredoc inside $( ).
REASON="$(python3 -I - "$BASE" "$LEAD" "$MIDRUN" "$UPDATED" "$HOOK_DIR" "$STOP_SIG" "$ROOT" "$BKEY" "$([ -n "$BKEY" ] && evidence_mode "$ROOT" measures)" <<'PY' 2>/dev/null
import datetime, json, os, subprocess, sys
p, lead, midrun, updated, hook_dir, sig, sig_root, key, mode = sys.argv[1:10]
try: b = json.load(open(p, encoding="utf-8"))
except Exception: raise SystemExit
root = b.get("root") or ""
if not root or not os.path.isdir(root): raise SystemExit
# Only speak where the harness is in use. A repo that has never been onboarded
# should not have every session end with a question about files it does not keep.
if not (os.path.isdir(os.path.join(root, ".docs")) or os.path.isdir(os.path.join(root, ".agentic"))):
    raise SystemExit

sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
sys.path.insert(0, hook_dir)
import _atomic
try:
    import _defs, _growth
except Exception:
    _defs = _growth = None
# The task measures count from the task base, and only for a session that is bound to the task.
# No go record, or an unknown base, gives no measure.
try:
    import _records
    tbase, budget, scope = (key and _records.task_base(root, key)) or ("", None, "")
except Exception:
    tbase, budget, scope = "", None, ""
gate = " The commit gate refuses this." if tbase and mode == "enforce" else ""
# The tree of the commit gate, so a move that is not staged is no added line here either.
wtree = (_records.tree(root) or None) if tbase else None
parts, save = [], False

def git(*a):
    return subprocess.run(["git", "-C", root, *a], capture_output=True, text=True).stdout

base = b.get("head") or ""
head, dirty = git("rev-parse", "HEAD").strip(), git("status", "--porcelain")
# After a rebase or a branch switch the baseline is not behind HEAD, so a diff
# against it would measure commits from another branch.
comparable = bool(base) and subprocess.run(["git", "-C", root, "merge-base", "--is-ancestor", base, "HEAD"],
                                           capture_output=True).returncode == 0

# Before the nothing-changed exit below: that exit compares the dirty list with
# the baseline, which misses an edit to a file that was already dirty at start.
# Against the tree at session start, not HEAD, so a new session on a dirty tree
# is not blocked again for what an earlier session already answered. A session that
# is bound to a task counts from the task base, as the commit gate does.
defs_base = tbase or b.get("tree") or (base if comparable else "")
if defs_base and _defs:
    try:
        added, removed = _defs.changed_definitions(root, defs_base)
        index = _defs.index_at(root, tbase, [n for _, n in added]) if tbase else None
        dupes, refs = _defs.duplicates(root, p, added, removed, index), _defs.open_callers(root, p, removed)
    except Exception:
        dupes, refs = [], []
    parts += [d + gate for d in dupes]
    tick = chr(96)   # a literal backtick inside this heredoc inside $( ) trips bash 3.2
    for name, where in refs:
        parts.append(f"Removed {tick}{name}{tick} still has callers: " + ", ".join(where) +
                     ". Update them or say the removal is intended; this will not block again for that name." + gate)

# The signature describes the repo this hook was run from, which can differ from the session root.
if sig and os.path.realpath(sig_root) == os.path.realpath(root):
    b["last_stop_sig"] = sig; save = True

if not parts and head == base and dirty.rstrip("\n") == (b.get("dirty") or "").rstrip("\n"):
    if save: _atomic.write_json(p, b, ensure_ascii=False)
    raise SystemExit

if tbase and _growth:
    try: m = _growth.measure(root, tbase)
    except Exception: m = None
    if m and budget and _growth.weighted(m) > budget and not b.get("growth_flagged"):
        b["growth_flagged"] = True; save = True
        parts.append("{} grew code +{} −{}, tests +{} −{} across {} file(s) ({} new) in this task: "
                     "{} weighted lines over the {}-line budget (tests count half). Say whether that size is "
                     "needed, or name what could come out — the lean pass in /review finds specifics. This "
                     "will not ask again.".format(os.path.basename(root), m["code_added"],
                                                  m["code_removed"], m["test_added"], m["test_removed"],
                                                  m["files"], m["new_files"], _growth.weighted(m), budget) + gate)

if tbase and scope and not b.get("scope_flagged"):
    try: out = _records.outside(root, tbase, scope)
    except Exception: out = []
    if out:
        b["scope_flagged"] = True; save = True
        parts.append("{} file(s) outside the scope of the task: {}. Move the change back into the scope, or "
                     "stop and ask for new terms. This will not ask again.".format(len(out), ", ".join(out[:10])))

try:
    import _bloat
except Exception:
    _bloat = None
if _bloat and tbase and not b.get("docs_flagged"):
    try: docs = _bloat.new_docs(root, tbase, b.get("dirty") or "")
    except Exception: docs = []
    if docs:
        b["docs_flagged"] = True; save = True
        parts.append("New document file(s) in this task: " + ", ".join(docs[:10]) +
                     ". Delete them, or say why they belong in the repo. This will not ask again.")
if _bloat and not b.get("debug_flagged"):
    try: hits = _bloat.debug_lines(root, b.get("dirty") or "", tbase or "HEAD", wtree)
    except Exception: hits = []
    if hits:
        b["debug_flagged"] = True; save = True
        parts.append("Debug statements on added lines: " + ", ".join(hits[:10]) +
                     (f" and {len(hits) - 10} more" if len(hits) > 10 else "") +
                     ". Remove them, or say why each one stays. This will not ask again." + gate)

if not b.get("comments_flagged"):
    try:
        import _comments
        ac, at, bc, bt = _comments.measure(root, tbase or "HEAD", wtree)
        heavy = _comments.over(ac, at, bc, bt)
    except Exception:
        heavy = False   # a broken measure must not cost the handoff nudge below
    if heavy:
        b["comments_flagged"] = True; save = True
        since = "the task base" if tbase else "HEAD"
        parts.append(f"Comments are {ac / at:.0%} of the lines added since {since} ({ac} of {at}), against "
                     f"{bc / bt if bt else 0:.0%} in those files at {since} ({bc} of {bt}). Keep a comment only when "
                     "the code cannot say it: why the obvious way is wrong, a workaround, an invariant, "
                     "or a deliberate deviation; delete the rest. This will not ask again." + gate)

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
    upstream = ["^" + c + "^2" for c in _growth.foreign_merges(root, base)] if comparable and _growth else []
    n_commits = len(git("rev-list", "--no-merges", f"{base}..HEAD", *upstream).split()) if comparable else 0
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

if save: _atomic.write_json(p, b, ensure_ascii=False)
print("\n\n".join(parts))
PY
)" || fault "the stop review did not run"
[ -n "$NOTICE" ] && REASON="$NOTICE${REASON:+

$REASON}"
[ -n "$REASON" ] && block "$REASON"
exit 0

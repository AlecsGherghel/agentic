#!/usr/bin/env bash
# Every rule matches a real command segment, never raw text: writing about a
# destructive command must not be treated as running it. Pushing is
# guard-outbound's job, not this one's.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh"
disabled guard-git && exit 0

# An ask, so it waits until every deny below has had its say.
TRUSTASK=""
# Raw text misses "$HOME/bin/agentic" trust; the segments strip quotes and paths.
if load_segments 'trust|unmanage|projects\.mjs'; then
  seg '^((ba|z|da|k)?sh +)?([^ ]*/)?agentic +trust( |$)|(^| |/)projects\.mjs +trust( |$)' \
    && TRUSTASK="agentic trust makes the live harness.yml the copy the hooks obey. Only the user decides that."
  seg '^((ba|z|da|k)?sh +)?([^ ]*/)?agentic +unmanage( |$)|(^| |/)projects\.mjs +remove( |$)' \
    && TRUSTASK="agentic unmanage deletes the trusted harness.yml copy, so the live file rules again. Only the user decides that."
  seg '\.agentic/trust' \
    && TRUSTASK="That touches the trusted harness.yml copies, which the hooks obey. Only the user changes them."
fi

load_segments '(^|[^A-Za-z])git([^A-Za-z]|$)' || { [ -n "$TRUSTASK" ] && ask "$TRUSTASK"; exit 0; }

ROOT="$(repo_root)"
dirty() { [ -n "$ROOT" ] && [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]; }
has() { printf '%s' "$1" | grep -Eq "$2"; }
FORCE=' (--force|-[a-zA-Z]*f[a-zA-Z]*)( |$)'
DISCARD="That throws away every uncommitted change in the tree. Stash them instead if they might matter."

if seg '^git push( |$)'; then
  BRANCH=""; DEFAULT=""
  if [ -n "$ROOT" ]; then
    BRANCH="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
    DEFAULT="$(git -C "$ROOT" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')"
    [ -n "$DEFAULT" ] || for c in main master; do
      git -C "$ROOT" show-ref --verify --quiet "refs/heads/$c" && DEFAULT="$c" && break
    done
  fi
  if [ -n "$DEFAULT" ]; then
    TARGET="( |:)(refs/heads/)?$DEFAULT( |$)"
    seg "^git push( .*)?$FORCE" && seg "^git push .*$TARGET" \
      && deny "Force-pushing $DEFAULT rewrites history other people have. Push a feature branch, or use --force-with-lease on a branch only you use."
    seg "^git push( .*)?$FORCE" && [ "$BRANCH" = "$DEFAULT" ] \
      && deny "You are on $DEFAULT and this force-pushes it, rewriting shared history. Switch to a feature branch first."
    seg "^git push .* \+([^ ]*:)?(refs/heads/)?$DEFAULT( |$)" \
      && deny "A leading + force-pushes $DEFAULT, rewriting history other people have. Push a feature branch instead."
  fi
  seg '^git push( .*)? --mirror( |$)' && deny "A mirror push can delete remote refs. Push the specific branch instead."
  seg '^git push( .*)? (--delete|-d)( |$)|^git push .* :[^ ]+( |$)' && ask "This deletes a branch on the remote. Confirm the name first."
fi

seg '^git reset( .*)? --hard( |$)' \
  && deny "That discards uncommitted work irreversibly. Use 'git stash' to set it aside, or reset without the hard flag."
seg '^git stash clear( |$)' \
  && deny "That deletes every stash for good. Drop the specific one you no longer need with 'git stash drop'."

while IFS= read -r line; do
  case "$line" in
    "git clean "*)
      has "$line" "$FORCE" && ! has "$line" ' (--dry-run|-[a-zA-Z]*n[a-zA-Z]*)( |$)' \
        && deny "That deletes untracked files for good. List them with the dry-run flag first, then remove only what you mean to." ;;
    "git branch "*)
      { has "$line" ' -[a-zA-Z]*D'; } || { has "$line" ' (--delete|-[a-zA-Z]*d[a-zA-Z]*)( |$)' && has "$line" "$FORCE"; } \
        && deny "Deleting an unmerged branch loses its commits. Use the lowercase -d alone, which refuses when the branch is unmerged." ;;
    "git checkout "*)
      { has "$line" ' (-f|--force)( |$)' || has "$line" ' (\.|:/)( |$)'; } && dirty && deny "$DISCARD" ;;
    "git restore "*)
      has "$line" ' (\.|:/)( |$)' || continue
      has "$line" ' (--staged|-S)( |$)' && ! has "$line" ' (--worktree|-W)( |$)' && continue
      dirty && deny "$DISCARD" ;;
  esac
done <<< "$SEGS"

# The raw command, heredoc bodies included: the usual message form is
# -m "$(cat <<'EOF' ... EOF)", whose body segments() drops. Anchored to the
# start of a line or a -m value, so a subject that mentions trailers passes.
if seg '^git commit( |$)' && printf '%s\n' "$CMD" \
   | grep -Eiq "(^|-m[[:space:]]*[\"']?|--message[= ][\"']?)[^[:alnum:]]*(co-authored-by:|generated with|claude-session:|(https?://)?claude\.ai/[^[:space:]]*session)"; then
  deny "This machine's conventions forbid attribution trailers: co-author, 'Generated with', and session or transcript links. Write the message without them."
fi

# Read from the raw command: segments() flattens newlines and drops $( )
# bodies, which is where a multi-line message lives. A function, not $( ) around
# the heredoc, because bash 3.2 misparses a quoted heredoc inside $( ).
# shortcut: a commit inside `bash -c "..."` is not parsed; parse that string too if agents start committing that way.
git_problem() { python3 - "$HOOK_DIR" "$HOOK_CWD" "$CMD" <<'PY'
import os, re, shlex, sys
sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
sys.path.insert(0, sys.argv[1])
from _segments import ASSIGN, GIT_ARG_OPTS, HEREDOC, WRAPPERS
cwd, cmd = sys.argv[2], sys.argv[3]
PUNCT = "();<>|&\n"
HEREDOC_BODY = re.compile(r"\$\(\s*cat\s+<<-?\s*([\x22\x27]?)(\w+)\1[ \t]*\n(.*?)\n\s*\2\s*\)\s*$", re.S)
LONG = {"--message": "m", "--file": "F", "--reuse-message": "C", "--reedit-message": "c"}

# A top-level heredoc body is data, not commands, so it is dropped. One inside
# $( ) is the message itself: kept, but copied without reading its quotes.
def drop_heredoc_bodies(text):
    out, stack, pending, i, n = [], [], [], 0, len(text)
    while i < n:
        c, top = text[i], (stack[-1] if stack else None)
        if top == "'":
            if c == "'": stack.pop()
        elif c == "\\":
            out.append(text[i:i + 2]); i += 2; continue
        elif text.startswith("$(", i):
            stack.append("("); out.append("$("); i += 2; continue
        elif top == '"':
            if c == '"': stack.pop()
        elif c in "'\"":
            stack.append(c)
        elif c == ")" and top == "(":
            stack.pop()
        elif text.startswith("<<", i) and not text.startswith("<<<", i) and HEREDOC.match(text, i):
            m = HEREDOC.match(text, i)
            pending.append((m.group(3), m.group(1) == "-"))
            out.append(text[i:m.end()] if stack else " "); i = m.end(); continue
        elif c == "\n" and pending:
            out.append(c); i += 1
            for delim, tabs in pending:
                while i < n:
                    end = text.find("\n", i)
                    end = n if end < 0 else end + 1
                    line = text[i:end]; i = end
                    if stack: out.append(line)
                    if (line.lstrip("\t") if tabs else line).strip() == delim: break
            pending = []
            continue
        out.append(c); i += 1
    return "".join(out)

def commands(text):
    lx = shlex.shlex(text, posix=True, punctuation_chars=PUNCT)
    lx.whitespace, lx.whitespace_split = " \t\r", True
    cur = []
    for t in lx:
        if t and all(ch in PUNCT for ch in t):
            if cur: yield cur
            cur = []
        else:
            cur.append(t)
    if cur: yield cur

def names_hooks_path(kv):
    return kv.split("=", 1)[0].lower() == "core.hookspath"

def commits(text):
    here = cwd
    for c in commands(text):
        # GIT_CONFIG_COUNT/KEY_n and GIT_CONFIG_PARAMETERS set config through the environment, exported or not.
        hooks_path.extend(t for t in c if re.match(r"GIT_CONFIG_\w*=", t) and "hookspath" in t.lower())
        while c and (ASSIGN.match(c[0]) or c[0] in WRAPPERS or c[0].isdigit()):
            c = c[1:]
        if len(c) > 1 and c[0] == "cd":
            here = os.path.join(here, os.path.expanduser(c[1]))
        if not c or os.path.basename(c[0]) != "git":
            continue
        k, gdir = 1, here
        while k < len(c) and c[k].startswith("-"):
            if c[k] == "-C" and k + 1 < len(c):
                gdir = os.path.join(gdir, os.path.expanduser(c[k + 1]))
            if c[k] in ("-c", "--config-env") and k + 1 < len(c) and names_hooks_path(c[k + 1]):
                hooks_path.append(c[k + 1])
            if c[k].startswith("--config-env=") and names_hooks_path(c[k][len("--config-env="):]):
                hooks_path.append(c[k])
            k += 2 if c[k] in GIT_ARG_OPTS else 1
        if k < len(c) and c[k] == "commit":
            yield c[k + 1:], gdir

def message(args, base):
    parts, i = [], 0
    while i < len(args):
        a = args[i]; i += 1
        if a == "--": break
        if a.startswith("--"):
            name, eq, val = a.partition("=")
            kind = LONG.get(name)
            if not kind: continue
        elif a.startswith("-") and len(a) > 1:
            # -S and -u take an attached optional value, so the rest of the cluster is theirs.
            j = next((k for k in range(1, len(a)) if a[k] in "mFCcSu"), None)
            if j is None or a[j] in "Su": continue
            kind, val, eq = a[j], a[j + 1:], a[j + 1:]
        else:
            continue
        if not eq:
            val = args[i] if i < len(args) else ""; i += 1
        if kind in "Cc":
            return None
        if kind == "F":
            # shortcut: -F - reads stdin, which the hook cannot see, so it passes; check in a commit-msg hook if it gets used.
            if val == "-": return None
            try: val = open(os.path.join(base, os.path.expanduser(val)), encoding="utf-8", errors="replace").read()
            except OSError: return None
        else:
            m = HEREDOC_BODY.match(val)
            if m: val = m.group(3)
        parts.append(val)
    return "\n\n".join(parts) if parts else None

def problem(text):
    lines = [l.rstrip() for l in (text or "").splitlines() if l.strip()]
    why = []
    if len(lines) > 1: why.append(f"has {len(lines)} non-empty lines")
    if lines and len(lines[0]) > 72: why.append(f"has a {len(lines[0])}-character subject")
    return why

hooks_path = []
try:
    found = list(commits(drop_heredoc_bodies(cmd)))
except ValueError:
    raise SystemExit(1)   # shlex cannot split it (unbalanced or $'...' quotes), so the bash fallback judges it
if hooks_path:
    print("Setting core.hooksPath skips the hooks this repo runs. Fix what the hook reports instead;"
          " if it must be skipped, the user can run the command themselves.")
    raise SystemExit

VALUE_LONG = {"--author", "--date", "--template", "--cleanup", "--fixup", "--squash", "--trailer", "--pathspec-from-file"}

# Walks options the way git does, so an -n inside a message value is not the flag.
def skips_hooks(args):
    i = 0
    while i < len(args):
        a = args[i]; i += 1
        if a == "--": break
        if not a.startswith("-") or a == "-": continue
        # git takes any unambiguous prefix of a long option; --no-ver could still be --no-verbose.
        if len(a) >= 9 and "--no-verify".startswith(a): return True
        if a.startswith("--"):
            name, eq, _ = a.partition("=")
            if not eq and (name in LONG or name in VALUE_LONG): i += 1
            continue
        for k, ch in enumerate(a[1:], 1):
            if ch == "n": return True
            if ch in "Su": break
            if ch in "mFCct":
                if k == len(a) - 1: i += 1
                break
    return False

for args, base in found:
    if skips_hooks(args):
        print("Committing with --no-verify (or -n) skips the hooks this repo runs on every commit. Fix what the hook reports"
              " instead; if it must be skipped, the user can run that commit themselves.")
        break
    why = problem(message(args, base))
    if why:
        print("This commit message " + " and ".join(why) + ". Commits on this machine are one subject line"
              " of at most 72 characters with no body; design notes belong in .docs, not in history.")
        break
PY
}

# The gate reads the task of the repo being committed to (a -C or cd target, else the cwd),
# resets at every implement line so a more-work pass needs a check and a review again, and
# skips a stage the project's flow.stages leaves out. REVIEW.md is model-written, so its check
# guards forgetting an open Blocking finding, not an adversarial model that edits the file.
flow_stages() {
  local f; f="$(harness_file "$1")"; [ -f "$f" ] || return 0
  sed -n '/^flow:/,/^[^[:space:]#]/p' "$f" | sed -n '/^[[:space:]]*stages:/,$p' | tr ',[]' '\n\n\n' \
    | sed -E "s/^[[:space:]]*(-|stages:)?[[:space:]]*//; s/[[:space:]]*(#.*)?$//; s/^[\"']//; s/[\"']$//" | grep -E '^[a-z-]+$'
}
# The parser, not seg(): segments() drops git's -c key=val, which is the part that matters here.
HOOKSPATH='[Hh][Oo][Oo][Kk][Ss][Pp][Aa][Tt][Hh]'
# The raw "git.*commit" also lets in a line _segments.py misreads ($'it\'s' quoting), for the parser to judge.
if seg '^git commit( |$)' || mentions "$CMD" "$HOOKSPATH|git.*commit"; then
  # Without the parser, err toward denying: a -n in a message or a doc naming hooksPath is denied too.
  if [ -n "${AGENTIC_NO_PYTHON:-}" ] || ! WHY="$(git_problem 2>/dev/null)"; then
    WHY=""
    NOVERIFY=' (--no-veri[a-z]*|-[a-zA-Z]*n[a-zA-Z]*)( |$)'
    { seg "^git commit( .*)?$NOVERIFY" || mentions "$CMD" "(^|[^[:alnum:]_.-])git( +-[^ ;&|]+( +[^- ;&|][^ ;&|]*)?)* +commit( [^;&|]*)?$NOVERIFY"; } \
      && WHY="Committing with --no-verify (or -n) skips the hooks this repo runs on every commit. Fix what the hook reports instead; if it must be skipped, the user can run that commit themselves."
    seg '^git( |$)' && mentions "$CMD" "$HOOKSPATH" \
      && WHY="Setting core.hooksPath skips the hooks this repo runs. Fix what the hook reports instead; if it must be skipped, the user can run the command themselves."
  fi
  [ -n "$WHY" ] && deny "$WHY"
fi

if seg '^git commit( |$)'; then
  T="$(printf '%s' "$CMD" | sed -nE 's/.*git +-C +([^ ;&|]+).*/\1/p' | head -1)"
  [ -n "$T" ] || T="$(printf '%s' "$CMD" | sed -nE 's/(^|.*[;&|(][[:space:]]*)cd +([^ ;&|)]+).*/\2/p' | head -1)"
  GROOT="$ROOT"; [ -z "$T" ] || GROOT="$(cd "$HOOK_CWD" 2>/dev/null && git -C "$T" rev-parse --show-toplevel 2>/dev/null)"
  TASK="$([ -n "$GROOT" ] && task_for_branch "$GROOT")"
  case "$([ -n "$TASK" ] && tfield stage "$TASK")" in
    implementing|checked|reviewed|committed)
      NEED="$(flow_stages "$GROOT")"
      need() { [ -z "$NEED" ] || printf '%s\n' "$NEED" | grep -qx "$1"; }
      # Only the exact lines skill-run.sh appends count: a hand-typed "ran /check — pass" does not.
      # check.quick stands in for the check only where the repo has no check.full.
      TS='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
      awk -v needc="$(need check && echo 1 || echo 0)" -v needr="$(need review && echo 1 || echo 0)" \
          -v nofull="$([ -z "$(harness_cmd "$GROOT" full)" ] && echo 1 || echo 0)" -v ts="$TS" -v ran="^- $TS ran " '
        BEGIN { c = !needc; r = !needr } /^## Log/ { L = 1; next } !L { next }
        /^- [^ ]+ (step [0-9]+\/[0-9]+ )?implement/ { c = !needc; r = !needr; next }
        $0 ~ (ran "/check$") || $0 ~ (ran "check\\.full$") || (nofull && $0 ~ (ran "check\\.quick$")) { c = 1 }
        $0 ~ (ran "/review$") || $0 ~ ("^- " ts " spawned reviewer( [(][^)]*[)])?$") { r = 1 }
        END { exit !(c && r) }' "$TASK" \
      || deny "Task $(tfield key "$TASK") is open on this branch and its Log lacks a check run or a review since the last implement stage. Run /check (or the repo's check.full command) and /review (or spawn the reviewer) first, or close the task (stage: merged or abandoned)."
      REVF="$(dirname "$TASK")/REVIEW.md"
      if need review && [ -f "$REVF" ]; then
        OPEN="$(grep -E '^- ([0-9]+)\. blocking · open · ' "$REVF")"
        if [ -n "$OPEN" ]; then
          N="$(printf '%s\n' "$OPEN" | grep -c .)"; FIRST="$(printf '%s\n' "$OPEN" | head -1)"
          deny "REVIEW.md for task $(tfield key "$TASK") holds $N open Blocking finding(s); first: ${FIRST:0:120}. Fix and run /review again, or mark it resolved or declined with the reason."
        fi
      fi ;;
  esac
fi

[ -n "$TRUSTASK" ] && ask "$TRUSTASK"
exit 0

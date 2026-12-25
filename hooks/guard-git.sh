#!/usr/bin/env bash
# Every rule matches a real command segment, never raw text: writing about a
# destructive command must not be treated as running it. Pushing is
# guard-outbound's job, not this one's.
set -uo pipefail
. "${BASH_SOURCE[0]%/*}/_common.sh" && declare -F block >/dev/null || { echo "guard-git could not load, so it blocks. The owner repairs it with: agentic rollback, in a separate terminal." >&2; exit 2; }
disabled guard-git && exit 0
need_payload guard-git

# A read of the store passes, as an ask stops auto mode at each read. All else asks.
READERS='cat|head|tail|wc|ls|grep|rg|jq|cut|tr|sort|uniq|stat|diff|shasum|echo|cd'
# Only sed -n with a line range: a sed script can write a file.
SEDREAD='sed -n [0-9]+(,[0-9]+)?p( [A-Za-z0-9_./~%][A-Za-z0-9_./~%:+=-]*)*$'
store_read() {
  local t moved=""
  case "$(printf '%s/' "$HOOK_CWD" | tr A-Z a-z)" in */.agentic/*) return 1 ;; esac
  # shlex lexes a heredoc body and $'...' unlike bash, so it can miss a redirect there.
  mentions "$CMD" "(^|[^<])<<([^<]|\$)|\\\$['\"]" && return 1
  mentions "$CMD" '\\$' && return 1
  mentions "$CMD" "/($READERS|sed)([^A-Za-z0-9_.-]|\$)" && return 1
  # A lone fd number is the tail of 2>&1, which the splitter cuts at the &.
  grep -Evq "^(($READERS)( |\$)|[0-9]+\$|$SEDREAD)" <<<"$SEGS" && return 1
  seg '^sort( .*)? (-[A-Za-z]*[oT]|--)' && return 1
  # Bash expands sort -{r,o} after the guard reads it, so only plain words pass.
  seg '^sort( .*)? [^ ]*[^ A-Za-z0-9_./~,:+=-]' && return 1
  seg '^uniq( .*)? ([^-]|--)' && return 1
  # The segments show a newline in a sed script as a space, and a w command can follow it.
  seg '^sed ' && [[ "$CMD" == *$'\n'* ]] && return 1
  # rg --pre runs a program, and bash can expand { or $ to that option.
  seg '^rg .*(--|[{$])' && return 1
  # After a cd, a relative target or ~- can be in the store.
  seg '^cd( |$)' && moved=1
  t="$(printf '%s' "$CMD" | python3 -I "$HOOK_DIR/_segments.py" --redirects 2>/dev/null)" || return 1
  while IFS= read -r t; do
    [ -z "$t" ] && continue
    [ -z "$moved" ] || [ "$t" = /dev/null ] || return 1
    [[ "$t" =~ ^[A-Za-z0-9_./~+@%:,=-]+$ && "$(printf '%s' "$t" | tr A-Z a-z)" != *.agentic* ]] || return 1
  done <<<"$t"
}

# An ask, so it waits until every deny below has had its say.
TRUSTASK=""
COPYASK="That touches the trusted harness.yml copies, which the hooks obey. Only the user changes them."
STOREASK="That touches the record store, which the gates read. Only the hooks write it."
# A cd carries to the next call, where a relative path does not name the store.
case "$(printf '%s/' "$HOOK_CWD" | tr A-Z a-z)" in
  */.agentic/trusted/*) TRUSTASK="$COPYASK" ;;
  */.agentic/records/*) TRUSTASK="$STOREASK" ;;
esac
# Raw text misses "$HOME/bin/agentic" trust; the segments strip quotes and paths.
if load_segments 'trust|unmanage|projects\.mjs|\.agentic/records'; then
  seg '^((ba|z|da|k)?sh +)?([^ ]*/)?agentic +trust( |$)|(^| |/)projects\.mjs +trust( |$)' \
    && TRUSTASK="agentic trust makes the live harness.yml the copy the hooks obey. Only the user decides that."
  seg '^((ba|z|da|k)?sh +)?([^ ]*/)?agentic +unmanage( |$)|(^| |/)projects\.mjs +remove( |$)' \
    && TRUSTASK="agentic unmanage deletes the trusted harness.yml copy, so the live file rules again. Only the user decides that."
  # The raw text, not the segments: they drop an assignment, a git -C path and a >| target.
  if mentions "$CMD" '\.agentic/(records|trust)' && ! store_read; then
    mentions "$CMD" '\.agentic/trust' && TRUSTASK="$COPYASK"
    mentions "$CMD" '\.agentic/records' && TRUSTASK="$STOREASK"
  fi
fi

load_segments '(^|[^A-Za-z])git([^A-Za-z]|$)' || { [ -n "$TRUSTASK" ] && ask "$TRUSTASK"; exit 0; }

ROOT="$(repo_root)"
dirty() { [ -n "$ROOT" ] && [ -n "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ]; }
has() { grep -Eq "$2" <<<"$1"; }
FORCE=' (--force|-[a-zA-Z]*f[a-zA-Z]*)( |$)'
# git branch takes --forc for --force and --d to --delet for --delete; a shorter --fo is ambiguous there.
BFORCE=' (--force?|-[a-zA-Z]*f[a-zA-Z]*)( |$)'
DISCARD="That throws away every uncommitted change in the tree. Stash them instead if they might matter."
KEEP="That throws away the uncommitted changes of a named path. Keep a copy first: git stash push -- <path>, or git diff -- <path> > <file>."
# A conflict is resolved with checkout --ours or --theirs, which replaces the conflicted copy on purpose.
resolving() { local r; for r in MERGE_HEAD REBASE_HEAD CHERRY_PICK_HEAD REVERT_HEAD; do git -C "$ROOT" rev-parse -q --verify "$r" >/dev/null && return 0; done; return 1; }
# The words after --, else each word that names a file, are the paths that a checkout or restore overwrites.
# shortcut: segments() drops quotes and a git -C or cd target, so a path with a space or in another folder
# passes; parse the raw command if agents discard files that way. A branch with the name of a changed file
# is denied too, and -- after the branch name is the way out.
path_dirty() {
  local w p=() after=""
  set -f; set -- $1; set +f; shift 2
  case " $* " in *" -- "*) after=later ;; esac
  for w; do
    if [ "$after" = on ]; then p+=("$w")
    elif [ "$w" = -- ]; then after=on
    elif [ -z "$after" ] && [[ "$w" != -* ]]; then
      case "$w" in /*) [ -e "$w" ] ;; *) [ -e "$HOOK_CWD/$w" ] ;; esac && p+=("$w")
    fi
  done
  [ ${#p[@]} -gt 0 ] || return 1
  git -C "$HOOK_CWD" diff --quiet HEAD -- "${p[@]}" 2>/dev/null; [ $? = 1 ]
}

if seg '^git push( |$)'; then
  BRANCH=""; DEFAULT=""
  if [ -n "$ROOT" ]; then
    BRANCH="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
    DEFAULT="$(default_branch "$ROOT")"
  fi
  if [ -n "$DEFAULT" ]; then
    TARGET="( |:)(refs/heads/)?$DEFAULT( |$)"
    seg "^git push( .*)?$FORCE" && seg "^git push .*$TARGET" \
      && deny "Force-pushing $DEFAULT rewrites history other people have. Push a feature branch, or use --force-with-lease on a branch only you use." force-push-default
    seg "^git push( .*)?$FORCE" && [ "$BRANCH" = "$DEFAULT" ] \
      && deny "You are on $DEFAULT and this force-pushes it, rewriting shared history. Switch to a feature branch first." force-push-default
    seg "^git push .* \+([^ ]*:)?(refs/heads/)?$DEFAULT( |$)" \
      && deny "A leading + force-pushes $DEFAULT, rewriting history other people have. Push a feature branch instead." force-push-default
  fi
  seg '^git push( .*)? --mirror( |$)' && deny "A mirror push can delete remote refs. Push the specific branch instead." mirror-push
  seg '^git push( .*)? (--delete|-d)( |$)|^git push .* :[^ ]+( |$)' && ask "This deletes a branch on the remote. Confirm the name first."
fi

seg '^git reset( .*)? --hard( |$)' \
  && deny "That discards uncommitted work irreversibly. Use 'git stash' to set it aside, or reset without the hard flag." reset-hard
seg '^git stash clear( |$)' \
  && deny "That deletes every stash for good. The owner drops a stash." stash-clear
seg '^git stash drop( |$)' \
  && deny "That deletes a stash for good. The owner drops a stash." stash-drop

WORD='[A-Za-z0-9][A-Za-z0-9._/-]*'
while IFS= read -r line; do
  case "$line" in
    "git pull"|"git pull "*)
      has "$line" "^git pull --ff-only( (-q|--quiet))?( $WORD( $WORD)?)?\$" && continue
      has "$line" ' (--rebase|-r|--force|-f|--autostash)( |=|$)' \
        && deny "This pull can rewrite local commits or leave a stash conflict. Run /sync-branch to rebase. To move the branch forward only, run git pull --ff-only with no other option." pull
      deny "This pull can make a merge, or a rebase from the git config. Run git pull --ff-only [-q] [<remote> [<branch>]], with no other option and no redirect." pull ;;
    "git clean "*)
      has "$line" "$FORCE" && ! has "$line" ' (--dry-run|-[a-zA-Z]*n[a-zA-Z]*)( |$)' \
        && deny "That deletes untracked files for good. List them with the dry-run flag first, then remove only what you mean to." clean ;;
    "git branch "*)
      { has "$line" ' -[a-zA-Z]*D'; } || { has "$line" ' (--d[elt]*|-[a-zA-Z]*d[a-zA-Z]*)( |$)' && has "$line" "$BFORCE"; } \
        && deny "Deleting an unmerged branch loses its commits. Use the lowercase -d alone, which refuses when the branch is unmerged." branch-delete ;;
    "git checkout "*)
      has "$line" ' --(ours|theirs)( |$)' && resolving && continue
      { has "$line" ' (-f|--force)( |$)' || has "$line" ' (\.|:/)( |$)'; } && dirty && deny "$DISCARD" discard
      has "$line" ' (-b|-B|--orphan)( |$)' && continue
      path_dirty "$line" && deny "$KEEP" discard-path ;;
    "git switch "*)
      has "$line" ' (-[a-zA-Z]*f[a-zA-Z]*|--force|--di[a-z-]*)( |=|$)' && dirty && deny "$DISCARD" discard ;;
    "git restore "*)
      has "$line" ' (--staged|-S)( |$)' && ! has "$line" ' (--worktree|-W)( |$)' && continue
      has "$line" ' (\.|:/)( |$)' && dirty && deny "$DISCARD" discard
      path_dirty "$line" && deny "$KEEP" discard-path ;;
  esac
done <<< "$SEGS"

# The raw command, heredoc bodies included: the usual message form is
# -m "$(cat <<'EOF' ... EOF)", whose body segments() drops. Anchored to the
# start of a line or a -m value, so a subject that mentions trailers passes.
if seg '^git commit( |$)' \
   && grep -Eiq "(^|-m[[:space:]]*[\"']?|--message[= ][\"']?)[^[:alnum:]]*(co-authored-by:|generated with|claude-session:|(https?://)?claude\.ai/[^[:space:]]*session)" <<<"$CMD"; then
  deny "This machine's conventions forbid attribution trailers: co-author, 'Generated with', and session or transcript links. Write the message without them." attribution
fi

# Read from the raw command: segments() flattens newlines and drops $( )
# bodies, which is where a multi-line message lives. A function, not $( ) around
# the heredoc, because bash 3.2 misparses a quoted heredoc inside $( ).
# shortcut: a commit inside `bash -c "..."` is not parsed; parse that string too if agents start committing that way.
git_problem() { python3 -I - "$HOOK_DIR" "$HOOK_CWD" "$CMD" <<'PY'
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
    raise SystemExit(1)   # shlex cannot split it (unbalanced or $'...' quotes), so the guard asks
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

# The parser, not seg(): segments() drops git's -c key=val, which is the part that matters here.
HOOKSPATH='[Hh][Oo][Oo][Kk][Ss][Pp][Aa][Tt][Hh]'
if seg '^git commit( |$)' || mentions "$CMD" "$HOOKSPATH|git.*commit"; then
  WHY="$(git_problem 2>/dev/null)" \
    || fail_closed "guard-git could not parse this git command, or python3 is missing. Confirm this command yourself."
  [ -n "$WHY" ] && deny "$WHY" commit-message
fi

# The gate reads the task of the repo being committed to (a -C or cd target, else the cwd),
# resets at every implement line so a more-work pass needs a check and a review again, and
# skips a stage the project's flow.stages leaves out. REVIEW.md is model-written, so its check
# guards forgetting an open Blocking finding, not an adversarial model that edits the file.
# With evidence.review at enforce, the review record of the tree replaces the Log line and REVIEW.md.
# With evidence.measures at enforce, a clean-code measure over its limit also refuses the commit.
if seg '^git commit( |$)'; then
  T="$(printf '%s' "$CMD" | sed -nE 's/.*git +-C +([^ ;&|]+).*/\1/p' | head -1)"
  [ -n "$T" ] || T="$(printf '%s' "$CMD" | sed -nE 's/(^|.*[;&|(][[:space:]]*)cd +([^ ;&|)]+).*/\2/p' | head -1)"
  GROOT="$ROOT"; [ -z "$T" ] || GROOT="$(cd "$HOOK_CWD" 2>/dev/null && git -C "$T" rev-parse --show-toplevel 2>/dev/null)"
  TASK="$([ -n "$GROOT" ] && task_for_branch "$GROOT")"
  case "$([ -n "$TASK" ] && tfield stage "$TASK")" in
    implementing|checked|reviewed|committed)
      RMODE="$(evidence_mode "$GROOT" review)"
      green_evidence "$GROOT" "$TASK" "$RMODE"
      case $? in
        1) deny "Task $(tfield key "$TASK") is open on this branch and its Log lacks a check run or a review since the last implement stage. Run agentic check full (check quick where the repo has no check.full) alone, and spawn the reviewer agent." no-check-or-review ;;
        2) N="$(printf '%s\n' "$GREEN_OPEN" | grep -c .)"; FIRST="$(printf '%s\n' "$GREEN_OPEN" | head -1)"
           deny "REVIEW.md for task $(tfield key "$TASK") holds $N open Blocking finding(s); first: ${FIRST:0:120}. Fix and run /review again, or mark it resolved or declined with the reason." open-blocking ;;
      esac
      # The record names the work tree, not the index, so a commit of one track at a time passes.
      # A project with no check command, or with no check stage, needs no record.
      K=full; [ -n "$(harness_cmd "$GROOT" full)" ] || K=quick
      STAGES="$(flow_stages "$GROOT")"
      KCMD="$(harness_cmd "$GROOT" "$K")"
      if [ -n "$KCMD" ] && { [ -z "$STAGES" ] || grep -qx check <<<"$STAGES"; }; then
        MISS="$(python3 "$HOOK_DIR/_records.py" miss "$GROOT" "$K" "$KCMD" 2>/dev/null)" || MISS="guard-git could not read the check records."
        [ -z "$MISS" ] || evidence_deny "$(evidence_mode "$GROOT" check)" "$MISS"
      fi
      # The review belongs to the session that owns the task: another session needs the check only.
      OWN=""; [ "$(task_for_session "$GROOT" "$HOOK_SESSION")" != "$TASK" ] || OWN=1
      if { [ -z "$STAGES" ] || grep -qx review <<<"$STAGES"; } && [ -n "$OWN" ]; then
        MISS="$(python3 "$HOOK_DIR/_records.py" review-miss "$GROOT" "$RMODE" 2>/dev/null)" || MISS="guard-git could not read the review records."
        [ -z "$MISS" ] || evidence_deny "$RMODE" "$MISS"
      fi
      # The measures count from the task base, so they also belong to the session that owns the task.
      # Exit 3 is an unknown base. The model cannot repair that, so enforce asks the user.
      if [ -n "$OWN" ]; then
        MMODE="$(evidence_mode "$GROOT" measures)"
        MISS="$(python3 "$HOOK_DIR/_measures.py" "$GROOT" "$(tfield key "$TASK")" 2>/dev/null)"; MRC=$?
        case "$MRC" in 0|3) ;; *) MISS="Measure error: guard-git could not compute the measures." ;; esac
        [ "$MRC" != 3 ] || [ "$MMODE" != enforce ] || ask "$MISS Confirm this commit yourself."
        if [ -n "$MISS" ]; then
          while IFS= read -r line; do
            log_ask "$(jstr "${line:0:160}" 2>/dev/null)" "$([ "$MMODE" = enforce ] && echo deny || echo would_deny)"
          done <<<"$MISS"
          [ "$MMODE" != enforce ] || deny "$MISS
Bring each measure inside its limit. If you cannot, stop and report with ASK: the user can commit by hand, or close this task so that a new task takes new terms." -
        fi
      fi ;;
    # Work outside a task is small, so either check counts. The task path keeps its stricter rule.
    *)
      if [ -n "$GROOT" ] && [ "$(evidence_mode "$GROOT" check)" = enforce ]; then
        MISS=""
        for K in quick full; do
          KCMD="$(harness_cmd "$GROOT" "$K")"; [ -n "$KCMD" ] || continue
          M="$(python3 "$HOOK_DIR/_records.py" miss "$GROOT" "$K" "$KCMD" 2>/dev/null)" || M="guard-git could not read the check records."
          [ -n "$M" ] || { MISS=""; break; }
          MISS="${MISS:-$M}"
        done
        [ -z "$MISS" ] || evidence_deny enforce "$MISS Then commit again. A commit with no open /flow task needs a passed check.quick or check.full. If the run says that it changed a file, ignore that file in git or fix the check."
      fi ;;
  esac
fi

seg '^git switch( .*)? (-[a-zA-Z]*C[a-zA-Z]*|--force-[a-z-]*)( |=|$)' \
  && ask "git switch -C moves an existing branch to another commit, and only the reflog keeps the old one. Confirm the branch first."

seg "^git branch( .*)?($BFORCE| -[a-zA-Z]*[MC][a-zA-Z]*( |$))" \
  && ask "This moves or replaces an existing branch, and only the reflog keeps the old commit. Confirm the branch first."

# From --out, for a git that takes a short form of --output: --ou is also --ours, and
# --output-indicator-new writes no file.
seg '^git (diff|show|log)( .*)? --out[a-z]*( |=|$)' \
  && ask "This writes a file. Confirm the path first."

# An allowlist, because git takes any unambiguous option prefix (--upload=, --forc) and a
# pattern list misses one. git -c ... fetch and an env prefix miss Bash(git fetch:*), so they prompt anyway.
PLAINFETCH='^(--all|--prune|-p|--tags|-t|--no-tags|--quiet|-q|--verbose|-v|--dry-run|--unshallow|--depth=[0-9]+|[A-Za-z0-9][A-Za-z0-9._/-]*)$'
plain_fetch() {
  local w
  set -f; set -- ${1#git fetch}; set +f
  for w in "$@"; do [[ $w =~ $PLAINFETCH ]] || return 1; done
}
# Git refuses a non-fast-forward X:Y with no +, but it reads heads/, tags/ and remotes/ as paths under refs/.
# The segments drop -C and -c, so a git with an option before the command keeps the ask.
branch_name() { has "$1" "^$WORD\$" && ! has "$1" '^(HEAD$|(refs|heads|tags|remotes)/)'; }
safe_refspec() {
  local src dst
  set -f; set -- ${1#git fetch}; set +f
  case "${1:-}" in -q|--quiet) shift ;; esac
  [ $# = 2 ] && [[ $2 == *:* ]] && ! mentions "$CMD" '(^|[^A-Za-z])git +-' || return 1
  grep -qxF -- "$1" <<<"$(git -C "$HOOK_CWD" remote 2>/dev/null)" || return 1
  src="${2%%:*}"; dst="${2#*:}"
  if [[ $dst == refs/* ]]; then src="${src#+}"; branch_name "$src" && [ "$dst" = "refs/remotes/$1/$src" ]
  else has "$src" "^$WORD\$" && branch_name "$dst"; fi
}
while IFS= read -r line; do
  case "$line" in
    "git fetch"|"git fetch "*)
      plain_fetch "$line" || safe_refspec "$line" || ask "This fetch is not a plain fetch. It can run a command or overwrite a local branch. Confirm it first." ;;
  esac
done <<< "$SEGS"

# A read passes: a key with no value, or a --get or --list form.
while IFS= read -r line; do
  case "$line" in "git config "*) ;; *) continue ;; esac
  has "$line" ' (--get[a-z-]*|--list|-l|get|list)( |$)' && continue
  grep -Eiq ' core\.hookspath [^ ]| (--unset[a-z-]*|--add|--replace-all|unset)( .*)? core\.hookspath( |$)' <<<"$line" \
    && ask "This sets or unsets core.hooksPath, which turns the git hooks of the repo off or moves them. Confirm it first."
done <<< "$SEGS"
# The raw text: segments() drops git's -c key=val, and the alias it defines hides the real command.
mentions "$CMD" "(^|[^A-Za-z])git( .*)? -c +[\"']?[Aa][Ll][Ii][Aa][Ss]\." \
  && ask "A one-shot git -c alias hides the real command from the guard. Run the git command itself, or confirm this one."

[ -n "$TRUSTASK" ] && ask "$TRUSTASK"
exit 0

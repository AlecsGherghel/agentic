import contextlib, fnmatch, hashlib, json, os, re, shlex, shutil, signal, subprocess, sys, tempfile, time

sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
from _defs import append, git, main_root, read_lines
from _growth import budget as project_budget, default_base, kind_of

# The EXCLUDES list of lib/projects.mjs: what the harness keeps out of git in each project.
LEFT_OUT = (".docs", ".agentic", "CLAUDE.local.md", ".claude/settings.local.json")


def left_out(rel):
    return any(rel == p or rel.startswith(p + "/") for p in LEFT_OUT)


# A temp index, so the real index never changes. Empty on a git failure: readers take it as no record.
def tree(root, rev=None):
    scratch = tempfile.mkdtemp()
    idx = os.path.join(scratch, "index")
    env = {**os.environ, "GIT_INDEX_FILE": idx}
    try:
        if rev:
            first = ("read-tree", rev)
        else:
            real = git(root, "rev-parse", "--path-format=absolute", "--git-path", "index").stdout.strip()
            try:
                shutil.copyfile(real, idx)
            except OSError:
                pass   # no commits yet: git builds a fresh index
            first = ("add", "-A")
        for args in (first, ("rm", "-r", "-q", "-f", "--cached", "--ignore-unmatch", "--", *LEFT_OUT), ("write-tree",)):
            out = subprocess.run(["git", "-C", root, *args], env=env, capture_output=True, text=True, errors="replace")
            if out.returncode != 0:
                return ""
        return out.stdout.strip()
    except OSError:
        return ""
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


# Same name rule as harness_file in _common.sh: the physical main root, each / as %.
def path(root):
    return os.path.join(os.path.expanduser("~"), ".agentic", "records", os.path.realpath(main_root(root)).replace("/", "%") + ".jsonl")


def read(root, kind):
    out = []
    for line in read_lines(path(root)):
        try:
            rec = json.loads(line)
        except ValueError:
            continue
        if isinstance(rec, dict) and rec.get("kind") == kind:
            out.append(rec)
    return out


# One line for each call, so two hooks that append at once leave no broken line.
# shortcut: no rotation, add one past 5 MB
def write(root, rec):
    p = path(root)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    append(p, [json.dumps(rec, ensure_ascii=False)])


def go(root, key, session, branch, scope, deps, budget, waive, actions, risk):
    first = next((r for r in read(root, "go") if r.get("key") == key), None)
    base = first.get("base", "") if first else git(root, "rev-parse", "-q", "--verify", "HEAD").stdout.strip()
    write(root, {"kind": "go", "key": key, "session": session, "branch": branch, "base": base, "scope": scope,
                  "deps": deps, "budget": budget, "waive": waive, "go": actions, "risk": risk,
                  "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())})


def task_base(root, key):
    recs = [r for r in read(root, "go") if r.get("key") == key]
    if not recs:
        return None
    base = default_base(root)
    # On the default branch the record holds the base. An empty base is unknown.
    if base == "HEAD":
        base = recs[0].get("base") or ""
        if base and git(root, "merge-base", "--is-ancestor", base, "HEAD").returncode != 0:
            base = ""
    # The lowest budget of the key, so a later go with a higher number raises nothing. A go
    # with no budget holds the project budget, and 0 is no limit. The scope is that of the
    # first go for the same reason: the driver writes a later go with no new brief.
    limits = [int(b) if b.isdigit() else project_budget(root) for b in (str(r.get("budget") or "") for r in recs)]
    return base, min([n for n in limits if n], default=None), str(recs[0].get("scope") or "")


def outside(root, base, scope):
    words = scope.split()
    rels = (git(root, "diff", "--name-only", base, "--").stdout.splitlines()
            + git(root, "ls-files", "--others", "--exclude-standard").stdout.splitlines())
    return [r for r in dict.fromkeys(rels) if not left_out(r)
            and not any(r.startswith(w) if w.endswith("/") else fnmatch.fnmatchcase(r, w) for w in words)]


def newest_check(root, tree_hash):
    recs = [r for r in read(root, "check") if r.get("tree") == tree_hash]
    return recs[-1] if recs else None


def cmd_sha(cmd):
    return hashlib.sha256(cmd.encode()).hexdigest()[:8]


# A record of another command does not count: a stricter check.full needs a new run on the same tree.
def check_miss(root, k, cmd):
    t = tree(root)
    last = [r for r in read(root, "check") if r.get("k") == k and r.get("cmd_sha") == cmd_sha(cmd)]
    rec = next((r for r in reversed(last) if t and r.get("tree") == t), None)
    if rec and rec.get("exit") == 0:
        return ""
    seen = (f" The last run on it: exit {rec.get('exit')}." if rec else
            f" The last record: exit {last[-1].get('exit')} on {str(last[-1].get('tree'))[:7]}." if last else "")
    return f"No passed check.{k} for this tree ({t[:7] or 'no hash'}).{seen} Run agentic check {k} alone, from the repo root."


VERDICT = re.compile(r"^\s*Verdict:\s*(Approve with comments|Approve|Request changes)\b", re.M)
ORDER = ("Approve", "Approve with comments", "Request changes")
FINDING = re.compile(r"^\s*- \d+\. (blocking|should-fix|nit|question) · (open|resolved|declined) · ", re.M)
SCOPE = re.compile(r"^\s*Scope:\s*(?:re-review\b(?: of round (\d+))?|narrow review from tree ([0-9a-f]{64}|[0-9a-f]{40})\b)", re.M)
AT = re.compile(r"^\s*Scope:[^\n]*?(?:\bcommit |\.\.\.?)([0-9a-f]{7,64})\b", re.M)


# A background reviewer can end with a SubagentHandback tool call and no text, so its report is only in its transcript.
# shortcut: the transcript is a file that the driver can write, upgrade when the payload holds the hand-back text
def handback(payload):
    path, aid, last = str(payload.get("agent_transcript_path") or ""), str(payload.get("agent_id") or ""), ""
    if not aid or not path.endswith(f"/subagents/agent-{aid}.jsonl"):
        return ""
    try:
        with open(path, encoding="utf-8") as f:
            rows = [line for line in f if '"SubagentHandback"' in line]
    except (OSError, ValueError):
        return ""
    for line in rows:
        try:
            row = json.loads(line)
            parts = row["message"]["content"] if row.get("type") == "assistant" else []
            for part in parts:
                if part.get("type") == "tool_use" and part.get("name") == "SubagentHandback":
                    last = part["input"]["message"]
        except (ValueError, KeyError, TypeError, AttributeError):
            continue
    return last if isinstance(last, str) else ""


# The payload of SubagentStop comes first, as the driver cannot edit it. The record names
# the tree only when the review left it as it was, so an edit under the reviewer needs a new review.
def review(root, start, payload):
    last, back = payload.get("last_assistant_message"), handback(payload)
    last = last if isinstance(last, str) else ""
    reply = f"{last}\n{back}"
    # A closing text can hold only the verdict, so the Scope of the hand-back counts when the payload has none.
    scoped = last if re.search(r"^\s*Scope:", last, re.M) else back
    # A reply can quote a Verdict: line before its own, so the worst one holds.
    verdict = max(VERDICT.finditer(reply), key=lambda m: ORDER.index(m.group(1)), default=None)
    if not verdict:
        return "no review record — the reply has no Verdict: line"
    if not start:
        return "no review record — no start hash, so spawn a new reviewer"
    if start != tree(root):
        return "no review record — the tree changed in the review, so spawn the reviewer again"
    # A reviewer can read another commit than the work tree, so its findings and its Approve hold for that tree only.
    at = AT.search(scoped)
    read_tree = tree(root, at.group(1)) if at else start
    if not read_tree:
        return f"no review record — the Scope commit {at.group(1)} has no tree here"
    found, scope = FINDING.findall(reply), SCOPE.search(scoped)
    blocking = found.count(("blocking", "open"))
    write(root, {"kind": "review", "tree": read_tree, "verdict": verdict.group(1), "blocking": blocking,
                  "should_fix": found.count(("should-fix", "open")),
                  "declined": found.count(("blocking", "declined")) + found.count(("should-fix", "declined")),
                  "declined_blocking": found.count(("blocking", "declined")),
                  "agent": str(payload.get("agent_type") or ""), "model": str(payload.get("model") or ""),
                  "session": str(payload.get("session_id") or ""),
                  "from": (scope and scope.group(2)) or "", "re": int(scope.group(1) or 1) if scope and not scope.group(2) else 0,
                  "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())})
    other = "" if read_tree == start else " (not this work tree)"
    return f"review record — {verdict.group(1)}, blocking {blocking}, tree {read_tree[:7]}{other}"


# Area reviewers of one round each write a record, so the worst one holds. A re-review and a
# narrow review carry the older findings, so the group starts at the first record of the newest such round.
# shortcut: an area reviewer counts for the whole tree, upgrade when records hold a path list
def review_group(g):
    # A narrow record is -1, so it equals no re number and a re-review after it starts a new round.
    rnd = [r.get("re") or (-1 if r.get("from") else 0) for r in g]
    i = max((n for n, v in enumerate(rnd) if v), default=0)
    while i and rnd[i - 1] == rnd[i]:
        i -= 1
    return g[i:]


# At enforce, an open should-fix and a declined blocking finding also stop the commit. A declined
# should-fix passes, and the push gate asks for it.
def review_miss(root, strict=False):
    t = tree(root)
    recs = read(root, "review")
    by = {}
    for r in recs:
        by.setdefault(r.get("tree"), []).append(r)

    def group(tr):
        return review_group(by.get(tr) or [])

    def ok(r, seen):
        return (r.get("blocking") == 0 and str(r.get("verdict")).startswith("Approve")
                and not (strict and (r.get("should_fix") or r.get("declined_blocking"))) and (not r.get("from") or clean(r["from"], seen)))

    def clean(tr, seen=()):
        return tr not in seen and bool(group(tr)) and all(ok(r, (*seen, tr)) for r in group(tr))

    if t and clean(t):
        return ""
    if t in by:
        last = next(r for r in group(t) if not ok(r, (t,)))
        sf, db = strict and last.get("should_fix"), strict and last.get("declined_blocking")
        return (f"The review record of this tree ({t[:7]}) is not clean: {last.get('verdict')}, blocking {last.get('blocking')}"
                + (f", open should-fix {sf}" if sf else "") + (f", declined blocking {db}" if db else "")
                + (", and its from tree has no clean record" if last.get("from") and not clean(last["from"], (t,)) else "")
                + ". Fix each open finding, or decline a should-fix with a reason in the prompt of a re-review."
                  " At review: enforce a Blocking finding cannot be declined: fix it. At observe, decline one only on the user's word."
                  " Then spawn the reviewer for the re-review.")
    for c in [x for x in dict.fromkeys(r.get("tree") for r in reversed(recs)) if x and clean(x)][:5]:
        diff = git(root, "diff", "--name-only", c, t) if t else None
        names = diff.stdout.splitlines() if diff and diff.returncode == 0 else []
        if not names:
            continue
        if all(kind_of(n) == "docs" for n in names):
            return ""
        return (f"No clean review for this tree ({t[:7]}). The newest clean review is for tree {c}. These files differ: "
                f"{', '.join(names[:8])}{' and more' if len(names) > 8 else ''}. Spawn the reviewer with the scope"
                f' "narrow review from tree {c}", and do not edit while it runs.')
    return (f"No review record for this tree ({t[:7] or 'no hash'}). /review alone is not a review:"
            " spawn the reviewer agent, and do not edit while it runs.")


def red(root, session, bound):
    if not os.path.exists(path(root)):
        return None
    t = tree(root)
    rec = t and newest_check(root, t)
    if rec and rec.get("exit") != 0 and (bound or (session and rec.get("session") == session)):
        return rec
    return None


def refused(cmd):
    # With no shell, cd changes nothing and NAME=value is not a program: the check would run in the wrong place.
    # A * or a bracket goes to the tool as it is, so a quoted glob still works.
    return bool(re.search(r"[$`|;<>]", cmd) or "&" in cmd.replace("&&", "")
                or any(re.match(r"\s*(\(|cd\s|[A-Za-z_]\w*=)", part) for part in cmd.split("&&")))


# An untrusted command gets no shell: it is an argv, and && is the one operator. The owner read the
# trusted text, so it runs in bash, with pipefail so that a pipe keeps the real exit. The record names
# the tree only when the run left it as it was, so a formatter run needs a second run.
def run_check(root, k, cmd, trusted, by, limit=None):
    if not trusted and refused(cmd):
        print(f"check.{k} holds a shell operator other than &&, a cd or an env prefix. Put the command in a script.")
        return 2
    before, out, code = tree(root), b"", 0
    deadline = limit and time.monotonic() + limit
    for part in [cmd] if trusted else cmd.split("&&"):
        try:
            # shortcut: the caller's PATH, so a tool first on PATH decides the result; fix the PATH when the gate runs the check itself
            argv = ["bash", "-o", "pipefail", "-c", part] if trusted else shlex.split(part)
            p = subprocess.Popen(argv, cwd=root, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, start_new_session=True)
            try:
                out += p.communicate(timeout=limit and max(deadline - time.monotonic(), 0.01))[0]
            except BaseException:
                # A shell leaves its children on the pipe, so a timeout or a ^C stops the whole group.
                with contextlib.suppress(ProcessLookupError):
                    os.killpg(p.pid, signal.SIGKILL)
                try:
                    out += p.communicate(timeout=5)[0]
                except subprocess.TimeoutExpired:
                    # A child in its own session (nohup, docker compose up -d) still holds the pipe.
                    p.stdout.close()
                    p.wait()
                raise
            code = p.returncode if p.returncode > 0 else (1 if p.returncode else 0)
        except subprocess.TimeoutExpired:
            out += f"\ncheck.{k} timed out after {limit:g} seconds.\n".encode()
            code = 124
        except (OSError, ValueError, IndexError) as e:
            out += f"check.{k} could not start: {e}\n".encode()
            code = 127
        if code:
            break
    tail = out.decode(errors="replace").splitlines()[-40:]
    if tail:
        print("\n".join(tail))
    if before and before == tree(root):
        write(root, {"kind": "check", "k": k, "tree": before, "exit": code,
                      "cmd_sha": cmd_sha(cmd), "trusted": trusted,
                      "session": os.environ.get("CLAUDE_CODE_SESSION_ID", ""), "agent": "", "by": by,
                      "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())})
        note = f"record written for tree {before[:7]}"
    else:
        note = "no record: the run changed a file, so run it again" if before else "no record: git could not hash the tree"
    print(f"check.{k}: exit {code}; {note}")
    return code


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) == 11 and a[0] == "go":
        go(*a[1:])
    elif len(a) in (2, 3) and a[0] == "tree":
        print(tree(*a[1:]))
    elif len(a) == 4 and a[0] == "miss":
        print(check_miss(*a[1:]))
    elif len(a) == 4 and a[0] == "red":
        rec = red(a[1], a[2], a[3] == "1")
        if rec:
            print(rec.get("tree"), rec.get("k"), rec.get("exit"))
    elif len(a) == 3 and a[0] == "review":
        print(review(a[1], a[2], json.loads(sys.stdin.buffer.read())))
    elif len(a) in (2, 3) and a[0] == "review-miss":
        print(review_miss(a[1], a[2:] == ["enforce"]))
    elif len(a) > 1 and a[0] == "refuse":
        trust = a[1] == "--trusted"
        print("\n".join("refused" if not trust and refused(c) else "ok" for c in a[1 + trust:]))
    elif len(a) in (6, 7) and a[0] == "check":
        sys.exit(run_check(a[1], a[2], a[3], a[4] == "1", a[5], float(a[6]) if len(a) == 7 else None))
    else:
        sys.exit("usage: _records.py go <root> <key> <session> <branch> <scope> <deps> <budget> <waive> <go> <risk>"
                 " | tree <root> [rev] | miss <root> <k> <cmd> | red <root> <session> <bound> | check <root> <k> <cmd> <trusted> <by> [seconds]"
                 " | review <root> <start-tree> < SubagentStop payload | review-miss <root> [enforce] | refuse [--trusted] <cmd>...")

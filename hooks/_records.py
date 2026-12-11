import fnmatch, hashlib, json, os, re, shlex, shutil, subprocess, sys, tempfile, time

sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
from _defs import append, git, read_lines
from _growth import budget as project_budget, default_base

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


# Same name rule as harness_file in _common.sh: the physical root, each / as %.
def path(root):
    return os.path.join(os.path.expanduser("~"), ".agentic", "records", os.path.realpath(root).replace("/", "%") + ".jsonl")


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
    # with no budget holds the project budget, and 0 is no limit.
    limits = [int(b) if b.isdigit() else project_budget(root) for b in (str(r.get("budget") or "") for r in recs)]
    return base, min([n for n in limits if n], default=None), str(recs[-1].get("scope") or "")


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


def red(root, session, bound):
    if not os.path.exists(path(root)):
        return None
    t = tree(root)
    rec = t and newest_check(root, t)
    if rec and rec.get("exit") != 0 and (bound or (session and rec.get("session") == session)):
        return rec
    return None


# No shell: the command is an argv, and && is the one operator. The record names the tree only
# when the run left it as it was, so a formatter run needs a second run.
def run_check(root, k, cmd, trusted, by, limit=None):
    # With no shell, cd changes nothing and NAME=value is not a program: the check would run in the wrong place.
    # A * or a bracket goes to the tool as it is, so a quoted glob still works.
    if (re.search(r"[$`|;<>]", cmd) or "&" in cmd.replace("&&", "")
            or any(re.match(r"\s*(\(|cd\s|[A-Za-z_]\w*=)", part) for part in cmd.split("&&"))):
        print(f"check.{k} holds a shell operator other than &&, a cd or an env prefix. Put the command in a script.")
        return 2
    before, out, code = tree(root), b"", 0
    deadline = limit and time.monotonic() + limit
    for part in cmd.split("&&"):
        try:
            r = subprocess.run(shlex.split(part), cwd=root, timeout=limit and max(deadline - time.monotonic(), 0.01), stdin=subprocess.DEVNULL,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            out += r.stdout
            code = r.returncode if r.returncode > 0 else (1 if r.returncode else 0)
        except subprocess.TimeoutExpired as e:
            out += (e.output or b"") + f"\ncheck.{k} timed out after {limit:g} seconds.\n".encode()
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
    elif len(a) in (6, 7) and a[0] == "check":
        sys.exit(run_check(a[1], a[2], a[3], a[4] == "1", a[5], float(a[6]) if len(a) == 7 else None))
    else:
        sys.exit("usage: _records.py go <root> <key> <session> <branch> <scope> <deps> <budget> <waive> <go> <risk>"
                 " | tree <root> [rev] | miss <root> <k> <cmd> | red <root> <session> <bound> | check <root> <k> <cmd> <trusted> <by> [seconds]")

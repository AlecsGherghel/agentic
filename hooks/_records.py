import json, os, sys, time

sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
from _defs import append, git, read_lines
from _growth import default_base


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
    return base, str(recs[-1].get("budget") or "")


if __name__ == "__main__":
    if len(sys.argv) != 12 or sys.argv[1] != "go":
        sys.exit("usage: _records.py go <root> <key> <session> <branch> <scope> <deps> <budget> <waive> <go> <risk>")
    go(*sys.argv[2:])

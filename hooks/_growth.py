import os, re, sys

sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
from _defs import git, is_test, ours


def measure(root, base):
    m = dict.fromkeys(("code_added", "code_removed", "test_added", "test_removed", "files", "new_files"), 0)
    for line in git(root, "diff", "--numstat", base, "--").stdout.splitlines():
        cols = line.split("\t", 2)
        if len(cols) < 3 or not cols[0].isdigit() or ours(cols[2]):
            continue
        kind = "test" if is_test(cols[2]) else "code"
        m[kind + "_added"] += int(cols[0]); m[kind + "_removed"] += int(cols[1] or 0); m["files"] += 1
    for rel in git(root, "ls-files", "--others", "--exclude-standard").stdout.splitlines():
        if ours(rel):
            continue
        try:
            with open(os.path.join(root, rel), "rb") as f:
                blob = f.read(1 << 20)
        except OSError:
            continue
        if b"\0" in blob:
            continue
        kind = "test" if is_test(rel) else "code"
        m[kind + "_added"] += blob.count(b"\n") + (1 if blob and not blob.endswith(b"\n") else 0)
        m["files"] += 1; m["new_files"] += 1
    return m


def budget(root):
    lines = 300
    hy = os.path.join(root, ".agentic", "harness.yml")
    if os.path.exists(hy):
        with open(hy, encoding="utf-8") as f:
            m = re.search(r"^budget:[ \t]*\n(?:[ \t]*#.*\n)*[ \t]+lines:[ \t]*([0-9]+|~)", f.read(), re.M)
        if m and m.group(1) != "~":
            lines = int(m.group(1))
    return lines or None   # 0 is the only way to switch it off


def weighted(m):
    return m["code_added"] + m["test_added"] // 2


def line(m, budget):
    return (f"Growth: code +{m['code_added']} −{m['code_removed']}, tests +{m['test_added']} −{m['test_removed']}, "
            f"in {m['files']} files ({m['new_files']} new); budget {weighted(m)}/{budget or 'off'}")


def default_base(root):
    ref = git(root, "symbolic-ref", "-q", "refs/remotes/origin/HEAD").stdout.strip()
    if not ref:
        ref = next((b for b in ("main", "master") if git(root, "rev-parse", "-q", "--verify", f"refs/heads/{b}").returncode == 0), "")
    branch = git(root, "rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    if not ref or ref.rsplit("/", 1)[-1] == branch:
        return "HEAD"
    return git(root, "merge-base", "HEAD", ref).stdout.strip() or "HEAD"


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        sys.exit("usage: _growth.py <root> [base]")
    root = os.path.realpath(sys.argv[1])
    m, b = measure(root, sys.argv[2] if len(sys.argv) == 3 else default_base(root)), budget(root)
    print(line(m, b))
    sys.exit(2 if b and weighted(m) > b else 0)

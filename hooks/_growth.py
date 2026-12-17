import fnmatch, os, re, sys

sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
from _defs import git, is_skipped, is_test, main_root, ours

DOC_NAMES = ("README*", "CHANGELOG*", "CHANGES*", "LICENSE*", "CONTRIBUTING*", "CODE_OF_CONDUCT*", "SECURITY*",
             "SKILL.md", "CLAUDE.md", "AGENTS.md", "GEMINI.md")
DOC_EXT = (".md", ".txt", ".rst")


def kind_of(rel):
    if ours(rel) or is_skipped(rel):
        return None
    if rel.lower().endswith(DOC_EXT) or any(fnmatch.fnmatchcase(rel.rsplit("/", 1)[-1], g) for g in DOC_NAMES):
        return "docs"
    return "test" if is_test(rel) else "code"


# A merge since base brought in lines nobody wrote here, so its share comes off
# per file. Not when base already holds its other parent (nothing new came in),
# nor when that side forked at or after base, which makes it this session's topic
# branch, unless the default branch already holds it while HEAD is elsewhere, or,
# on the default branch, the remote holds that side but not the merge (a pull).
# shortcut: a pulled merge counts as the session's once pushed, upgrade if pull-then-push sessions trip the budget.
def foreign_merges(root, base):
    out, ref = [], default_ref(root)
    name = ref.rsplit("/", 1)[-1]
    remote = ref if ref.startswith("refs/remotes/") else \
        git(root, "rev-parse", "-q", "--symbolic-full-name", "@{u}").stdout.strip()
    elsewhere = bool(ref) and name != git(root, "rev-parse", "--abbrev-ref", "HEAD").stdout.strip()

    def under(a, b):
        return bool(b) and git(root, "merge-base", "--is-ancestor", a, b).returncode == 0

    for c in git(root, "rev-list", "--first-parent", "--merges", f"{base}..HEAD").stdout.split():
        if under(f"{c}^2", base):
            continue
        fork = git(root, "merge-base", f"{c}^1", f"{c}^2").stdout.strip()
        if elsewhere:
            upstream = under(f"{c}^2", ref) or under(f"{c}^2", f"refs/heads/{name}")
        else:
            upstream = under(f"{c}^2", remote) and not under(c, remote)
        if under(base, fork) and not upstream:
            continue
        out.append(c)
    return out


def merged_in(root, base):
    lines = {}
    for c in foreign_merges(root, base):
        for line in git(root, "diff", "--numstat", f"{c}^1", c, "--").stdout.splitlines():
            cols = line.split("\t", 2)
            if len(cols) == 3 and cols[0].isdigit():
                add, rem = lines.get(cols[2], (0, 0))
                lines[cols[2]] = (add + int(cols[0]), rem + int(cols[1]))
    return lines


def measure(root, base):
    m = dict.fromkeys(("code_added", "code_removed", "test_added", "test_removed", "docs_added", "docs_removed",
                       "files", "new_files"), 0)
    merged = merged_in(root, base)
    for line in git(root, "diff", "--numstat", base, "--").stdout.splitlines():
        cols = line.split("\t", 2)
        kind = kind_of(cols[2]) if len(cols) == 3 and cols[0].isdigit() else None
        if not kind:
            continue
        add, rem = merged.get(cols[2], (0, 0))
        add, rem = max(int(cols[0]) - add, 0), max(int(cols[1] or 0) - rem, 0)
        if cols[2] in merged and not (add or rem):
            continue
        m[kind + "_added"] += add; m[kind + "_removed"] += rem; m["files"] += kind != "docs"
    for rel in git(root, "ls-files", "--others", "--exclude-standard").stdout.splitlines():
        kind = kind_of(rel)
        if not kind:
            continue
        try:
            with open(os.path.join(root, rel), "rb") as f:
                blob = f.read(1 << 20)
        except OSError:
            continue
        if b"\0" in blob:
            continue
        m[kind + "_added"] += blob.count(b"\n") + (1 if blob and not blob.endswith(b"\n") else 0)
        m["files"] += kind != "docs"; m["new_files"] += kind != "docs"
    return m


def budget(root):
    lines = 300
    main = main_root(root)
    hy = os.path.join(main, ".agentic", "harness.yml")
    # Same name rule as harness_file in _common.sh: the trusted copy outranks the live file.
    trusted = os.path.join(os.path.expanduser("~"), ".agentic", "trusted", os.path.realpath(main).replace("/", "%") + ".yml")
    if os.path.exists(trusted):
        hy = trusted
    if os.path.exists(hy):
        with open(hy, encoding="utf-8") as f:
            m = re.search(r"^budget:[ \t]*\n(?:[ \t]*#.*\n)*[ \t]+lines:[ \t]*([0-9]+|~)", f.read(), re.M)
        if m and m.group(1) != "~":
            lines = int(m.group(1))
    return lines or None   # 0 is the only way to switch it off


def weighted(m):
    return m["code_added"] + m["test_added"] // 2


def line(m, budget):
    docs = f"docs +{m['docs_added']} −{m['docs_removed']}, " if m["docs_added"] or m["docs_removed"] else ""
    return (f"Growth: code +{m['code_added']} −{m['code_removed']}, tests +{m['test_added']} −{m['test_removed']}, {docs}"
            f"in {m['files']} files ({m['new_files']} new); budget {weighted(m)}/{budget or 'off'}")


def default_ref(root):
    ref = git(root, "symbolic-ref", "-q", "refs/remotes/origin/HEAD").stdout.strip()
    return ref or next((b for b in ("main", "master") if git(root, "rev-parse", "-q", "--verify", f"refs/heads/{b}").returncode == 0), "")


def default_base(root):
    ref = default_ref(root)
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

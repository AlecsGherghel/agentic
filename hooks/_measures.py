import os, re, sys

sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
import _bloat, _comments, _defs, _deps, _growth, _records

# A count, not a parser: it is exact about what it counts. A loosened matcher goes to the reviewer.
BASH_ASSERT = r"^\s*(ck|assert\w*|fail)\b"
ASSERT = {
    "py": r"^\s*assert\b|self\.assert\w+\(|pytest\.raises\(|\.assert_(called|awaited|has_calls|not_called)\w*\(",
    "js": r"\bexpect\(|\bassert(\.\w+)?\(|\.should\b",
    "go": r"\bt\.(Error|Errorf|Fatal|Fatalf|Fail|FailNow)\(|\b(assert|require)\.\w+\(",
    "sh": BASH_ASSERT,
    "bats": BASH_ASSERT + r"|^\s*\[\[? .* \]\]?\s*$",
}
# .only is here because it stops each other test of the file.
SKIP = {
    "py": r"@pytest\.mark\.(skip|skipif|xfail)|pytest\.(skip|xfail)\(|@unittest\.skip|raise (unittest\.)?SkipTest",
    "js": r"\b(it|test|describe)\.(skip|todo|only)\b|\bx(it|test|describe)\(",
    "go": r"\bt\.Skip(f|Now)?\(",
    "bats": r"^\s*skip\b",
}
SHELL = {"sh": "sh", "bash": "sh", "bats": "bats"}


def kind(rel):
    return _defs.lang(rel) or SHELL.get(rel.rsplit(".", 1)[-1].lower())


def listed(root, *args):
    return [r for r in _defs.git(root, args[0], "-z", *args[1:]).stdout.split("\0") if r and "\n" not in r]


def tests(root, base, tree):
    skips = []
    for rel, (_, numbers) in sorted(_comments.added_lines(root, base, tree).items()):
        rx = SKIP.get(kind(rel))
        lines = (_comments.read(os.path.join(root, rel)) or "").splitlines() if rx and _defs.is_test(rel) else []
        skips += [f"{rel}:{n}" for n in numbers if n <= len(lines) and re.search(rx, lines[n - 1])]
    # The total over the changed test files, so a move between files is no finding.
    rels = [r for r in dict.fromkeys(listed(root, "diff", "--name-only", "--no-renames", base, "--")
                                     + listed(root, "ls-files", "--others", "--exclude-standard"))
            if _defs.is_test(r) and kind(r) in ASSERT]
    before = after = 0
    for rel, old in zip(rels, _defs.baseline_blobs(root, base, rels) if rels else []):
        if old is _defs.TOO_BIG:
            continue
        rx = re.compile(ASSERT[kind(rel)])
        before += sum(1 for line in (old or "").splitlines() if rx.search(line))
        after += sum(1 for line in (_comments.read(os.path.join(root, rel)) or "").splitlines() if rx.search(line))
    return skips, before, after


def some(items):
    return ", ".join(items[:10]) + (f" and {len(items) - 10} more" if len(items) > 10 else "")


# Each line starts with "Measure <name>:". agentic stats groups the log by that part.
def misses(root, key):
    go = next((r for r in _records.read(root, "go") if r.get("key") == key), None)
    terms = _records.task_base(root, key)
    if not go or not terms:
        return []
    base, budget, _ = terms
    if not base:
        print(f"Measure base: the base of task {key} is not a commit that HEAD holds, so the measures have no base.")
        sys.exit(3)
    out = []
    m = _growth.measure(root, base)
    if budget and _growth.weighted(m) > budget:
        out.append(f"Measure growth: {_growth.weighted(m)} weighted lines over the {budget}-line budget of the go"
                   f" (code +{m['code_added']}, tests +{m['test_added']}; tests count half).")
    added, removed = _defs.changed_definitions(root, base)
    out += ["Measure duplicate: " + d
            for d in _defs.duplicates(root, "", added, removed, _defs.index_at(root, base, [n for _, n in added]))]
    out += [f"Measure callers: removed `{name}` still has callers: {', '.join(where)}."
            for name, where in _defs.open_callers(root, "", removed)]
    # The whole name, in the spelling of _deps.pep508: a go.mod path and a scoped npm name hold / and @.
    allowed = {d.lower().replace("_", "-") for d in str(go.get("deps") or "").split()}
    new = sorted({n for _, n in _deps.added_since(root, base) if n.lower().replace("_", "-") not in allowed})
    if new:
        out.append(f"Measure dependency: {some(new)} not in the deps of the go.")
    tree = _records.tree(root) or None
    ac, at, bc, bt = _comments.measure(root, base, tree)
    if _comments.over(ac, at, bc, bt):
        out.append(f"Measure comments: {ac} of the {at} added lines are comments, against {bc} of {bt} in those files at the base.")
    debug = _bloat.debug_lines(root, "", base, tree)
    if debug:
        out.append(f"Measure debug: debug statements on added lines: {some(debug)}.")
    skips, before, after = tests(root, base, tree)
    if skips:
        out.append(f"Measure skip: added skip lines in tests: {some(skips)}.")
    if after < before and "tests" not in str(go.get("waive") or "").split():
        out.append(f"Measure assertions: {after} assertion lines in the changed test files, {before} at the base.")
    return out


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: _measures.py <root> <key>")
    for line in misses(*sys.argv[1:]):
        print(line)

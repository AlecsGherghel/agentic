import fnmatch, os, re, sys, time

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
            for d in _defs.duplicates(added, removed, _defs.index_at(root, base, [n for _, n in added]))]
    out += [f"Measure callers: removed `{name}` still has callers: {', '.join(where)}."
            for name, where in _defs.open_callers(root, removed)]
    # The whole name, in the spelling of _deps.pep508: a go.mod path and a scoped npm name hold / and @.
    allowed = {d.lower().replace("_", "-") for d in str(go.get("deps") or "").split()}
    new = sorted({n for _, n in _deps.added_since(root, base) if n.lower().replace("_", "-") not in allowed})
    if new:
        out.append(f"Measure dependency: {some(new)} not in the deps of the go.")
    tree = _records.tree(root) or None
    ac, at, bc, bt = _comments.measure(root, base, tree)
    if _comments.over(ac, at, bc, bt):
        out.append(f"Measure comments: {ac} of the {at} added lines are comments, against {bc} of {bt} in those files at the base.")
    debug = _bloat.debug_lines(root, base, tree)
    if debug:
        out.append(f"Measure debug: debug statements on added lines: {some(debug)}.")
    skips, before, after = tests(root, base, tree)
    if skips:
        out.append(f"Measure skip: added skip lines in tests: {some(skips)}.")
    if after < before and "tests" not in str(go.get("waive") or "").split():
        out.append(f"Measure assertions: {after} assertion lines in the changed test files, {before} at the base.")
    docs = _bloat.new_docs(root, base)
    if docs:
        out.append(f"Measure docs: new ad-hoc docs: {some(docs)}. Put each under .docs/ or remove it.")
    outside = _records.outside(root, base, terms[2]) if terms[2] else []
    if outside:
        out.append(f"Measure scope: outside the scope of the go: {some(outside)}. The scope of a go cannot change. Move the change"
                   " into the scope, or stop and ask the user, who can commit by hand or close this task so that a new task takes the wider scope.")
    return out


# What the brief must declare, from decision 2 of the phase 4 spec. A word of letters matches a whole
# path part between / _ . -, a word that ends in / is a folder, and each other word is a glob on the file name.
RISK = {
    "auth": "auth oauth login password secret token credential permission acl jwt sso crypto"
            " *.pem *.key *.p12 *.pfx *.jks *.keystore id_rsa* id_dsa* id_ecdsa* id_ed25519*",
    "money": "payment billing invoice checkout price pricing refund charge payout tax vat ledger subscription",
    "data": "migrations/ db/migrate/ alembic/ *.sql schema.prisma",
    "hooks": "hooks/ .husky/ .githooks/ .pre-commit-config.yaml",
    "ci": ".github/ .gitlab-ci.yml .circleci/ Jenkinsfile",
    "infra": "*.tf Dockerfile* *compose*.yml k8s/ helm/ .env*",
    "agent": ".claude/ CLAUDE.md AGENTS.md .mcp.json",
    "deps": "*.lock *-lock.* go.sum",
}
MARKER = re.compile(r"(#|//|/\*|--|;|<!--)\s*shortcut:")


def risk_area(rel, extra=()):
    low = rel.lower()
    parts, name = set(re.split(r"[/_.-]", low)), low.rsplit("/", 1)[-1]
    for area, words in [*RISK.items(), ("project", " ".join(extra))]:
        for w in words.lower().split():
            if (w in parts if w.isalpha() else ("/" + low).find("/" + w) >= 0 if w.endswith("/")
                    else fnmatch.fnmatchcase(name, w) or fnmatch.fnmatchcase(low, w)):
                return area
    return "deps" if _deps.manifest(rel.rsplit("/", 1)[-1]) else ""


def project_risk(trusted):
    m = re.search(r"^risk:[ \t]*\n(?:[ \t]*#.*\n)*[ \t]+paths:(.*(?:\n[ \t]+-[ \t].*)*)", _comments.read(trusted) or "", re.M) if trusted else None
    return re.sub(r"(?m)\s#.*$|^\s*-\s|[\[\],\"']", " ", m.group(1)).split() if m else []


def removed_assertions(root, base, tree):
    out = []
    for rel in listed(root, "diff", "--name-only", "--no-renames", "--diff-filter=MD", base, tree, "--"):
        if not (_defs.is_test(rel) and kind(rel) in ASSERT):
            continue
        rx = re.compile(ASSERT[kind(rel)])
        diff = _defs.git(root, "diff", "-U0", "--no-color", "--no-ext-diff", "--no-renames", base, tree, "--", rel).stdout
        out += [f"{rel}: {l[1:].strip()[:60]}" for l in diff.splitlines() if l.startswith("-") and not l.startswith("---") and rx.search(l[1:])]
    return out


DIRTY = "the work tree is not the tree of HEAD, so no record names what the push sends"


# A new branch has no remote ref, so the default branch of the remote stands in.
def remote_tip(root, remote):
    branch = _defs.git(root, "rev-parse", "--abbrev-ref", "HEAD").stdout.strip()
    # The order of push_remote in guard-outbound.sh.
    remote = remote or next(filter(None, (_defs.git(root, "config", k).stdout.strip() for k in (
        f"branch.{branch}.pushRemote", "remote.pushDefault", f"branch.{branch}.remote"))), "origin")
    old = next(filter(None, (_defs.git(root, "rev-parse", "-q", "--verify", f"refs/remotes/{remote}/{b}^{{commit}}").stdout.strip()
                             for b in (branch, "HEAD", "main", "master"))), "")
    return remote, branch, old


def check_item(root, head, cmd):
    recs = [r for r in _records.read(root, "check")
            if r.get("k") == "full" and r.get("tree") == head and cmd and r.get("cmd_sha") == _records.cmd_sha(cmd)]
    ok = bool(recs) and recs[-1].get("exit") == 0 and recs[-1].get("trusted") is True
    return ("Check", "" if ok else "no check.full in the trusted copy" if not cmd else
            f"no passed record of the trusted check.full for tree {head[:7]}", f"check full {str(recs[-1].get('ts'))[11:16]}" if ok else "")


def tests_item(root, base, head, skips):
    gone = removed_assertions(root, base, head)
    return "Tests", "; ".join(skips + ([f"changed or removed assertion lines: {some(gone)}"] if gone else [])), "tests ok"


# Plumbing, because the log.* config of a user can hide a merge or a root commit from git log. -m lists the files
# of a merge against each parent. The split at a newline keeps a path that holds one.
def sent_files(root, old):
    revs = _defs.git(root, "rev-list", "HEAD", f"^{old}")
    revs.check_returncode()
    out = []
    for c in revs.stdout.split():
        diff = _defs.git(root, "diff-tree", "-r", "-m", "--root", "--no-commit-id", "--name-only", "--no-renames", "-z", c)
        diff.check_returncode()
        out += filter(None, re.split(r"[\0\n]", diff.stdout))
    return sorted(set(out))


# A push or a PR with no /flow task: no go, so no scope, no measures and no review. The same shape as gate().
# TASK.md is the agent's to edit, so a dropped task or a changed branch: line must not open this path for
# the commits of the task. Only the go record tells.
# shortcut: work after the task on the same branch asks too, upgrade when a record marks the end of a task
# into is the base branch, for a PR only: the PR holds each commit that this branch of origin lacks.
def direct(root, cmd, trusted, remote, into=""):
    head = _records.tree(root, "HEAD")
    if not head or head != _records.tree(root):
        return DIRTY, []
    remote, branch, old = remote_tip(root, remote)
    what = "the PR holds" if into else "the push sends"
    if into:
        tip, now = (_defs.git(root, "rev-parse", "-q", "--verify", f"{r}^{{commit}}").stdout.strip() for r in (f"refs/remotes/{remote}/{branch}", "HEAD"))
        if branch == "HEAD" or tip != now:
            return f"the branch is not on the remote {remote} at HEAD; push it first", []
        remote, old = "origin", _defs.git(root, "rev-parse", "-q", "--verify", f"refs/remotes/origin/{into}^{{commit}}").stdout.strip()
        if not old:
            return f"origin has no fetched ref of the base {into}, so the commits that the PR holds are unknown", []
    base = _defs.git(root, "merge-base", old, "HEAD").stdout.strip() if old else ""
    if not base:
        return f"HEAD holds no known commit of the remote {remote}, so the commits that {what} are unknown", []
    for r in _records.read(root, "go"):
        if r.get("branch") == branch and _defs.git(root, "rev-list", "--count", "HEAD", f"^{r.get('base')}", f"^{old}").stdout.strip() != "0":
            return f"{what} commits made since the go of the /flow task {r.get('key')}, which no open task judges", []
    skips = tests(root, base, head)[0]
    risky = [f"{r} ({a})" for r in sent_files(root, old) for a in [risk_area(r, project_risk(trusted))] if a]
    return "", [check_item(root, head, cmd),
                tests_item(root, base, head, [f"added skip lines in tests: {some(skips)}"] if skips else []),
                ("Risk", some(risky), "risk none")]


# The push column of table 3.6. Each item is (name, miss, value): one miss gives the ask, and a
# precondition that fails comes back alone, as text. Any doubt is a miss.
def gate(root, key, cmd, trusted, action, remote=""):
    head = _records.tree(root, "HEAD")
    if not head or head != _records.tree(root):
        return DIRTY, []
    # The newest go names the actions: the hook writes them from the trusted modes, so a level change after
    # the first go counts. The risk comes from TASK.md, so each area that one go declared stays.
    gos = [r for r in _records.read(root, "go") if r.get("key") == key]
    go = gos[-1] if gos else None
    terms = _records.task_base(root, key)
    if not go or not terms or not terms[0]:
        return f"task {key} has no go record with a base that HEAD holds", []
    if action not in str(go.get("go") or "").split():
        return f"the go of task {key} does not name {action}", []
    base, budget, scope = terms
    # A push sends each commit that the remote branch lacks, and a commit before the base has no record.
    # shortcut: a remote with no fetched ref at all passes, make it a miss when a project pushes to such a remote
    if action == "push":
        remote, branch, old = remote_tip(root, remote)
        n = _defs.git(root, "rev-list", "--count", base, f"^{old}").stdout.strip() if old else "0"
        if n != "0":
            return (f"the push sends {n or 'some'} commit(s) older than the task base {base[:7]}, which no record judged."
                    f" Show them to the user ({remote}/{branch}..{base[:7]}) and push them with an explicit yes first"), []
    items = [check_item(root, head, cmd)]

    group = _records.review_group([r for r in _records.read(root, "review") if r.get("tree") == head])
    bad = _records.review_miss(root) and "no clean review record" or next(
        (f"{n} {r.get(f)}" for r in group for f, n in (("should_fix", "open should-fix"), ("declined", "declined"))
         if r.get(f) != 0), "") or (not group or any(r.get("agent") != "reviewer" for r in group)) and "no record of the reviewer agent"
    last = group[-1] if group else {}
    items.append(("Review", f"{bad} for tree {head[:7]}" if bad else "", f"review r{last.get('re') or 1} {last.get('model') or '?'} 0/0"))

    try:
        found = misses(root, key)
    except SystemExit:
        found = ["Measure base: unknown"]
    except Exception:
        found = ["Measure error: could not compute"]
    # The lower of the go budget and the project budget. With both off, growth has no limit.
    m, limit = _growth.measure(root, base), min([n for n in (budget, _growth.budget(root)) if n], default=None)
    over = [f"growth {_growth.weighted(m)}/{limit}"] if limit and _growth.weighted(m) > limit else []
    marks = []
    for rel, (_, numbers) in sorted(_comments.added_lines(root, base, head).items()):
        lines = (_comments.read(os.path.join(root, rel)) or "").splitlines()
        marks += [f"{rel}:{n}" for n in numbers if n <= len(lines) and MARKER.search(lines[n - 1])]
    docs = _bloat.new_docs(root, base)
    measures = (over + [f.split(": ", 1)[-1] for f in found if not f.startswith(("Measure skip", "Measure assertions", "Measure growth", "Measure docs", "Measure scope"))]
                + ([f"new shortcut: marker at {some(marks)}"] if marks else []) + ([f"ad-hoc docs {some(docs)}"] if docs else []))
    items.append(("Measures", "; ".join(measures), f"growth {_growth.weighted(m)}/{limit or 'off'}"))

    items.append(tests_item(root, base, head, [f.split(": ", 1)[-1] for f in found if f.startswith("Measure skip")]))

    changed = [r for r in listed(root, "diff", "--name-only", "--no-renames", base, head, "--") if not _records.left_out(r)]
    out = _records.outside(root, base, scope) if scope else []
    items.append(("Scope", "the go has no scope" if not scope else f"outside the scope: {some(out)}" if out else "",
                  f"scope {len(changed)}/{len(changed)}"))

    # shortcut: a declared risk area asks too, upgrade with the content rows of annex D (migrations, workflows)
    declared, extra = sorted({a for r in gos for a in str(r.get("risk") or "").split() if a != "none"}), project_risk(trusted)
    risky = [f"{r} ({a}, {'declared' if a in declared else 'not declared'})" for r in changed for a in [risk_area(r, extra)] if a]
    items.append(("Risk", some(risky) if risky else f"the go declares {' '.join(declared)}" if declared else "", "risk none"))
    return "", items


def gate_text(subject, pre, items):
    if pre:
        return f"Evidence gate: {pre}."
    miss = [(n, d) for n, d, _ in items if d]
    if not miss:
        return "  " + " · ".join(v for _, _, v in items)
    return (f"Evidence gate miss — {', '.join(n for n, _ in miss)} ({len(miss)} of {len(items)}), {subject}. "
            + " ".join(f"{n}: {d}." for n, d in miss))


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) in (6, 7) and a[0] in ("gate", "items") or len(a) in (5, 6) and a[0] == "direct":
        try:
            pre, items = direct(*a[1:]) if a[0] == "direct" else gate(*a[1:])
        except Exception:
            sys.exit(2)
        if a[0] == "items":
            print("\n".join([f"MISS  {pre}"] if pre else [f"{'MISS' if d else 'ok  '}  {n}: {d or v}" for n, d, v in items]))
        else:
            print(gate_text(f"task {a[2]}" if a[0] == "gate" else "direct PR" if len(a) == 6 else "direct push", pre, items))
        sys.exit(1 if pre or any(d for _, d, _ in items) else 0)
    if len(a) == 7 and a[0] == "passed":
        _records.write(a[1], {"kind": "gate", "action": a[2], "tree": _records.tree(a[1], "HEAD"), "head": a[3], "branch": a[4],
                              "remote": a[5], "items": a[6],
                              "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())})
        sys.exit(0)
    if len(a) != 2:
        sys.exit("usage: _measures.py <root> <key> | gate|items <root> <key> <check.full> <trusted copy> <action> [<remote>]"
                 " | direct <root> <check.full> <trusted copy> <remote> [<base branch>] | passed <root> <action> <head> <branch> <remote> <items>")
    for line in misses(*a):
        print(line)

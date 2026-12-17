# The only copy of the definition regexes and the test-path rule. A regex, not a
# parser: nested and dynamic definitions are missed on purpose.
import fnmatch, json, os, re, shutil, subprocess, sys, tempfile, time
sys.dont_write_bytecode = True   # hooks/ is a live install: no __pycache__ in it
from _atomic import write_json

TEST_DIRS = {"test", "tests", "__tests__", "spec", "specs", "testing"}
TEST_FILES = ("test_*.py", "*_test.py", "*_test.go", "*.test.*", "*.spec.*", "*_spec.rb", "conftest.py", "tests.rs", "*.bats")
SKIP_DIRS = {"node_modules", "vendor", "dist", "build", "target", ".git", "__pycache__", ".venv", "venv", ".tox", "coverage",
             "migrations"}
SKIP_FILES = ("*.min.js", "*.min.css", "*.d.ts", "*_pb2.py", "*.pb.go", "*.generated.*", "package-lock.json",
              "yarn.lock", "pnpm-lock.yaml", "Cargo.lock", "poetry.lock", "Gemfile.lock", "go.sum")

LANG = {"py": "py", "js": "js", "jsx": "js", "mjs": "js", "cjs": "js", "ts": "js", "tsx": "js",
        "go": "go", "rs": "rs", "rb": "rb", "java": "jvm", "kt": "jvm"}
PATTERNS = {
    "py": re.compile(r"^(?:async[ \t]+)?(?:def|class)[ \t]+([A-Za-z_]\w*)"),
    "js": re.compile(r"^(?:export[ \t]+(?:default[ \t]+)?)?(?:declare[ \t]+)?(?:async[ \t]+)?(?:abstract[ \t]+)?"
                     r"(?:function[ \t]*\*?|class|const|let|var|interface|type|enum)[ \t]+([A-Za-z_$][\w$]*)"),
    "go": re.compile(r"^(?:func[ \t]+(?:\([^)]*\)[ \t]*)?|type[ \t]+)([A-Za-z_]\w*)"),
    "rs": re.compile(r"^(?:pub(?:\([^)]*\))?[ \t]+)?(?:async[ \t]+)?(?:unsafe[ \t]+)?"
                     r"(?:fn|struct|enum|trait|type|const|static)[ \t]+(\w+)"),
    "rb": re.compile(r"^[ \t]*(?:def[ \t]+(?:self\.)?|class[ \t]+|module[ \t]+)([A-Za-z_]\w*[?!]?)"),
    "jvm": re.compile(r"^(?:(?:public|private|protected|internal|static|final|abstract|sealed|data|open|inline|"
                      r"value|enum|annotation|suspend|override)[ \t]+)*(?:class|interface|object|enum|record|fun)"
                      r"[ \t]+(?:<[^>]*>[ \t]*)?(?:\w+\.)?([A-Za-z_]\w*)"),
}
GENERIC = {"main", "init", "run", "get", "set", "test", "setup", "open", "close", "read", "write", "start", "stop",
           "load", "save", "update", "create", "delete", "handle", "render", "index", "new", "call", "apply",
           "config", "admin", "command"}
# Names shared by design: a receiver method, a method inside a Ruby class, an
# unexported module const. In the map, never a duplicate or open-callers finding.
METHOD = {
    "js": re.compile(r"^(?:const|let|var)[ \t]"),
    "go": re.compile(r"^func[ \t]+\("),
    "rb": re.compile(r"^[ \t]+def[ \t]"),
}
SHARED = re.compile(r"util|helper|lib|common|shared|service|component|hook|core|model|schema|api", re.I)
MAP_CHARS = 2000
MAX_BYTES = 1 << 20
MAX_FILES = 400
GLOBS = [":(icase)*." + ext for ext in LANG]
TOO_BIG = object()


def is_test(rel):
    parts = rel.replace("\\", "/").split("/")
    return any(p in TEST_DIRS for p in parts) or any(fnmatch.fnmatchcase(parts[-1], g) for g in TEST_FILES)


def is_skipped(rel):
    parts = rel.replace("\\", "/").split("/")
    return any(p in SKIP_DIRS for p in parts[:-1]) or any(fnmatch.fnmatchcase(parts[-1], g) for g in SKIP_FILES)


def ours(rel):
    return rel.startswith((".agentic/", ".docs/"))


def lang(path_or_ext):
    return LANG.get(path_or_ext.rsplit(".", 1)[-1].lower())


def definitions(text, ext):
    key = lang(ext) or ""
    rx, shared = PATTERNS.get(key), METHOD.get(key)
    if not rx:
        return []
    out = []
    for n, line in enumerate(text.splitlines(), 1):
        m = rx.match(line)
        if m:
            out.append((n, m.group(1), bool(shared and shared.match(line))))
    return out


def defines(line, name, ext):
    rx = PATTERNS.get(lang(ext) or "")
    m = rx and rx.match(line)
    return bool(m) and m.group(1) == name


def normalise(name):
    return name.lower().replace("_", "").replace("-", "")


def generic(name):
    n = normalise(name)
    return n in GENERIC or len(n) < 4


def git(root, *a):
    return subprocess.run(["git", "-C", root, *a], capture_output=True, text=True, errors="replace")


# Same rule as main_root in _common.sh: a linked worktree has the trusted copy and the records of its main checkout.
def main_root(root):
    d = git(root, "rev-parse", "--path-format=absolute", "--git-dir", "--git-common-dir").stdout.rstrip("\n").split("\n")
    ok = len(d) == 2 and all(x.startswith("/") for x in d) and d[0] != d[1] and d[1].endswith("/.git")
    return os.path.dirname(d[1]) if ok else root


def build_index(root, seconds=3.0):
    index = {}
    try:
        end = time.monotonic() + seconds
        listed = git(root, "ls-files", "-z").stdout + git(root, "ls-files", "-z", "--others", "--exclude-standard").stdout
        for rel in listed.split("\0"):
            if time.monotonic() > end:
                break
            if not rel or not lang(rel) or is_test(rel) or is_skipped(rel):
                continue
            try:
                with open(os.path.join(root, rel), "rb") as f:
                    blob = f.read(MAX_BYTES)
            except OSError:
                continue
            if b"\0" in blob:
                continue
            for line, name, shared in definitions(blob.decode("utf-8", "replace"), rel):
                index.setdefault(normalise(name), []).append([rel, line, name, shared])
    except Exception:
        pass
    return index


def render_map(index):
    dirs = {}
    for entries in index.values():
        for rel, line, name, _ in entries:
            if not name.startswith("_"):
                dirs.setdefault(os.path.dirname(rel) or ".", []).append((rel, line, name))
    head = "Codebase map (what exists; reuse it; read a file only when you need its details):"
    lines, used = [], len(head)
    for d in sorted(dirs, key=lambda d: (not SHARED.search(d), d)):
        names = list(dict.fromkeys(n for _, _, n in sorted(dirs[d])))
        line = f"{d}/: " + ", ".join(names[:30]) + (", …" if len(names) > 30 else "")
        if used + 1 + len(line) <= MAP_CHARS:
            lines.append(line); used += len(line) + 1
    if not lines:
        return ""
    return "\n".join([head] + lines)


def stem(session_json):
    return session_json[:-5] if session_json.endswith(".json") else session_json


def read_lines(path):
    try:
        with open(path, encoding="utf-8") as f:
            return [l.rstrip("\n") for l in f if l.strip()]
    except OSError:
        return []


def append(path, lines):
    if lines:
        with open(path, "a", encoding="utf-8") as f:
            f.write("".join(l + "\n" for l in lines))


def tree(root):
    # Only source files under the read cap: a large untracked file must not be
    # hashed into .git/objects on every session start.
    scratch = tempfile.mkdtemp()
    idx = os.path.join(scratch, "index")
    env = {**os.environ, "GIT_INDEX_FILE": idx}
    try:
        real = git(root, "rev-parse", "--path-format=absolute", "--git-path", "index").stdout.strip()
        try:
            shutil.copyfile(real, idx)
        except OSError:
            pass   # no commits yet: git builds a fresh index at a path that does not exist
        def run(*a, **kw):
            return subprocess.run(["git", "-C", root, *a], env=env, capture_output=True, text=True,
                                  errors="replace", **kw)
        # ls-files, not add -u: git add fails outright when one glob matches nothing.
        changed = run("ls-files", "-z", "--modified", "--", *GLOBS).stdout.split("\0")
        listed = run("ls-files", "-z", "--others", "--exclude-standard", "--", *GLOBS).stdout.split("\0")
        paths = [rel for rel in dict.fromkeys(changed) if rel]
        paths += [rel for rel in listed if rel and os.lstat(os.path.join(root, rel)).st_size <= MAX_BYTES]
        if paths:
            run("--literal-pathspecs", "add", "-A", "--pathspec-from-file=-", "--pathspec-file-nul",
                input="\0".join(paths))
        out = run("write-tree")
        return out.stdout.strip() if out.returncode == 0 else ""
    except OSError:
        return ""
    finally:
        shutil.rmtree(scratch, ignore_errors=True)


def baseline_blobs(root, base, rels):
    # One cat-file for every file: a git show per file cost seconds on a large change.
    out = subprocess.run(["git", "-C", root, "cat-file", "--batch"], capture_output=True,
                         input="".join(f"{base}:{rel}\n" for rel in rels).encode()).stdout
    blobs, pos = [], 0
    for _ in rels:
        end = out.find(b"\n", pos)
        if end < 0:
            break
        head = out[pos:end].split(b" ")
        if len(head) == 3 and head[2].isdigit():
            size = int(head[2])
            if size > MAX_BYTES:
                blobs.append(TOO_BIG)
            else:
                blobs.append(out[end + 1:end + 1 + size].decode("utf-8", "replace") if head[1] == b"blob" else None)
            pos = end + 1 + size + 1
        else:
            blobs.append(None)   # "<spec> missing": not in the baseline
            pos = end + 1
    return blobs


def changed_definitions(root, base):
    end = time.monotonic() + 3.0
    # A newline would split the cat-file request line.
    def keep(listed):
        return [rel for rel in listed.split("\0")
                if rel and "\n" not in rel and not ours(rel) and not is_skipped(rel) and lang(rel)]
    # Every tracked file, uncapped: the baseline stays the session-start tree, so a
    # removal skipped here is never reported. Only untracked files, which cannot
    # remove a name, are capped.
    tracked = keep(git(root, "diff", "--name-only", "--no-renames", "-z", base, "--").stdout)
    seen = set(tracked)
    untracked = [rel for rel in keep(git(root, "ls-files", "-z", "--others", "--exclude-standard").stdout)
                 if rel not in seen][:MAX_FILES]
    rels = tracked + untracked
    added, removed = [], []
    for rel, old in zip(rels, baseline_blobs(root, base, rels) if rels else []):
        if time.monotonic() > end:
            break
        if old is TOO_BIG:
            continue   # read as no definitions on either side, as tree() leaves big files out
        try:
            path = os.path.join(root, rel)
            if old is None and os.lstat(path).st_size > MAX_BYTES:
                continue   # tree() left it out too, so every name in it would look new
            with open(path, encoding="utf-8", errors="replace") as f:
                new = f.read()
        except OSError:
            new = ""
        before = {n for _, n, shared in definitions(old or "", rel) if not shared}
        after = {n for _, n, shared in definitions(new, rel) if not shared}
        added += [(rel, n) for n in sorted(after - before)]
        removed += [(rel, n) for n in sorted(before - after)]
    return added, removed


# Only the lines of a commit that can define one of the names: the whole tree of a large repo costs seconds.
def index_at(root, rev, names):
    index = {}
    wanted = dict.fromkeys(normalise(n) for n in names if not generic(n))
    patterns = [a for n in wanted for a in ("-e", "_?".join(re.escape(c) for c in n))]
    rows = git(root, "grep", "-nIiE", *patterns, rev, "--", *GLOBS).stdout.splitlines() if patterns else []
    for row in rows:
        parts = row[len(rev) + 1:].split(":", 2)
        if len(parts) != 3 or not parts[1].isdigit() or is_test(parts[0]) or is_skipped(parts[0]):
            continue
        for _, name, shared in definitions(parts[2], parts[0]):
            index.setdefault(normalise(name), []).append([parts[0], int(parts[1]), name, shared])
    return index


# With no index, the session-start snapshot. With no session file, nothing is once-only: the commit gate.
def duplicates(root, session_json, added, removed, index=None):
    base = stem(session_json)
    if index is None:
        try:
            with open(base + ".defs", encoding="utf-8") as f:
                index = json.load(f)
        except (OSError, ValueError):
            return []
    # The index is the tree at the base: a definition moved away still sits there.
    gone = set(removed)
    seen, out, new = set(read_lines(base + ".dupes")) if base else set(), [], []
    for rel, name in added:
        norm = normalise(name)
        if norm in seen or generic(name) or is_test(rel):
            continue
        # Top folders are separate apps in a monorepo; a match across them is rarely a reuse.
        top = os.path.dirname(rel).split("/")[0]
        hit = next((e for e in index.get(norm, []) if e[0] != rel and not e[3] and (e[0], e[2]) not in gone
                    and os.path.dirname(e[0]).split("/")[0] == top), None)
        if hit:
            out.append(f"New definition `{name}` in {rel}; `{hit[2]}` exists at {hit[0]}:{hit[1]}. "
                       "Lean rung 2: reuse it or say why not.")
            new.append(norm); seen.add(norm)
    if base:
        append(base + ".dupes", new)
    return out


def open_callers(root, session_json, removed):
    base = stem(session_json)
    done = set(read_lines(base + ".callers_done")) if base else set()
    todo = [n for n in dict.fromkeys(n for _, n in removed) if n not in done]
    refs, rows = [], []
    if todo:
        # -e, not --: after -- git grep reads a pathspec.
        patterns = [a for n in todo for a in ("-e", n)]
        for row in git(root, "grep", "-nwIF", "--untracked", *patterns, "--", *GLOBS).stdout.splitlines():
            parts = row.split(":", 2)
            if len(parts) == 3 and lang(parts[0]) and not is_skipped(parts[0]):
                rows.append(parts)
    for name in todo:
        # The -w rule: no word character on either side; a name may start with $.
        word = re.compile(r"(?<!\w)" + re.escape(name) + r"(?!\w)")
        hits = [h for h in rows if word.search(h[2])]
        # shortcut: a same-named definition elsewhere hides a real break, upgrade when the index knows modules
        if any(defines(text, name, rel) for rel, _, text in hits):
            continue
        call = re.compile(r"\b" + re.escape(name) + r"\s*\(")
        at = [f"{rel}:{n}" for rel, n, text in hits if call.search(text)]
        if at:
            refs.append((name, at[:10] + (["…"] if len(at) > 10 else [])))
    if base:
        append(base + ".callers_done", todo)
    return refs


def main(argv):
    cmd, root = argv[1], os.path.realpath(argv[2])
    if cmd == "tree":
        sha = tree(root)
        if sha:
            print(sha)
        return
    path = argv[3]
    if cmd == "map":
        index = build_index(root)
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        write_json(path, index)
        out = render_map(index)
        if out:
            print(out)
    elif cmd == "callers":
        for name, at in open_callers(root, path, changed_definitions(root, "HEAD")[1]):
            print(f"{name}: " + ", ".join(at))


if __name__ == "__main__":
    if not (len(sys.argv) == 4 and sys.argv[1] in ("map", "callers") or len(sys.argv) == 3 and sys.argv[1] == "tree"):
        sys.exit("usage: _defs.py map|callers <root> <file> | tree <root>")
    main(sys.argv)

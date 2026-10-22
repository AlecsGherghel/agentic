# The only copy of the definition regexes and the test-path rule. A regex, not a
# parser: nested and dynamic definitions are missed on purpose.
import fnmatch, json, os, re, subprocess, sys, time

TEST_DIRS = {"test", "tests", "__tests__", "spec", "specs", "testing"}
TEST_FILES = ("test_*.py", "*_test.py", "*_test.go", "*.test.*", "*.spec.*", "*_spec.rb", "conftest.py", "tests.rs")
SKIP_DIRS = {"node_modules", "vendor", "dist", "build", "target", ".git", "__pycache__", ".venv", "venv", ".tox", "coverage"}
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
           "load", "save", "update", "create", "delete", "handle", "render", "index", "new", "call", "apply"}
# Names shared by design: a receiver method, a method inside a Ruby class, an
# unexported module const. In the map, never a duplicate or open-callers finding.
METHOD = {
    "js": re.compile(r"^(?:const|let|var)[ \t]"),
    "go": re.compile(r"^func[ \t]+\("),
    "rb": re.compile(r"^[ \t]+def[ \t]"),
}
SHARED = re.compile(r"util|helper|lib|common|shared|service|component|hook|core|model|schema|api", re.I)
MAP_CHARS = 2000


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
                    blob = f.read(1 << 20)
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


def changed_names(root, rel, payload):
    tool, ti = payload.get("tool_name"), payload.get("tool_input") or {}
    if tool == "Edit":
        pairs = [(ti.get("old_string") or "", ti.get("new_string") or "")]
    elif tool == "MultiEdit":
        pairs = [(e.get("old_string") or "", e.get("new_string") or "") for e in ti.get("edits") or []]
    elif tool == "Write":
        old = git(root, "show", f"HEAD:{rel}")
        pairs = [(old.stdout if old.returncode == 0 else "", ti.get("content") or "")]
    else:
        return [], []
    before = {n for old, _ in pairs for _, n, shared in definitions(old, rel) if not shared}
    after = {n for _, new in pairs for _, n, shared in definitions(new, rel) if not shared}
    return sorted(after - before), sorted(before - after)


def edit(root, session_json, payload):
    path = (payload.get("tool_input") or {}).get("file_path") or ""
    if not path:
        return
    rel = os.path.relpath(os.path.realpath(path), root)
    if rel.startswith(".."):
        return
    if not ours(rel):
        try:
            with open(session_json, encoding="utf-8") as f:
                s = json.load(f)
            if s.get("checked"):
                s["checked"] = False
                with open(session_json, "w", encoding="utf-8") as f:
                    json.dump(s, f, ensure_ascii=False)
        except (OSError, ValueError):
            pass
    added, removed = changed_names(root, rel, payload)
    base = stem(session_json)
    append(base + ".removed", [f"{n}\t{rel}" for n in removed])
    if not added or is_test(rel):
        return
    try:
        with open(base + ".defs", encoding="utf-8") as f:
            index = json.load(f)
    except (OSError, ValueError):
        return
    seen, out, new = set(read_lines(base + ".dupes")), [], []
    for name in added:
        norm = normalise(name)
        if norm in seen or generic(name):
            continue
        hit = next((e for e in index.get(norm, []) if e[0] != rel and not e[3]), None)
        if hit:
            out.append(f"New definition `{name}` in {rel}; `{hit[2]}` exists at {hit[0]}:{hit[1]}. "
                       "Lean rung 2: reuse it or say why not.")
            new.append(norm)
    append(base + ".dupes", new)
    if out:
        print("\n".join(out))


def open_callers(root, session_json):
    base = stem(session_json)
    done = set(read_lines(base + ".callers_done"))
    todo = list(dict.fromkeys(l.split("\t", 1)[0] for l in read_lines(base + ".removed")))
    todo = [n for n in todo if n not in done]
    refs = []
    for name in todo:
        # -e, not --: after -- git grep reads a pathspec, not the pattern.
        hits = []
        for row in git(root, "grep", "-nwIF", "--untracked", "-e", name).stdout.splitlines():
            parts = row.split(":", 2)
            if len(parts) == 3 and lang(parts[0]) and not is_skipped(parts[0]):
                hits.append(parts)
        # shortcut: a same-named definition elsewhere hides a real break, upgrade when the index knows modules
        if any(defines(text, name, rel) for rel, _, text in hits):
            continue
        call = re.compile(r"\b" + re.escape(name) + r"\s*\(")
        at = [f"{rel}:{n}" for rel, n, text in hits if call.search(text)]
        if at:
            refs.append((name, at[:10] + (["…"] if len(at) > 10 else [])))
    append(base + ".callers_done", todo)
    return refs


def main(argv):
    cmd, root, path = argv[1], os.path.realpath(argv[2]), argv[3]
    if cmd == "map":
        index = build_index(root)
        os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(index, f)
        out = render_map(index)
        if out:
            print(out)
    elif cmd == "edit":
        edit(root, path, json.load(sys.stdin))
    elif cmd == "callers":
        for name, at in open_callers(root, path):
            print(f"{name}: " + ", ".join(at))


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("map", "edit", "callers"):
        sys.exit("usage: _defs.py map|edit|callers <root> <file>")
    main(sys.argv)

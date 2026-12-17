import fnmatch, os, re

from _defs import git, is_test
from _comments import added_lines, read
from _growth import DOC_NAMES

DOC_DIRS = {"docs", "skills", "agents", "output-styles", "references", ".docs", ".agentic", ".github"}
# print( and console.log( are how CLIs write output, so only debugger-only calls count.
JS = re.compile(r"^\s*debugger;?\s*$")
DEBUG = {
    ".py": re.compile(r"\bbreakpoint\(|\bpdb\.set_trace\("),
    ".rb": re.compile(r"\bbinding\.pry\b|\bbyebug\b"),
    ".rs": re.compile(r"\bdbg!\("),
    **dict.fromkeys((".js", ".jsx", ".mjs", ".cjs", ".ts", ".tsx"), JS),
}


def new_docs(root, base):
    found = set(git(root, "ls-files", "--others", "--exclude-standard").stdout.splitlines())
    found |= set(git(root, "diff", "--name-only", "--diff-filter=A", base, "--").stdout.splitlines())
    out = []
    for rel in sorted(found):
        parts = rel.split("/")
        if not rel.endswith(".md") or DOC_DIRS & set(parts[:-1]) or is_test(rel):
            continue
        if any(fnmatch.fnmatchcase(parts[-1], g) for g in DOC_NAMES):
            continue
        out.append(rel)
    return out


def debug_lines(root, base, tree=None):
    out = []
    for rel, (_, numbers) in sorted(added_lines(root, base, tree).items()):
        pattern = DEBUG.get(os.path.splitext(rel)[1])
        if not pattern or is_test(rel):
            continue
        text = read(os.path.join(root, rel))
        if text is None:
            continue
        lines = text.splitlines()
        out += [f"{rel}:{n}" for n in numbers if n <= len(lines) and pattern.search(lines[n - 1])]
    return out

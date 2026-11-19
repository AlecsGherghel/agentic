import fnmatch, math, os, re

from _defs import git, is_test
from _comments import added_lines, read

DOC_NAMES = ("README*", "CHANGELOG*", "CHANGES*", "LICENSE*", "CONTRIBUTING*", "CODE_OF_CONDUCT*", "SECURITY*",
             "SKILL.md", "CLAUDE.md", "AGENTS.md", "GEMINI.md")
DOC_DIRS = {"docs", "skills", "agents", "output-styles", "references", ".docs", ".agentic", ".github"}
# print( and console.log( are how CLIs write output, so only debugger-only calls count.
JS = re.compile(r"^\s*debugger;?\s*$")
DEBUG = {
    ".py": re.compile(r"\bbreakpoint\(|\bpdb\.set_trace\("),
    ".rb": re.compile(r"\bbinding\.pry\b|\bbyebug\b"),
    ".rs": re.compile(r"\bdbg!\("),
    **dict.fromkeys((".js", ".jsx", ".mjs", ".cjs", ".ts", ".tsx"), JS),
}


def _at_start(rel, before):
    return any(rel == b or (b.endswith("/") and rel.startswith(b)) for b in before)


def _paths(porcelain):
    return [l[3:].split(" -> ")[-1] for l in porcelain.splitlines() if len(l) > 3]


def new_docs(root, base, dirty_at_start):
    before = _paths(dirty_at_start)
    found = set(git(root, "ls-files", "--others", "--exclude-standard").stdout.splitlines())
    if base:
        found |= set(git(root, "diff", "--name-only", "--diff-filter=A", base, "--").stdout.splitlines())
    out = []
    for rel in sorted(found):
        parts = rel.split("/")
        if not rel.endswith(".md") or DOC_DIRS & set(parts[:-1]) or is_test(rel):
            continue
        if any(fnmatch.fnmatchcase(parts[-1], g) for g in DOC_NAMES) or _at_start(rel, before):
            continue
        out.append(rel)
    return out


def debug_lines(root, dirty_at_start):
    before, out = _paths(dirty_at_start), []
    for rel, (_, numbers) in sorted(added_lines(root).items()):
        pattern = DEBUG.get(os.path.splitext(rel)[1])
        if not pattern or is_test(rel) or _at_start(rel, before):
            continue
        text = read(os.path.join(root, rel))
        if text is None:
            continue
        lines = text.splitlines()
        out += [f"{rel}:{n}" for n in numbers if n <= len(lines) and pattern.search(lines[n - 1])]
    return out


def sized_limit(n):
    return max(n + 3, math.ceil(1.5 * n))

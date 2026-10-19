#!/usr/bin/env python3
# A run wrote 16-19% comment lines into files whose history held 2-4%
# (2026-10-19). Measures that jump for on-stop; it never blocks a commit.
import io
import os
import re
import subprocess
import sys
import tokenize

PREFIXES = ("#", "//", "/*", "*", "--")
SKIP = (".agentic/", ".docs/")
PROSE = (".md", ".txt", ".rst")
HUNK = re.compile(r"^@@ -\S+ \+(\d+)(?:,(\d+))? @@")


def git(root, *args):
    return subprocess.run(["git", "-C", root, "-c", "core.quotePath=false", *args],
                          capture_output=True).stdout


def comment_lines(path, text):
    if path.endswith(".py"):
        try:
            found, prev = set(), tokenize.NEWLINE
            toks = list(tokenize.generate_tokens(io.StringIO(text).readline))
            for k, t in enumerate(toks):
                if t.type == tokenize.COMMENT:
                    found.add(t.start[0])
                if t.type == tokenize.STRING and prev in (tokenize.NEWLINE, tokenize.INDENT, tokenize.DEDENT):
                    j = k + 1
                    while j < len(toks) and toks[j].type in (tokenize.NL, tokenize.COMMENT):
                        j += 1
                    nxt = toks[j].type if j < len(toks) else None
                    if nxt in (tokenize.NEWLINE, tokenize.ENDMARKER):
                        found.update(range(t.start[0], t.end[0] + 1))
                if t.type not in (tokenize.NL, tokenize.COMMENT):
                    prev = t.type
            return found
        except (tokenize.TokenError, SyntaxError):
            pass
    return {n for n, line in enumerate(text.splitlines(), 1) if line.strip().startswith(PREFIXES)}


def read(path):
    try:
        blob = open(path, "rb").read()
    except OSError:
        return None
    return None if b"\0" in blob else blob.decode("utf-8", "replace")


def added_lines(root):
    out, path, old, at, header = {}, None, None, 0, False
    diff = git(root, "diff", "HEAD", "-U0", "--no-color", "--no-ext-diff",
               "--src-prefix=a/", "--dst-prefix=b/").decode("utf-8", "replace")
    for line in diff.splitlines():
        if line.startswith("diff --git "):
            header, path, old = True, None, None
        elif header and line.startswith("--- "):
            old = line[6:] if line.startswith("--- a/") else None
        elif header and line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else None
        elif line.startswith("@@"):
            header, m = False, HUNK.match(line)
            at = int(m.group(1)) if m else 0
        elif line.startswith("+") and path and not header:
            out.setdefault(path, (old, []))[1].append(at)
            at += 1
    for rel in git(root, "ls-files", "--others", "--exclude-standard").decode("utf-8", "replace").splitlines():
        text = read(os.path.join(root, rel))
        if text is not None:
            out[rel] = (None, list(range(1, len(text.splitlines()) + 1)))
    return {p: v for p, v in out.items() if v[1] and not p.startswith(SKIP) and not p.endswith(PROSE)}


def measure(root):
    added_comment = added_total = base_comment = base_total = 0
    for rel, (old_rel, numbers) in added_lines(root).items():
        text = read(os.path.join(root, rel))
        if text is None:
            continue
        found = comment_lines(rel, text)
        added_comment += sum(1 for n in numbers if n in found)
        added_total += len(numbers)
        old = git(root, "show", f"HEAD:{old_rel}") if old_rel else b""
        if old and b"\0" not in old:
            old = old.decode("utf-8", "replace")
            base_comment += len(comment_lines(rel, old))
            base_total += len(old.splitlines())
    return added_comment, added_total, base_comment, base_total


if __name__ == "__main__":
    print(*measure(sys.argv[1]))

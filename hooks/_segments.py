#!/usr/bin/env python3
# Guards must match what executes, not text that merely appears: writing
# documentation that mentions a dangerous command was blocked as if it were
# that command (2026-09-24). Each output line is one command in a canonical
# form, so a guard can anchor on "git push" however the agent spelled it.
import os
import re
import shlex
import sys

HEREDOC = re.compile(r"<<(-?)[ \t]*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\2")
ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=")
WRAPPERS = {
    "if", "then", "else", "elif", "do", "while", "until", "!", "{", "}",
    "time", "nohup", "command", "builtin", "exec", "sudo", "doas", "caffeinate",
    "stdbuf", "ionice", "unbuffer", "chronic", "nice", "xargs", "env", "timeout", "watch",
}
WRAPPER_ARGS = {
    "nice": {"-n"}, "sudo": {"-u", "-g", "-h", "-p", "-C"}, "doas": {"-u", "-C"},
    "xargs": {"-I", "-n", "-P", "-L", "-s", "-d", "-E", "-a"}, "env": {"-u", "-C", "-S"},
    "timeout": {"-s", "-k", "--signal", "--kill-after"}, "ionice": {"-c", "-n", "-p"},
    "watch": {"-n", "-d"},
}
SHELLS = {"bash", "sh", "zsh", "dash", "ksh"}
GIT_ARG_OPTS = {"-C", "-c", "--config-env", "--git-dir", "--work-tree", "--namespace"}


def close_paren(text, i):
    depth, quote = 1, None
    while i < len(text):
        c = text[i]
        if quote:
            if c == quote:
                quote = None
        elif c in "'\"":
            quote = c
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return len(text)


def split(text):
    segs, subs, cur, heredocs = [], [], [], []
    quote, i, n = None, 0, len(text)

    def flush():
        s = "".join(cur).strip()
        if s:
            segs.append(s)
        cur.clear()

    while i < n:
        c = text[i]
        if quote == "'":
            cur.append(c)
            quote = None if c == "'" else quote
            i += 1
        elif c == "\\" and i + 1 < n:
            cur.append(text[i:i + 2])
            i += 2
        # Checked before the double-quote branch: "$(git push)" still runs.
        elif text.startswith("$(", i) and not text.startswith("$((", i):
            j = close_paren(text, i + 2)
            subs.append(text[i + 2:j])
            cur.append("_")
            i = j + 1
        elif c == "`":
            j = text.find("`", i + 1)
            j = n if j < 0 else j
            subs.append(text[i + 1:j])
            cur.append("_")
            i = j + 1
        elif quote == '"':
            cur.append(c)
            quote = None if c == '"' else quote
            i += 1
        elif c in "'\"":
            quote = c
            cur.append(c)
            i += 1
        elif text.startswith("<<<", i):
            cur.append("<<<")
            i += 3
        elif text.startswith("<<", i) and HEREDOC.match(text, i):
            m = HEREDOC.match(text, i)
            heredocs.append((m.group(3), m.group(2) == "", m.group(1) == "-"))
            cur.append(" ")
            i = m.end()
        elif c == "\n" and heredocs:
            flush()
            i += 1
            for delim, expands, tabs in heredocs:
                body = []
                while i < n:
                    end = text.find("\n", i)
                    end = n if end < 0 else end
                    line = text[i:end]
                    i = end + 1
                    if (line.lstrip("\t") if tabs else line).rstrip() == delim:
                        break
                    body.append(line)
                if expands:
                    subs.extend(split("\n".join(body))[1])
            heredocs = []
        elif c in ";&|()\n":
            flush()
            i += 1
        else:
            cur.append(c)
            i += 1
    flush()
    return segs, subs


def normalize(seg, depth):
    try:
        toks = shlex.split(seg)
    except ValueError:
        toks = seg.split()
    while toks:
        head = os.path.basename(toks[0])
        if ASSIGN.match(toks[0]):
            toks.pop(0)
        elif head in WRAPPERS:
            toks.pop(0)
            takes = WRAPPER_ARGS.get(head, set())
            while toks and (toks[0].startswith("-") or (head == "env" and ASSIGN.match(toks[0]))):
                if toks.pop(0) in takes and toks:
                    toks.pop(0)
            if head == "timeout" and toks:
                toks.pop(0)
        elif head == "eval":
            return segments(" ".join(toks[1:]), depth + 1)
        elif head in SHELLS:
            for k, arg in enumerate(toks[1:-1], 1):
                if arg.startswith("-") and not arg.startswith("--") and "c" in arg[1:]:
                    return segments(toks[k + 1], depth + 1)
            break
        else:
            break
    if not toks:
        return []
    out = []
    toks[0] = os.path.basename(toks[0])
    for k, arg in enumerate(toks):
        if arg in ("-exec", "-execdir", "-ok", "-okdir"):
            rest = toks[k + 1:]
            end = next((m for m, x in enumerate(rest) if x in (";", "+")), len(rest))
            out += normalize(shlex.join(rest[:end]), depth + 1)
    if toks[0] == "git":
        k = 1
        while k < len(toks) and toks[k].startswith("-"):
            k += 2 if toks[k] in GIT_ARG_OPTS else 1
        toks = ["git"] + toks[k:]
    elif toks[0] in ("gh", "glab"):
        kept, k = [], 1
        while k < len(toks):
            arg = toks[k]
            if arg in ("-R", "--repo"):
                k += 2
                continue
            if not (arg.startswith("--repo=") or (arg.startswith("-R") and len(arg) > 2)):
                kept.append(arg)
            k += 1
        if len(kept) > 1 and kept[0] != "api" and kept[1].startswith("-"):
            verb = next((m for m in range(2, len(kept)) if not kept[m].startswith("-")), None)
            if verb is not None:
                kept.insert(1, kept.pop(verb))
        toks = [toks[0]] + kept
    return out + [" ".join(t.replace("\n", " ") for t in toks)]


def segments(text, depth=0):
    if depth > 6:
        return []
    segs, subs = split(text.replace("\\\n", " "))
    out = []
    for s in segs:
        out += normalize(s, depth)
    for s in subs:
        out += segments(s, depth + 1)
    return [s for s in out if s.strip()]


if __name__ == "__main__":
    print("\n".join(segments(sys.stdin.read())))

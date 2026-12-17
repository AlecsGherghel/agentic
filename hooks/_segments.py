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
ASSIGN = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?\+?=")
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


def heredoc_body(text, i, delim, tabs):
    body = []
    while i < len(text):
        end = text.find("\n", i)
        end = len(text) if end < 0 else end
        line = text[i:end]
        i = end + 1
        if (line.lstrip("\t") if tabs else line).rstrip() == delim:
            break
        body.append(line)
    return i, body


# Returns the index after the )) that closes (( at j, or None when a lone ) closes
# it first: bash then reads ((cmd) ) as nested subshells. Quoted spans are skipped
# whole, as bash's own scan does: a quoted )) must not end the skip, and giving up
# on a quote let the caller read a << shift inside as a heredoc that hid the next
# lines. An unclosed span gives None, and the caller's path then raises.
def arith_end(text, j):
    depth, k, n = 0, j, len(text)
    while k < n:
        c = text[k]
        if c == "\\":
            k += 2
            continue
        if c == "'" or c == "`":
            k = text.find(c, k + 1)
            if k < 0:
                return None
        elif c == '"':
            k += 1
            while k < n and text[k] != '"':
                if text[k] == "\\":
                    k += 1
                elif text.startswith("$(", k):
                    k = close_paren(text, k + 2)
                elif text[k] == "`":
                    k = text.find("`", k + 1)
                    if k < 0:
                        return None
                k += 1
            if k >= n:
                return None
        elif c == "(":
            depth += 1
        elif c == ")":
            if depth:
                depth -= 1
            elif text.startswith("))", k):
                return k + 2
            else:
                return None
        k += 1
    return None


# Skips heredoc bodies: the usual commit message, -m "$(cat <<'EOF' ... EOF)",
# holds apostrophes that are not quotes.
def close_paren(text, i):
    depth, quote, heredocs = 1, None, []
    while i < len(text):
        c = text[i]
        if c == "\\" and quote != "'":
            i += 2
            continue
        if quote:
            if c == quote:
                quote = None
        elif c in "'\"":
            quote = c
        elif text.startswith("((", i) and arith_end(text, i + 2):
            i = arith_end(text, i + 2)
            continue
        elif text.startswith("<<<", i):
            i += 3
            continue
        elif text.startswith("<<", i) and HEREDOC.match(text, i):
            m = HEREDOC.match(text, i)
            heredocs.append((m.group(3), m.group(1) == "-"))
            i = m.end()
            continue
        elif c == "\n" and heredocs:
            i += 1
            for delim, tabs in heredocs:
                i = heredoc_body(text, i, delim, tabs)[0]
            heredocs = []
            continue
        elif c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return i
        i += 1
    raise ValueError("open $(")


def split(text, quotes=True, heredoc=True):
    segs, subs, cur, heredocs = [], [], [], []
    quote, i, n = None, 0, len(text)

    def flush():
        s = "".join(cur).strip()
        if s:
            segs.append(s)
        cur.clear()

    def arith(start):
        end = arith_end(text, start)
        # << in arithmetic is a shift, not a heredoc; only $( and backticks inside run.
        subs.extend(split(text[start:end - 2], quotes=False, heredoc=False)[1])
        return end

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
        elif text.startswith("$((", i) and arith_end(text, i + 3):
            i = arith(i + 3)
            cur.append("_")
        elif text.startswith("$(", i):
            j = close_paren(text, i + 2)
            subs.append(text[i + 2:j])
            cur.append("_")
            i = j + 1
        elif c == "`":
            j = text.find("`", i + 1)
            if j < 0:
                raise ValueError("open backtick")
            subs.append(text[i + 1:j])
            cur.append("_")
            i = j + 1
        elif quote == '"':
            cur.append(c)
            quote = None if c == '"' else quote
            i += 1
        elif c in "'\"" and quotes:
            quote = c
            cur.append(c)
            i += 1
        elif text.startswith("((", i) and arith_end(text, i + 2):
            flush()
            i = arith(i + 2)
        elif text.startswith("<<<", i):
            cur.append("<<<")
            i += 3
        elif heredoc and text.startswith("<<", i) and HEREDOC.match(text, i):
            m = HEREDOC.match(text, i)
            heredocs.append((m.group(3), m.group(2) == "", m.group(1) == "-"))
            cur.append(" ")
            i = m.end()
        elif c == "\n" and heredocs:
            flush()
            i += 1
            for delim, expands, tabs in heredocs:
                i, body = heredoc_body(text, i, delim, tabs)
                # Quotes in a heredoc body are literal text; only $( and backticks run.
                if expands:
                    subs.extend(split("\n".join(body), quotes=False)[1])
            heredocs = []
        elif c in ";&|()\n":
            flush()
            i += 1
        else:
            cur.append(c)
            i += 1
    if quote:
        raise ValueError("open quote")
    flush()
    return segs, subs


def normalize(seg, depth):
    toks = shlex.split(seg)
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
        raise ValueError("nested deeper than 6")
    segs, subs = split(text.replace("\\\n", " "))
    out = []
    for s in segs:
        out += normalize(s, depth)
    for s in subs:
        out += segments(s, depth + 1)
    return [s for s in out if s.strip()]


# "?" marks what a guard cannot judge: shlex sees no $( or backtick inside quotes, and
# no command that a shell, eval or a wrapper such as watch, sudo or xargs runs.
WRITE_OPS = {">", ">>", ">|", "&>", "&>>", "<>", ">&"}
OPAQUE = SHELLS | WRAPPERS | {"eval"}
PUNCT = "();<>|&\n"


# Any assignment is "?": HOME= moves a ~ target, TMPDIR= changes a reader. So is a redirect
# before the command word, as normalize() then reads the program from the redirect target.
def redirects(text):
    lex = shlex.shlex(text, posix=True, punctuation_chars=PUNCT)
    lex.whitespace = " \t"
    lex.whitespace_split = True
    # Bash reads a # inside a word as text. A real comment then gives only a false ask.
    lex.commenters = ""
    toks = list(lex)
    out, named, target = [], False, False
    for k, t in enumerate(toks):
        nxt = toks[k + 1] if k + 1 < len(toks) else ""
        punct = t.strip(PUNCT) == ""
        redir = punct and ("<" in t or ">" in t)
        if redir and not named:
            out.append("?")
        if punct:
            named = named and redir
            target = redir
            if not redir:
                continue
        elif target or (t.isdigit() and nxt.strip(PUNCT) == "" and ("<" in nxt or ">" in nxt)):
            target = False
        else:
            named = True
        if "$(" in t or "`" in t or os.path.basename(t) in OPAQUE or ASSIGN.match(t):
            out.append("?")
        elif ">" in t and punct:
            if t == ">&" and re.fullmatch(r"[0-9]+-?|-", nxt):
                continue
            out.append(nxt if t in WRITE_OPS and nxt and nxt.strip(PUNCT) else "?")
    return out


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["--redirects"]:
            print("\n".join(redirects(sys.stdin.read())))
            sys.exit(0)
        print("\n".join(segments(sys.stdin.read())))
    except ValueError as e:
        print(e, file=sys.stderr)
        sys.exit(2)

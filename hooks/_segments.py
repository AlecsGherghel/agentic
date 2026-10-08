#!/usr/bin/env python3
"""Split a shell command into the individual commands it would actually run.

Guard hooks must match what executes, not text that merely appears. Without
this, writing documentation that mentions a dangerous command is blocked as if
it were that command — which happened on 2026-09-24 while writing the /commit
skill (its text contains both a commit invocation and a trailer example).

Handles: separators (&&, ||, ;, |, newline), wrapper prefixes (bash -c, env,
sudo, time, xargs), leading VAR=value assignments, and heredoc bodies, whose
contents are data and are skipped entirely.
"""
import re
import sys

SEPARATORS = re.compile(r"&&|\|\||;|\|")
HEREDOC = re.compile(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1")
WRAPPERS = (
    re.compile(r"^(?:time|nohup|sudo|command|xargs(?:\s+-\S+)*)\s+"),
    re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=\S*\s+"),
    re.compile(r"^(?:bash|sh|zsh|env)\s+(?:-\S+\s+)*"),
    re.compile(r"^[\'\"]"),
    re.compile(r"^\(\s*"),
)


def segments(command: str):
    out, terminator = [], None
    for line in command.split("\n"):
        if terminator is not None:                 # inside a heredoc body: data
            if line.strip() in (terminator, terminator + "'", terminator + '"'):
                terminator = None
            continue
        found = HEREDOC.search(line)
        if found:
            terminator = found.group(2)
            line = line[: found.start()]           # keep the command before <<
        for raw in SEPARATORS.split(line):
            piece, previous = raw.strip(), None
            while piece != previous:               # peel wrappers until stable
                previous = piece
                for pattern in WRAPPERS:
                    piece = pattern.sub("", piece, count=1)
            if piece:
                out.append(piece)
    return out


if __name__ == "__main__":
    print("\n".join(segments(sys.stdin.read())))

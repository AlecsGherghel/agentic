---
name: kb-tend
description: Tend this repo's knowledge base in .agentic/kb/ — merge the inbox into the topic files, remove duplicates, check each fact against the code, expire stale facts, remove secrets and PHI, then print a digest. Use when the session-start hook says the kb needs a tend, or when the user asks to tend, clean or update the kb.
allowed-tools: Bash(git rev-parse:*), Bash(git log:*), Bash(git show:*), Bash(date:*), Bash(ls:*), Bash(agentic stats:*), Bash(agentic corrections:*), Read, Write, Edit, Grep, Glob
---

# kb-tend

Keep the kb short, true and safe. The kb is in `<repo-root>/.agentic/kb/`.
The user owns it. This skill tidies it.

## 0. The hard rules

- Run in this session. Never start a headless or paid run, for example `claude -p`, `codex exec` or `bench/`.
- Write only the files in `.agentic/kb/`. Never edit `AGENTS.md`, `context.md` or a memory file.
- Never write a secret or PHI. Step 2 removes them before you write a file.
- Never delete a fact that conflicts with the user's words. Keep both facts and show the conflict in the digest.

## 1. Read

1. Run `git rev-parse --show-toplevel` to find the repo root.
2. If `.agentic/kb/` does not exist, tell the user to run `/init-context`. Then stop.
3. Read every topic file and `inbox.md`.
4. Read `.agentic/context.md`, `AGENTS.md` and `CLAUDE.md` when they exist.
5. Note the date in `.agentic/kb/.tended`. It is the last tend. Step 6 overwrites it.

The user's words are these:
- a fact with the source `user` or `session`
- a kb line that has no source, because the user wrote it by hand
- a rule in `.agentic/context.md`, `AGENTS.md` or `CLAUDE.md`

Each fact is one line, in the format that `/init-context` writes:

```
- <fact> (source: <session|file:line|commit>, verified: <YYYY-MM-DD>)
```

## 2. Remove secrets and PHI

Do this step before you write a file. Examine each inbox fact and each topic fact.
Replace each value of these types with `<removed: kind>`:
- a key or a token, for example `sk-...`, `ghp_...`, `xox...-`, `AKIA...` or a long random string
- a password, or a value after `password=`, `secret=` or `token=`
- an email address
- a patient identifier, for example a record number, an NHS number, an SSN or a name with a birth date

If a fact has no meaning after the removal, delete the fact.
Count each removal by its kind. Never show the removed value, also not in the digest.

## 3. Merge the inbox

1. Put each inbox fact in the topic file that fits it: `services`, `queries`, `runbooks`, `decisions` or `lessons`.
   If that topic file does not exist, create it with one header line, for example `# Services`.
2. If a topic file already holds the same fact, keep one line.
3. On that line, keep both sources and the newer `verified:` date.
4. If two facts disagree, apply section 5 (Handle a conflict).
5. After the merge, leave only the header line in `inbox.md`.

## 4. Check each fact against the code

Do this for each fact with a `file:line` or a commit source:
1. Read the file or run `git show` on the commit.
2. If the fact is still true, set `verified:` to today.
3. If the file moved, find it with Grep. Update the source.
4. If the code now says something different, the fact is wrong. Apply section 5 (Handle a conflict).

A fact is stale when its `verified:` date is older than 90 days and you cannot check it again.
Delete a stale fact, unless it is the user's words. Then keep it and put it in the digest.

## 5. Handle a conflict

- If the wrong fact is not the user's words, delete it. Keep the fact that the code supports.
- If the wrong fact is the user's words, keep it. Add the new fact below it. Put the two facts in the digest as a decision.

## 6. Record the tend

Write today's date as `YYYY-MM-DD` in `.agentic/kb/.tended`. Overwrite the file.
The session-start hook reads this date. It asks for a tend again after 7 days.

## 7. Session signals

1. Run `agentic stats --since <last tend>`. If there was no tend, leave out `--since`.
2. Copy the top 3 lines of "Improvement areas".
3. Run `agentic corrections --since <last tend>`. Keep the groups in 2 or more projects.
4. If a command fails or prints nothing, write "none" for that part.
5. Put both parts in the digest as the **Signals** line.

## 8. Digest

End with this digest. Keep it to one screen:

```markdown
## kb-tend digest — <YYYY-MM-DD>

**Learned:** <N> facts from the inbox. <one line for each important new fact>
**Changed:** <N> merged, <N> re-verified, <N> expired, <N> deleted as wrong
**Removed:** <N> keys, <N> tokens, <N> passwords, <N> emails, <N> patient identifiers, or "nothing"
**Signals:** <top improvement areas>. <correction groups in 2 or more projects>

**Decisions for you:**
1. <a conflict with your words, the two facts and the files>
2. <a stale fact that only you can confirm>
```

Give 1 to 3 decisions. If there is no conflict, ask about the oldest fact that you could not check.

## Notes
- `agentic lessons` reads `lessons.md` from each registered project. A short and exact lesson helps it find a match.
- A parent kb, for example `~/projects/<group>/.agentic/kb`, belongs to the group. Tend it only when the user asks.

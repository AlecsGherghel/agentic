#!/usr/bin/env bash
# Runs against a throwaway HOME: this installs and uninstalls for real, so it
# must never be able to reach the actual config dirs.
set -uo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SANDBOX="$(mktemp -d)"; trap 'rm -rf "$SANDBOX"' EXIT
fails=0
ck() { if eval "$2"; then echo "  pass  $1"; else echo "  FAIL  $1"; fails=$((fails+1)); fi; }

export HOME="$SANDBOX" AGENTIC_TOOLS="claude,codex"
unset AGENTIC_CLAUDE_DIRS AGENTIC_HOOKS
# Two config dirs: the default one and a discovered project one.
mkdir -p "$SANDBOX/.claude" "$SANDBOX/.claude-work"
echo '{"theme":"dark"}' > "$SANDBOX/.claude/settings.json"
echo '{"theme":"dark","permissions":{"allow":["Bash(ls:*)"]}}' > "$SANDBOX/.claude-work/settings.json"
mkdir -p "$SANDBOX/.claude-ignored"; echo '{}' > "$SANDBOX/.claude-ignored/settings.json"; touch "$SANDBOX/.claude-ignored/.agentic-ignore"

echo "== install"
bash "$REPO_ROOT/install.sh" >"$SANDBOX/install.log" 2>&1 || { echo "  FAIL install exited $?"; cat "$SANDBOX/install.log"; exit 1; }
ck "skills linked in .claude"            '[ -L "$SANDBOX/.claude/skills/create-pr" ]'
ck "skills linked in discovered dir"     '[ -L "$SANDBOX/.claude-work/skills/create-pr" ]'
ck "opted-out dir untouched"             '[ ! -e "$SANDBOX/.claude-ignored/skills" ]'
ck "conventions imported"                'grep -q "agentic" "$SANDBOX/.claude-work/CLAUDE.md"'
ck "guard hook registered"               'grep -q "guard-outbound.sh" "$SANDBOX/.claude-work/settings.json"'
ck "deps hook registered"                'grep -q "watch-deps.sh" "$SANDBOX/.claude-work/settings.json"'
ck "attribution hidden"                  'grep -q "attribution" "$SANDBOX/.claude/settings.json"'
ck "pre-existing settings preserved"     'grep -q "Bash(ls:\*)" "$SANDBOX/.claude-work/settings.json"'
ck "agents linked in .claude"            '[ -L "$SANDBOX/.claude/agents/reviewer.md" ]'
ck "agents linked in discovered dir"     '[ -L "$SANDBOX/.claude-work/agents/reviewer.md" ]'
ck "permission baseline applied"         'grep -q "gh pr create" "$SANDBOX/.claude/settings.json"'
ck "codex native skill linked"           '[ -L "$SANDBOX/.codex/skills/create-pr" ]'
ck "codex AGENTS.md linked"              '[ -L "$SANDBOX/.codex/AGENTS.md" ]'
ck "gemini skipped by default"           '[ ! -d "$SANDBOX/.gemini/commands" ]'

echo "== doctor (installed)"
bash "$REPO_ROOT/install.sh" --doctor > "$SANDBOX/doctor1.log" 2>&1
ck "doctor reports no MISS"              '! grep -q "MISS" "$SANDBOX/doctor1.log"'

echo "== uninstall"
bash "$REPO_ROOT/install.sh" --uninstall >"$SANDBOX/uninstall.log" 2>&1
ck "skill links removed"                 '[ ! -e "$SANDBOX/.claude/skills/create-pr" ]'
ck "hook entry removed"                  '! grep -q "guard-outbound.sh" "$SANDBOX/.claude-work/settings.json"'
ck "user settings survive uninstall"     'grep -q "Bash(ls:\*)" "$SANDBOX/.claude-work/settings.json"'
ck "agent links removed"                 '[ ! -e "$SANDBOX/.claude/agents/reviewer.md" ]'
ck "permission baseline removed"         '! grep -q "gh pr create" "$SANDBOX/.claude/settings.json"'
ck "codex skills removed"                '[ ! -e "$SANDBOX/.codex/skills/create-pr" ]'

echo "== reinstall"
bash "$REPO_ROOT/install.sh" >/dev/null 2>&1
ck "reinstall restores links"            '[ -L "$SANDBOX/.claude-work/skills/create-pr" ]'
ck "no duplicate hook entries"           '[ "$(grep -c "guard-outbound.sh" "$SANDBOX/.claude-work/settings.json")" = "1" ]'

echo "== guard-outbound behaviour"
# Fixtures as files: keeps JSON out of the eval used by ck().
python3 - "$SANDBOX" <<'PYEOF'
import json, sys, pathlib
d = pathlib.Path(sys.argv[1])
cases = {
    "comment": {"tool_name": "Bash", "tool_input": {"command": "gh pr comment 1 --body x"}},
    "push":    {"tool_name": "Bash", "tool_input": {"command": "git push origin main"}},
    "wrapped": {"tool_name": "Bash", "tool_input": {"command": 'bash -c "gh pr review 1 --approve"'}},
    "api":     {"tool_name": "Bash", "tool_input": {"command": "gh api repos/o/r/issues/1/comments -f body=hi"}},
    "slack":   {"tool_name": "mcp__claude_ai_Slack__slack_send_message", "tool_input": {"text": "hi"}},
    "prview":  {"tool_name": "Bash", "tool_input": {"command": "gh pr view 1 --json title"}},
    "status":  {"tool_name": "Bash", "tool_input": {"command": "git status --short"}},
    "apiread": {"tool_name": "Bash", "tool_input": {"command": "gh api repos/o/r/pulls/1"}},
    "calinvite": {"tool_name": "mcp__claude_ai_Google_Calendar__create_event", "tool_input": {}},
    "jiracomment": {"tool_name": "mcp__plugin_productivity_atlassian__addCommentToJiraIssue", "tool_input": {}},
    "slacklater": {"tool_name": "mcp__claude_ai_Slack__slack_schedule_message", "tool_input": {}},
    "zohoflag": {"tool_name": "mcp__claude_ai_Mail_ZOHO_Mcp__ZohoMail_flagMessages", "tool_input": {}},
    "zohoread": {"tool_name": "mcp__claude_ai_Mail_ZOHO_Mcp__ZohoMail_getMessageContent", "tool_input": {}},
    "jiraread": {"tool_name": "mcp__plugin_productivity_atlassian__getJiraIssue", "tool_input": {}},
    "slackread": {"tool_name": "mcp__claude_ai_Slack__slack_read_channel", "tool_input": {}},
    "chrome": {"tool_name": "mcp__claude-in-chrome__computer", "tool_input": {}},
}
for k, v in cases.items():
    (d / f"fix-{k}.json").write_text(json.dumps(v))
PYEOF
g() { bash "$REPO_ROOT/hooks/guard-outbound.sh" < "$SANDBOX/fix-$1.json"; }
ck "asks on gh pr comment"               '[ -n "$(g comment)" ]'
ck "asks on git push"                    '[ -n "$(g push)" ]'
ck "asks through bash -c"                '[ -n "$(g wrapped)" ]'
ck "asks on writing gh api call"         '[ -n "$(g api)" ]'
ck "asks on slack send"                  '[ -n "$(g slack)" ]'
ck "silent on gh pr view"                '[ -z "$(g prview)" ]'
ck "silent on git status"                '[ -z "$(g status)" ]'
ck "silent on reading gh api call"       '[ -z "$(g apiread)" ]'
ck "asks on calendar invite"             '[ -n "$(g calinvite)" ]'
ck "asks on jira comment"                '[ -n "$(g jiracomment)" ]'
ck "asks on scheduled slack message"     '[ -n "$(g slacklater)" ]'
ck "asks on camelCase write tool"        '[ -n "$(g zohoflag)" ]'
ck "silent on camelCase read tool"       '[ -z "$(g zohoread)" ]'
ck "silent on jira read"                 '[ -z "$(g jiraread)" ]'
ck "silent on slack read"                '[ -z "$(g slackread)" ]'
ck "silent on browser tools"             '[ -z "$(g chrome)" ]'

echo "== phase 1 hooks"
REPO="$SANDBOX/repo"
git init -q -b main "$REPO"
( cd "$REPO" && printf 'x\n' > a.txt && git add a.txt \
  && git -c user.email=t@t -c user.name=t commit -qm "init" ) >/dev/null 2>&1
mkdir -p "$REPO/.docs"

python3 - "$SANDBOX" "$REPO" <<'PYEOF'
import json, sys, pathlib
d, repo = pathlib.Path(sys.argv[1]), sys.argv[2]
def bash(cmd, sid="s1"):
    return {"session_id": sid, "cwd": repo, "hook_event_name": "PreToolUse",
            "tool_name": "Bash", "tool_input": {"command": cmd}}
def edit(path):
    return {"session_id": "s1", "cwd": repo, "hook_event_name": "PreToolUse",
            "tool_name": "Write", "tool_input": {"file_path": path}}
cases = {
    "reset":      bash("git reset --hard HEAD~1"),
    "clean":      bash("git clean -fd"),
    "branchD":    bash("git branch -D feature"),
    "trailer":    bash('git commit -m "fix: x\n\nCo-Authored-By: Someone <a@b.c>"'),
    "heretrailer": bash('git commit -m "$(cat <<\'EOF\'\nfix: x\n\nCo-Authored-By: Someone <a@b.c>\nEOF\n)"'),
    "forcemain":  bash("git push --force origin main"),
    "lease":      bash("git push --force-with-lease origin feature"),
    "gitstatus":  bash("git status --short"),
    "envfile":    edit(repo + "/.env"),
    "envexample": edit(repo + "/.env.example"),
    "lockfile":   edit(repo + "/package-lock.json"),
    "srcfile":    edit(repo + "/src/app.ts"),
    "sessionstart": {"session_id": "sess-test", "cwd": repo, "hook_event_name": "SessionStart"},
    "stop":       {"session_id": "sess-test", "cwd": repo, "hook_event_name": "Stop", "stop_hook_active": False},
}
for k, v in cases.items():
    (d / f"p1-{k}.json").write_text(json.dumps(v))
PYEOF

h() { bash "$REPO_ROOT/hooks/$1" < "$SANDBOX/p1-$2.json"; }
den() { h "$1" "$2" | grep -c '"permissionDecision":"deny"' || true; }

ck "guard-git denies reset --hard"        '[ "$(den guard-git.sh reset)" = "1" ]'
ck "guard-git denies clean -fd"           '[ "$(den guard-git.sh clean)" = "1" ]'
ck "guard-git denies branch -D"           '[ "$(den guard-git.sh branchD)" = "1" ]'
ck "guard-git denies co-author trailer"   '[ "$(den guard-git.sh trailer)" = "1" ]'
ck "guard-git denies trailer in heredoc"  '[ "$(den guard-git.sh heretrailer)" = "1" ]'
ck "guard-git denies force-push to main"  '[ "$(den guard-git.sh forcemain)" = "1" ]'
ck "guard-git allows force-with-lease"    '[ -z "$(h guard-git.sh lease)" ]'
ck "guard-git silent on git status"       '[ -z "$(h guard-git.sh gitstatus)" ]'
ck "protect-files denies .env"            '[ "$(den protect-files.sh envfile)" = "1" ]'
ck "protect-files allows .env.example"    '[ -z "$(h protect-files.sh envexample)" ]'
ck "protect-files denies lockfile"        '[ "$(den protect-files.sh lockfile)" = "1" ]'
ck "protect-files allows source file"     '[ -z "$(h protect-files.sh srcfile)" ]'

ck "session-context injects branch"       'h session-context.sh sessionstart | grep -q "on branch main"'
ck "session-context writes baseline"      '[ -f "$SANDBOX/.agentic/sessions/sess-test.json" ]'
ck "session-context indexes session"      'grep -q sess-test "$REPO/.docs/sessions/index.jsonl"'
ck "session-context excludes .docs"       'grep -q "^/.docs/" "$REPO/.git/info/exclude"'

printf 'changed\n' >> "$REPO/a.txt"
ck "on-stop nudges once"                  'h on-stop.sh stop | grep -q "\"decision\":\"block\""'
ck "on-stop stays quiet after nudging"    '[ -z "$(h on-stop.sh stop)" ]'

# a clean session must never be nudged
python3 -c "
import json,sys,pathlib
p=pathlib.Path('$SANDBOX/p1-stop2.json')
d=json.loads(pathlib.Path('$SANDBOX/p1-stop.json').read_text()); d['session_id']='sess-clean'
p.write_text(json.dumps(d))
s=pathlib.Path('$SANDBOX/p1-ss2.json'); e=json.loads(pathlib.Path('$SANDBOX/p1-sessionstart.json').read_text())
e['session_id']='sess-clean'; s.write_text(json.dumps(e))"
h session-context.sh ss2 >/dev/null
ck "on-stop quiet when nothing changed"   '[ -z "$(h on-stop.sh stop2)" ]'

echo "== staleness of recorded sources"
mkdir -p "$REPO/.agentic"
printf 'schema: 1\nsources:\n  a.txt: %s\nhooks:\n  disable: []\n' \
  "$(head -c 4096 "$REPO/a.txt" | shasum -a 256 | cut -c1-16)" > "$REPO/.agentic/harness.yml"
ck "fresh sources are not flagged"        '! h session-context.sh sessionstart | grep -q stale'
printf 'again\n' >> "$REPO/a.txt"
ck "changed source is flagged"            'h session-context.sh sessionstart | grep -q "stale.*a.txt"'

echo "== segmentation (prose must not look like commands)"
python3 - "$SANDBOX" "$REPO" <<'PYEOF'
import json, sys, pathlib
d, repo = pathlib.Path(sys.argv[1]), sys.argv[2]
def bash(cmd):
    return {"session_id": "s2", "cwd": repo, "hook_event_name": "PreToolUse",
            "tool_name": "Bash", "tool_input": {"command": cmd}}
doc = """cat > doc.md <<'EOS'
Never run git reset --hard here.
Do not add a Co-Authored-By: trailer to a commit message.
Posting with gh pr comment needs a confirmation.
EOS"""
cases = {
    "heredoc":   bash(doc),
    "echoing":   bash('echo "git push origin main"'),
    "multiline": bash('git add -A\ngit commit -m "x\n\nCo-Authored-By: A <a@b.c>"'),
    "realreset": bash("cd /tmp && git reset --hard HEAD~1"),
}
for k, v in cases.items():
    (d / f"seg-{k}.json").write_text(json.dumps(v))
PYEOF
sh_() { bash "$REPO_ROOT/hooks/$1" < "$SANDBOX/seg-$2.json"; }
ck "heredoc prose is not a command"       '[ -z "$(sh_ guard-git.sh heredoc)" ]'
ck "heredoc prose passes outbound guard"  '[ -z "$(sh_ guard-outbound.sh heredoc)" ]'
ck "echoed text is not a push"            '[ -z "$(sh_ guard-outbound.sh echoing)" ]'
ck "newline-separated trailer is caught"  'sh_ guard-git.sh multiline | grep -q deny'
ck "chained real reset is caught"         'sh_ guard-git.sh realreset | grep -q deny'

echo "== project registry (phase 2b)"
P2="$SANDBOX/proj2"; mkdir -p "$P2"; git init -q "$P2"
node "$REPO_ROOT/lib/projects.mjs" init "$P2" >/dev/null 2>&1
ck "project registered"                  'node "$REPO_ROOT/lib/projects.mjs" list | grep -q proj2'
ck "shim written"                         '[ -f "$P2/CLAUDE.local.md" ]'
ck "excludes written"                     'grep -q "^/.agentic/$" "$P2/.git/info/exclude"'
ck "harness.yml reported as todo"         'node "$REPO_ROOT/lib/projects.mjs" update --dry-run | grep -q "todo"'
printf 'mine\n' > "$P2/CLAUDE.local.md"
node "$REPO_ROOT/lib/projects.mjs" update >/dev/null 2>&1
ck "hand-edited shim is preserved"        'grep -q mine "$P2/CLAUDE.local.md"'
echo "x" > "$P2/keep.txt"; ( cd "$P2" && git add keep.txt && git -c user.email=t@t -c user.name=t commit -qm x ) >/dev/null 2>&1
node "$REPO_ROOT/lib/projects.mjs" remove "$P2" >/dev/null 2>&1
ck "unmanage keeps project files"         '[ -f "$P2/keep.txt" ] && [ -f "$P2/CLAUDE.local.md" ]'
ck "unmanage deregisters"                 '! node "$REPO_ROOT/lib/projects.mjs" list | grep -q proj2'
# A doubled home prefix ("~/Users/you/x") must be named, not reported as "not a git repo".
mkdir -p "$SANDBOX/realdir"; git init -q "$SANDBOX/realdir"
ck "doubled home path is explained"       '{ node "$REPO_ROOT/lib/projects.mjs" init "$SANDBOX$SANDBOX/realdir" 2>&1 || true; } | grep -q "did you mean"'
ck "missing path says so"                 '{ node "$REPO_ROOT/lib/projects.mjs" init "$SANDBOX/nope" 2>&1 || true; } | grep -q "no such directory"'
ck "non-repo path says so"                'mkdir -p "$SANDBOX/plain"; { node "$REPO_ROOT/lib/projects.mjs" init "$SANDBOX/plain" 2>&1 || true; } | grep -q "not a git repo"'

echo "== stop nudge is scoped to onboarded repos"
BARE="$SANDBOX/bare-repo"; git init -q -b main "$BARE"
( cd "$BARE" && printf 'x\n' > f.txt && git add f.txt && git -c user.email=t@t -c user.name=t commit -qm init ) >/dev/null 2>&1
python3 - "$SANDBOX" "$BARE" <<'PYEOF'
import json, pathlib, sys
d, repo = pathlib.Path(sys.argv[1]), sys.argv[2]
(d / "bare-start.json").write_text(json.dumps({"session_id": "bare-1", "cwd": repo, "hook_event_name": "SessionStart"}))
(d / "bare-stop.json").write_text(json.dumps({"session_id": "bare-1", "cwd": repo, "hook_event_name": "Stop", "stop_hook_active": False}))
PYEOF
bash "$REPO_ROOT/hooks/session-context.sh" < "$SANDBOX/bare-start.json" >/dev/null 2>&1
printf 'changed\n' >> "$BARE/f.txt"
ck "no nudge in a non-onboarded repo"     '[ -z "$(bash "$REPO_ROOT/hooks/on-stop.sh" < "$SANDBOX/bare-stop.json")" ]'
mkdir -p "$BARE/.docs"
ck "nudge once it is onboarded"           'bash "$REPO_ROOT/hooks/on-stop.sh" < "$SANDBOX/bare-stop.json" | grep -q block'

echo "== guard gaps and quieter hooks"
python3 - "$SANDBOX" "$REPO" <<'PYEOF'
import json, sys, pathlib
d, repo = pathlib.Path(sys.argv[1]), sys.argv[2]
def bash(cmd):
    return {"session_id": "s3", "cwd": repo, "hook_event_name": "PreToolUse",
            "tool_name": "Bash", "tool_input": {"command": cmd}}
cases = {
    "plusmain":    bash("git push origin +main"),
    "plusrefspec": bash("git push origin +HEAD:refs/heads/main"),
    "plusfeature": bash("git push origin +main:feature"),
    "checkoutdot": bash("git checkout ."),
    "stashclear":  bash("git stash clear"),
    "stashlist":   bash("git stash list"),
    "cwdsame":     {"session_id": "sess-test", "cwd": repo + "/.docs", "hook_event_name": "CwdChanged"},
}
for k, v in cases.items():
    (d / f"gap-{k}.json").write_text(json.dumps(v))
PYEOF
gp() { bash "$REPO_ROOT/hooks/$1" < "$SANDBOX/gap-$2.json"; }
ck "guard-git denies +main refspec"       'gp guard-git.sh plusmain | grep -q deny'
ck "guard-git denies +src:main refspec"   'gp guard-git.sh plusrefspec | grep -q deny'
ck "guard-git allows +main:feature"       '[ -z "$(gp guard-git.sh plusfeature)" ]'
ck "guard-git denies checkout . (dirty)"  'gp guard-git.sh checkoutdot | grep -q deny'
ck "guard-git denies stash clear"         'gp guard-git.sh stashclear | grep -q deny'
ck "guard-git silent on stash list"       '[ -z "$(gp guard-git.sh stashlist)" ]'
BEFORE="$(cat "$SANDBOX/.agentic/sessions/sess-test.json")"
ck "cwd change in same repo is silent"    '[ -z "$(gp session-context.sh cwdsame)" ]'
ck "cwd change keeps the baseline"        '[ "$BEFORE" = "$(cat "$SANDBOX/.agentic/sessions/sess-test.json")" ]'

FMT="$SANDBOX/fmt-repo"; git init -q "$FMT"; mkdir -p "$SANDBOX/fakebin"
printf '#!/bin/sh\ntouch "%s/ruff-ran"\n' "$SANDBOX" > "$SANDBOX/fakebin/ruff"; chmod +x "$SANDBOX/fakebin/ruff"
printf 'x = 1\n' > "$FMT/m.py"
printf '{"session_id":"f1","cwd":"%s","tool_name":"Write","tool_input":{"file_path":"%s/m.py"}}' "$FMT" "$FMT" > "$SANDBOX/fmt-py.json"
fm() { PATH="$SANDBOX/fakebin:$PATH" bash "$REPO_ROOT/hooks/format-on-edit.sh" < "$SANDBOX/fmt-py.json" >/dev/null; }
fm
ck "global ruff skipped without config"   '[ ! -e "$SANDBOX/ruff-ran" ]'
printf '[tool.ruff]\n' > "$FMT/pyproject.toml"; fm
ck "ruff runs when the repo configures it" '[ -e "$SANDBOX/ruff-ran" ]'

echo "== lean code (phase 5)"
DEPS="$SANDBOX/deps-repo"; git init -q -b main "$DEPS"
printf '{"dependencies":{"express":"4"}}\n' > "$DEPS/package.json"
printf 'flask==3\n' > "$DEPS/requirements.txt"
printf 'x\n' > "$DEPS/a.txt"
( cd "$DEPS" && git add -A && git -c user.email=t@t -c user.name=t commit -qm init ) >/dev/null 2>&1
printf '{"dependencies":{"express":"4","left-pad":"1"}}\n' > "$DEPS/package.json"
printf 'flask==3\nCacheTools>=5 # ttl cache\n' > "$DEPS/requirements.txt"
printf '{"name":"fresh","dependencies":{"lodash":"4"}}\n' > "$DEPS/new-pkg.json"; mkdir -p "$DEPS/sub"
printf '{"dependencies":{"lodash":"4"}}\n' > "$DEPS/sub/package.json"
python3 - "$SANDBOX" "$DEPS" <<'PYEOF'
import json, pathlib, sys
d, repo = pathlib.Path(sys.argv[1]), sys.argv[2]
def post(path, sid="deps-1"):
    return {"session_id": sid, "cwd": repo, "hook_event_name": "PostToolUse",
            "tool_name": "Write", "tool_input": {"file_path": f"{repo}/{path}"}}
for k, p in {"pkg": "package.json", "req": "requirements.txt", "txt": "a.txt", "untracked": "sub/package.json"}.items():
    (d / f"deps-{k}.json").write_text(json.dumps(post(p)))
PYEOF
wd() { bash "$REPO_ROOT/hooks/watch-deps.sh" < "$SANDBOX/deps-$1.json"; }
ck "new npm dependency is named"          'wd pkg | grep -q "left-pad"'
ck "existing dependency is not named"     '! wd pkg | grep -q express'
ck "same dependency is not asked twice"   '[ -z "$(wd pkg)" ]'
ck "new pip dependency is normalised"     'wd req | grep -q "cachetools"'
ck "non-manifest edit stays silent"       '[ -z "$(wd txt)" ]'
ck "manifest new to git stays silent"     '[ -z "$(wd untracked)" ]'
ck "deps hook never blocks"               '! { wd pkg; wd req; } | grep -q "\"decision\"\|permissionDecision"'

# Split so this file does not show up in its own repo's debt ledger.
M=short; M="${M}cut:"
printf '# %s in-memory cache, move to redis past one worker\n' "$M" > "$DEPS/cache.py"
printf '// %s no retry\n' "$M" > "$DEPS/fetch.js"
printf 'Mark deferrals with a `shortcut:` comment.\n' > "$DEPS/README.md"
DEBT="$(bash "$REPO_ROOT/bin/agentic" debt "$DEPS")"
ck "debt lists a marker with a trigger"   'printf "%s" "$DEBT" | grep -q "cache.py:1  in-memory cache, move to redis past one worker$"'
ck "debt tags a marker with no trigger"   'printf "%s" "$DEBT" | grep -q "fetch.js:1  no retry  \[no-trigger\]"'
ck "debt ignores prose about markers"     '! printf "%s" "$DEBT" | grep -q README'
ck "debt summarises the ledger"           'printf "%s" "$DEBT" | grep -q "^2 marker(s), 1 with no trigger.$"'
ck "debt on a clean tree says so"         'bash "$REPO_ROOT/bin/agentic" debt "$BARE" | grep -q "No shortcut markers."'

echo "== degraded mode (python3 unavailable)"
nop() { AGENTIC_NO_PYTHON=1 bash "$REPO_ROOT/hooks/$1" < "$SANDBOX/$2"; }
ck "outbound guard holds"                 '[ -n "$(nop guard-outbound.sh fix-comment.json)" ]'
ck "git guard holds"                      'nop guard-git.sh p1-reset.json | grep -q deny'
ck "reads stay silent"                    '[ -z "$(nop guard-git.sh p1-gitstatus.json)" ]'

echo
if [ "$fails" -eq 0 ]; then echo "smoke: all checks passed"; else echo "smoke: $fails check(s) failed"; fi
exit "$fails"

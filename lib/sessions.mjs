#!/usr/bin/env node
// Indexes what the user typed and what the agent touched, never tool output:
// tool results hold file contents and command output nobody searches for.
import { existsSync, readdirSync, readFileSync, rmSync, statSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { basename, dirname, join, sep } from 'node:path';

const DB = join(process.env.HOME, '.agentic', 'sessions.db');
const USAGE = 'usage: agentic sessions index [--rebuild] | agentic find <query> | agentic stats [--since <date>] [--project <substr>]';

const PY = String.raw`
import json, os, sqlite3, sys
mode, db = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(db), exist_ok=True)
con = sqlite3.connect(db, timeout=10)
SCHEMA = 3
con.execute("CREATE TABLE IF NOT EXISTS schema_version (version INTEGER)")
con.commit()
# The old index and its version stay until the refill commits, so an interrupted refill runs again next time.
if mode == "put":
    con.isolation_level = None
    con.execute("BEGIN IMMEDIATE")
version = con.execute("SELECT max(version) FROM schema_version").fetchone()[0]
stale = version != SCHEMA and (version is not None or bool(con.execute("SELECT 1 FROM sqlite_master WHERE name = 'sessions'").fetchone()))
rebuilt = []
if version is None and not stale and mode != "put":
    con.execute("INSERT INTO schema_version VALUES (?)", [SCHEMA])
    con.commit()
if mode == "mtimes" and stale:
    try: rebuilt = [d for (d,) in con.execute("SELECT DISTINCT dir FROM sessions") if d]
    except sqlite3.OperationalError: pass
    print("agentic: the session index format changed, so every transcript is indexed again", file=sys.stderr)
if mode == "put" and version != SCHEMA:
    for t in ["sessions", "fts", "metrics"]: con.execute("DROP TABLE IF EXISTS " + t)
    con.execute("DELETE FROM schema_version")
    con.execute("INSERT INTO schema_version VALUES (?)", [SCHEMA])
COLS = ["id", "dir", "path", "mtime", "cwd", "branch", "title", "first_ts", "last_ts", "tickets", "prs", "files", "prompts"]
TEXT = ["title", "cwd", "branch", "tickets", "prs", "files", "prompts"]
con.execute("CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, dir, path, mtime REAL, cwd, branch, title, first_ts, last_ts, tickets, prs, files, prompts)")
MCOLS = ["id", "cwd", "last_ts", "models", "out_tokens", "cache_read", "cache_create", "tools", "skills", "agents", "stops", "check_again"]
con.execute("CREATE TABLE IF NOT EXISTS metrics (id TEXT PRIMARY KEY, cwd, last_ts, models, out_tokens INTEGER, cache_read INTEGER, cache_create INTEGER, tools, skills, agents, stops, check_again INTEGER)")
fts = not os.environ.get("AGENTIC_NO_FTS5")
if fts:
    try: con.execute("CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(id UNINDEXED, " + ", ".join(TEXT) + ")")
    except sqlite3.OperationalError: fts = False
if not fts and mode != "mtimes":
    print("agentic: this SQLite has no FTS5, so search falls back to LIKE", file=sys.stderr)

if mode == "mtimes":
    print(json.dumps({"stale": stale, "rebuilt": rebuilt, "mtimes": {} if stale else dict(con.execute("SELECT path, mtime FROM sessions"))}))
elif mode == "put":
    for r in json.load(sys.stdin):
        con.execute("INSERT OR REPLACE INTO sessions VALUES (" + ",".join("?" * len(COLS)) + ")", [r[c] for c in COLS])
        if fts:
            con.execute("DELETE FROM fts WHERE id = ?", [r["id"]])
            con.execute("INSERT INTO fts VALUES (?, " + ",".join("?" * len(TEXT)) + ")", [r["id"]] + [r[c] for c in TEXT])
        m = r["metrics"]
        con.execute("INSERT OR REPLACE INTO metrics VALUES (" + ",".join("?" * len(MCOLS)) + ")",
            [r["id"], r["cwd"], r["last_ts"]] + [json.dumps(m[c]) if isinstance(m[c], dict) else m[c] for c in MCOLS[3:]])
    con.commit()
elif mode == "drop":
    for path in json.load(sys.stdin):
        if fts: con.execute("DELETE FROM fts WHERE id IN (SELECT id FROM sessions WHERE path = ?)", [path])
        con.execute("DELETE FROM metrics WHERE id IN (SELECT id FROM sessions WHERE path = ?)", [path])
        con.execute("DELETE FROM sessions WHERE path = ?", [path])
    con.commit()
elif mode == "metrics":
    rows = con.execute("SELECT * FROM metrics")
    names = [d[0] for d in rows.description]
    print(json.dumps([dict(zip(names, r)) for r in rows]))
elif mode == "find":
    words = sys.argv[3:]
    if fts:
        words = [w for w in words if any(c.isalnum() for c in w)]
        match = " ".join('"' + w.replace('"', '""') + '"*' for w in words)
        sql = "SELECT s.* FROM fts JOIN sessions s ON s.id = fts.id WHERE fts MATCH ?"
        args = [match]
    else:
        blob = "(" + " || ' ' || ".join("coalesce(" + c + ", '')" for c in TEXT) + ")"
        sql = "SELECT * FROM sessions WHERE " + " AND ".join(blob + " LIKE ? ESCAPE '\\'" for _ in words)
        args = ["%" + w.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%" for w in words]
    if not words: print("[]"); raise SystemExit
    rows = con.execute(sql + " ORDER BY last_ts DESC LIMIT 20", args)
    names = [d[0] for d in rows.description]
    print(json.dumps([dict(zip(names, r)) for r in rows]))
`;

function py(mode, args = [], input = '') {
  const r = spawnSync('python3', ['-I', '-c', PY, mode, DB, ...args], { input, encoding: 'utf8', maxBuffer: 1 << 28 });
  if (r.stderr) process.stderr.write(r.stderr);
  if (r.status !== 0) throw new Error(`python3 failed (${r.error?.message || `exit ${r.status}`})`);
  return r.stdout.trim() ? JSON.parse(r.stdout) : null;
}

// shortcut: also matches UTF-8 and SHA-256, add a stoplist if find results get noisy
const TICKET = /\b[A-Z][A-Z0-9]{1,9}-\d+\b/g;
const PR = /https?:\/\/[^\s"'<>()\]]+\/(?:pull|merge_requests)\/\d+/g;

const bump = (counts, key) => { counts[key] = (counts[key] || 0) + 1; };

function stopKinds(t) {
  const kinds = [[/budget|files changed/, 'size'], [/Lean rung/, 'lean-rung2'], [/Comments are/, 'comments'], [/SESSION\.md/, 'handoff']]
    .filter(([re]) => re.test(t)).map(([, k]) => k);
  return kinds.length ? kinds : ['other'];
}

const checkAgain = (t) => /\b(check|try)\b/i.test(t) && /\b(again|status(es)?)\b/i.test(t);

function* lines(path) {
  for (const line of readFileSync(path, 'utf8').split('\n')) {
    let o; try { o = JSON.parse(line); } catch { continue; }
    if (o && typeof o === 'object') yield o;
  }
}

// Subagent transcripts go through here too, so they add to the models and tools but never to prompts.
function count(o, m, seen) {
  if (o.type !== 'assistant') return;
  const model = o.message?.model;
  // One API message is written as one entry per content block, each repeating the usage.
  const key = o.message?.id || o.uuid;
  if (typeof model === 'string' && model !== '<synthetic>' && !(key && seen.has(key))) {
    seen.add(key);
    bump(m.models, model);
    const u = o.message.usage || {};
    m.out_tokens += u.output_tokens || 0;
    m.cache_read += u.cache_read_input_tokens || 0; m.cache_create += u.cache_creation_input_tokens || 0;
  }
  if (!Array.isArray(o.message?.content)) return;
  for (const b of o.message.content) {
    if (b?.type !== 'tool_use' || typeof b.name !== 'string') continue;
    bump(m.tools, b.name);
    if (b.name === 'Skill' && typeof b.input?.skill === 'string') bump(m.skills, b.input.skill);
    if (b.name === 'Agent' || b.name === 'Task') bump(m.agents, `${b.input?.subagent_type || 'general-purpose'}/${b.input?.model || 'default'}`);
  }
}

function parse(path) {
  const s = { cwd: '', branch: '', title: '', custom: '', first: '', last: '', prompts: [], files: new Set(), prs: new Set() };
  const m = { models: {}, out_tokens: 0, cache_read: 0, cache_create: 0, tools: {}, skills: {}, agents: {}, stops: {}, check_again: 0 };
  const seen = new Set();
  for (const o of lines(path)) {
    if (typeof o.timestamp === 'string') {
      if (!s.first || o.timestamp < s.first) s.first = o.timestamp;
      if (o.timestamp > s.last) s.last = o.timestamp;
    }
    if (!s.cwd && typeof o.cwd === 'string') s.cwd = o.cwd;
    if (typeof o.gitBranch === 'string' && o.gitBranch && o.gitBranch !== 'HEAD') s.branch = o.gitBranch;
    if (o.type === 'ai-title' && typeof o.aiTitle === 'string') s.title = o.aiTitle;
    if (o.type === 'custom-title' && typeof o.customTitle === 'string') s.custom = o.customTitle;
    if (o.type === 'pr-link' && typeof o.prUrl === 'string') s.prs.add(o.prUrl);
    const content = o.message?.content;
    if (o.type === 'user' && typeof content === 'string' && content.startsWith('Stop hook feedback')) for (const k of stopKinds(content)) bump(m.stops, k);
    else if (o.type === 'user' && !o.isMeta && !o.isCompactSummary) {
      const texts = typeof content === 'string' ? [content]
        : Array.isArray(content) ? content.filter(b => b?.type === 'text' && typeof b.text === 'string').map(b => b.text) : [];
      for (const t of texts) {
        if (t.startsWith('<')) continue;
        s.prompts.push(t);
        if (checkAgain(t)) m.check_again++;
        for (const u of t.match(PR) || []) s.prs.add(u);
      }
    }
    count(o, m, seen);
    if (o.type === 'assistant' && Array.isArray(content)) {
      for (const b of content) {
        if (b?.type === 'tool_use' && (b.name === 'Edit' || b.name === 'Write') && typeof b.input?.file_path === 'string') s.files.add(b.input.file_path);
        if (b?.type === 'text' && typeof b.text === 'string') for (const u of b.text.match(PR) || []) s.prs.add(u);
      }
    }
  }
  const subagents = join(path.slice(0, -'.jsonl'.length), 'subagents');
  if (existsSync(subagents)) {
    for (const f of readdirSync(subagents).filter(f => f.endsWith('.jsonl'))) {
      for (const o of lines(join(subagents, f))) count(o, m, seen);
    }
  }
  const prompts = s.prompts.join('\n');
  if (s.custom) s.title = s.custom;
  const tickets = new Set([s.title, s.branch, prompts].join('\n').match(TICKET) || []);
  return {
    id: basename(path, '.jsonl'), dir: dirname(dirname(dirname(path))), path, cwd: s.cwd, branch: s.branch,
    title: s.title, first_ts: s.first, last_ts: s.last, tickets: [...tickets].join(' '),
    prs: [...s.prs].join(' '), files: [...s.files].join('\n'), prompts, metrics: m,
  };
}

function transcripts(target) {
  if (target.endsWith('.jsonl')) return existsSync(target) ? [target] : [];
  const projects = join(target, 'projects');
  if (!existsSync(projects)) return [];
  return readdirSync(projects, { withFileTypes: true }).filter(d => d.isDirectory()).flatMap(d =>
    readdirSync(join(projects, d.name)).filter(f => f.endsWith('.jsonl')).map(f => join(projects, d.name, f)));
}

function index(targets) {
  const { stale, rebuilt, mtimes: known } = py('mtimes');
  // A format change empties the index, so a one-transcript run from on-stop must refill every config dir it held.
  if (rebuilt.length) targets = [...new Set([...rebuilt, ...targets.map(t => t.endsWith('.jsonl') ? dirname(dirname(dirname(t))) : t)])];
  const files = targets.flatMap(transcripts);
  const roots = targets.filter(t => !t.endsWith('.jsonl')).map(t => join(t, 'projects') + sep);
  const gone = Object.keys(known).filter(p => roots.some(r => p.startsWith(r)) && !existsSync(p));
  if (gone.length) py('drop', [], JSON.stringify(gone));
  const rows = [];
  for (const path of files) {
    let mtime; try { mtime = statSync(path).mtimeMs; } catch { continue; }
    if (known[path] === mtime) continue;
    rows.push({ ...parse(path), mtime });
  }
  if (rows.length || stale) py('put', [], JSON.stringify(rows));
  console.log(`indexed ${rows.length} of ${files.length} session(s)` + (gone.length ? `, dropped ${gone.length} deleted` : ''));
}

const sh = (s) => /^[\w@%+=:,./-]+$/.test(s) ? s : `'${s.replace(/'/g, `'\\''`)}'`;

function find(words) {
  if (!existsSync(DB)) { console.error('agentic find: no index yet. Run: agentic sessions index'); process.exitCode = 1; return; }
  const rows = py('find', words);
  if (!rows.length) { console.log('No sessions match.'); return; }
  for (const r of rows) {
    const label = r.title || (r.prompts || '').split('\n')[0].slice(0, 80) || '(untitled)';
    console.log(`${(r.last_ts || '').slice(0, 10)}  ${basename(r.cwd || '') || '?'}  ${label}`);
    const cd = r.cwd ? `cd ${sh(r.cwd)} && ` : '';
    // ~/.claude must stay unset: with CLAUDE_CONFIG_DIR set, Claude reads the account from $dir/.claude.json, not ~/.claude.json.
    const env = r.dir === join(process.env.HOME, '.claude') ? '' : `CLAUDE_CONFIG_DIR=${sh(r.dir)} `;
    console.log(`  ${cd}${env}claude --resume ${r.id}`);
  }
}

const add = (into, from) => { for (const [k, n] of Object.entries(from)) into[k] = (into[k] || 0) + n; };
const sum = (o) => Object.values(o).reduce((a, n) => a + n, 0);
const opus = (models) => sum(Object.fromEntries(Object.entries(models).filter(([k]) => k.includes('opus'))));
const pct = (n, d) => d ? `${Math.round(100 * n / d)}%` : '-';

function table(head, rows) {
  const w = head.map((h, i) => Math.max(h.length, ...rows.map(r => String(r[i]).length)));
  for (const r of [head, ...rows]) console.log(r.map((c, i) => i ? String(c).padStart(w[i]) : String(c).padEnd(w[i])).join('  ').trimEnd());
}

const top = (counts, n = 8) => Object.entries(counts).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, n);

function stats(args) {
  const opt = {};
  for (let i = 0; i < args.length; i += 2) {
    if (!['--since', '--project'].includes(args[i]) || args[i + 1] === undefined) { console.error(USAGE); process.exitCode = 1; return; }
    opt[args[i].slice(2)] = args[i + 1];
  }
  if (opt.since && !/^\d{4}-\d{2}-\d{2}/.test(opt.since)) { console.error('agentic stats: --since takes a date like 2026-11-01'); process.exitCode = 1; return; }
  if (!existsSync(DB)) { console.error('agentic stats: no index yet. Run: agentic sessions index'); process.exitCode = 1; return; }
  const rows = (py('metrics') || []).filter(r => (!opt.since || (r.last_ts || '') >= opt.since) && (!opt.project || (r.cwd || '').includes(opt.project)));
  if (!rows.length) { console.log('No sessions match.'); return; }
  const empty = () => ({ sessions: 0, models: {}, out_tokens: 0, cache_read: 0, cache_create: 0, tools: {}, skills: {}, agents: {}, stops: {}, check_again: 0 });
  const total = empty();
  const byProject = {};
  for (const r of rows) {
    for (const k of ['models', 'tools', 'skills', 'agents', 'stops']) r[k] = JSON.parse(r[k] || '{}');
    const name = basename((r.cwd || '').replace(/\/\.claude\/worktrees\/[^/]+\/?$/, '')) || '?';
    byProject[name] ??= empty();
    for (const t of [total, byProject[name]]) {
      t.sessions++; t.out_tokens += r.out_tokens; t.cache_read += r.cache_read; t.cache_create += r.cache_create; t.check_again += r.check_again;
      for (const k of ['models', 'tools', 'skills', 'agents', 'stops']) add(t[k], r[k]);
    }
  }
  const line = (name, t) => [name, t.sessions, sum(t.models), pct(opus(t.models), sum(t.models)), t.out_tokens, t.cache_read, t.cache_create,
    sum(t.tools), sum(t.skills), sum(t.agents), sum(t.stops), t.check_again];
  console.log(`Sessions ${opt.since ? `since ${opt.since}` : 'all time'}${opt.project ? `, project ~ ${opt.project}` : ''}.\n`);
  table(['project', 'sessions', 'messages', 'opus', 'out tokens', 'cache read', 'cache write', 'tools', 'skills', 'subagents', 'stop hooks', 'check again'],
    [...Object.entries(byProject).sort((a, b) => b[1].sessions - a[1].sessions || a[0].localeCompare(b[0])).map(([n, t]) => line(n, t)), line('TOTAL', total)]);
  for (const [title, k] of [['Models', 'models'], ['Tools', 'tools'], ['Skills', 'skills'], ['Subagents (type/model)', 'agents'], ['Stop hook messages', 'stops']]) {
    if (!sum(total[k])) continue;
    console.log(`\n${title}`);
    table(['name', 'count'], top(total[k]));
  }
  const rate = (n) => Math.round(100 * n / total.sessions);
  const signals = [
    ['"check again" prompts', total.check_again],
    ...Object.entries(total.stops).map(([k, n]) => [`Stop hook: ${k}`, n]),
    ...Object.entries(total.agents).filter(([k]) => k.endsWith('/opus')).map(([k, n]) => [`Subagent on Opus: ${k}`, n]),
  ].filter(([, n]) => n > 0).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, 5);
  console.log('\nImprovement areas (per 100 sessions)');
  if (!signals.length) console.log('  none');
  for (const [label, n] of signals) console.log(`  ${rate(n)}  ${label}`);
}

const [cmd, ...rest] = process.argv.slice(2);
try {
  if (cmd === 'index' && rest[0] === '--rebuild' && rest.length > 1) { rmSync(DB, { force: true }); index(rest.slice(1)); }
  else if (cmd === 'index' && rest.length) index(rest);
  else if (cmd === 'stats') stats(rest);
  else if (cmd === 'find' && rest.length) find(rest);
  else { console.error(USAGE); process.exitCode = 1; }
} catch (e) { console.error(`agentic sessions: ${e.message}`); process.exitCode = 2; }

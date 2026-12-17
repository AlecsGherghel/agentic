#!/usr/bin/env node
// Indexes what the user typed and what the agent touched, never tool output:
// tool results hold file contents and command output nobody searches for.
import { existsSync, readdirSync, readFileSync, realpathSync, rmSync, statSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { basename, dirname, join } from 'node:path';
import { group } from './lessons.mjs';

const DB = join(process.env.HOME, '.agentic', 'sessions.db');
const RUNS = join(process.env.HOME, '.agentic', 'skill-runs.jsonl');
const USAGE = 'usage: agentic sessions index [--rebuild] | agentic find [--kb] <query> | agentic stats [--since <date>] [--project <substr>] | agentic corrections [--since <date>] [--project <substr>] | agentic history <key|PR URL|task>';

const PY = String.raw`
import json, os, sqlite3, sys
mode, db = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(db), exist_ok=True)
con = sqlite3.connect(db, timeout=10)
SCHEMA = 7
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
    for t in ["sessions", "fts", "metrics", "corrections", "links", "kb", "kb_files", "kb_fts"]: con.execute("DROP TABLE IF EXISTS " + t)
    con.execute("DELETE FROM schema_version")
    con.execute("INSERT INTO schema_version VALUES (?)", [SCHEMA])
COLS = ["id", "dir", "path", "mtime", "cwd", "branch", "title", "first_ts", "last_ts", "tickets", "prs", "files", "prompts"]
TEXT = ["title", "cwd", "branch", "tickets", "prs", "files", "prompts"]
con.execute("CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, dir, path, mtime REAL, cwd, branch, title, first_ts, last_ts, tickets, prs, files, prompts)")
MCOLS = ["id", "cwd", "last_ts", "models", "out_tokens", "cache_read", "cache_create", "tools", "skills", "agents", "stops", "check_again", "cost_usd", "faults", "typed"]
con.execute("CREATE TABLE IF NOT EXISTS metrics (id TEXT PRIMARY KEY, cwd, last_ts, models, out_tokens INTEGER, cache_read INTEGER, cache_create INTEGER, tools, skills, agents, stops, check_again INTEGER, cost_usd REAL, faults, typed)")
con.execute("CREATE TABLE IF NOT EXISTS corrections (id TEXT, project, ts, text)")
con.execute("CREATE TABLE IF NOT EXISTS links (id TEXT, kind, value)")
con.execute("CREATE INDEX IF NOT EXISTS links_value ON links (value)")
fts = not os.environ.get("AGENTIC_NO_FTS5")
if fts:
    try: con.execute("CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(id UNINDEXED, " + ", ".join(TEXT) + ")")
    except sqlite3.OperationalError: fts = False
con.execute("CREATE TABLE IF NOT EXISTS kb (root, topic, line INTEGER, fact, source, verified)")
con.execute("CREATE TABLE IF NOT EXISTS kb_files (root, file, mtime REAL)")
if fts:
    try: con.execute("CREATE VIRTUAL TABLE IF NOT EXISTS kb_fts USING fts5(root, topic, fact, source)")
    except sqlite3.OperationalError: pass
if not fts and mode in ("put", "find", "kbfind"):
    print("agentic: this SQLite has no FTS5, so search falls back to LIKE", file=sys.stderr)

if mode == "mtimes":
    print(json.dumps({"stale": stale, "rebuilt": rebuilt, "mtimes": {} if stale else dict(con.execute("SELECT id, mtime FROM sessions")), "dirs": {} if stale else dict(con.execute("SELECT id, dir FROM sessions"))}))
elif mode == "put":
    for r in json.load(sys.stdin):
        con.execute("INSERT OR REPLACE INTO sessions VALUES (" + ",".join("?" * len(COLS)) + ")", [r[c] for c in COLS])
        if fts:
            con.execute("DELETE FROM fts WHERE id = ?", [r["id"]])
            con.execute("INSERT INTO fts VALUES (?, " + ",".join("?" * len(TEXT)) + ")", [r["id"]] + [r[c] for c in TEXT])
        m = r["metrics"]
        con.execute("INSERT OR REPLACE INTO metrics VALUES (" + ",".join("?" * len(MCOLS)) + ")",
            [r["id"], r["cwd"], r["last_ts"]] + [json.dumps(m[c]) if isinstance(m[c], dict) else m[c] for c in MCOLS[3:]])
        con.execute("DELETE FROM corrections WHERE id = ?", [r["id"]])
        for c in r["corrections"]:
            con.execute("INSERT INTO corrections VALUES (?, ?, ?, ?)", [r["id"], r["project"], c["ts"], c["text"]])
        con.execute("DELETE FROM links WHERE id = ?", [r["id"]])
        for kind, value in r["links"]:
            con.execute("INSERT INTO links VALUES (?, ?, ?)", [r["id"], kind, value])
    con.commit()
elif mode == "kbmtimes":
    known = {}
    for root, file, mtime in con.execute("SELECT root, file, mtime FROM kb_files"): known.setdefault(root, {})[file] = mtime
    print(json.dumps(known))
elif mode == "kbput":
    job = json.load(sys.stdin)
    put = [r["root"] for r in job["put"]]
    for (root,) in con.execute("SELECT DISTINCT root FROM kb_files").fetchall():
        if root in put or root not in job["keep"]:
            if fts: con.execute("DELETE FROM kb_fts WHERE rowid IN (SELECT rowid FROM kb WHERE root = ?)", [root])
            con.execute("DELETE FROM kb WHERE root = ?", [root])
            con.execute("DELETE FROM kb_files WHERE root = ?", [root])
    for r in job["put"]:
        for file, mtime in r["mtimes"].items(): con.execute("INSERT INTO kb_files VALUES (?, ?, ?)", [r["root"], file, mtime])
        for row in r["rows"]:
            cur = con.execute("INSERT INTO kb VALUES (?, ?, ?, ?, ?, ?)", [r["root"], row["topic"], row["line"], row["fact"], row["source"], row["verified"]])
            if fts: con.execute("INSERT INTO kb_fts(rowid, root, topic, fact, source) VALUES (?, ?, ?, ?, ?)", [cur.lastrowid, r["root"], row["topic"], row["fact"], row["source"]])
    con.commit()
elif mode == "kbfind":
    words = sys.argv[3:]
    cols = ["root", "topic", "line", "fact", "source", "verified"]
    if fts:
        words = [w for w in words if any(c.isalnum() for c in w)]
        match = " ".join('"' + w.replace('"', '""') + '"*' for w in words)
        sql = "SELECT kb.root, kb.topic, kb.line, kb.fact, kb.source, kb.verified FROM kb_fts JOIN kb ON kb.rowid = kb_fts.rowid WHERE kb_fts MATCH ?"
        args = [match]
    else:
        blob = "(coalesce(root, '') || ' ' || coalesce(topic, '') || ' ' || coalesce(fact, '') || ' ' || coalesce(source, ''))"
        sql = "SELECT root, topic, line, fact, source, verified FROM kb WHERE " + " AND ".join(blob + " LIKE ? ESCAPE '\\'" for _ in words)
        args = ["%" + w.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%" for w in words]
    if not words: print("[]"); raise SystemExit
    print(json.dumps([dict(zip(cols, r)) for r in con.execute(sql + " ORDER BY " + ("kb." if fts else "") + "verified DESC, " + ", ".join(("kb." if fts else "") + c for c in ["root", "topic", "line"]) + " LIMIT 30", args)]))
elif mode == "drop":
    for id in json.load(sys.stdin):
        if fts: con.execute("DELETE FROM fts WHERE id = ?", [id])
        for t in ["metrics", "corrections", "links", "sessions"]: con.execute("DELETE FROM " + t + " WHERE id = ?", [id])
    con.commit()
elif mode == "metrics":
    rows = con.execute("SELECT m.*, s.first_ts FROM metrics m LEFT JOIN sessions s ON s.id = m.id")
    names = [d[0] for d in rows.description]
    print(json.dumps([dict(zip(names, r)) for r in rows]))
elif mode == "corrections":
    print(json.dumps([{"id": i, "project": p, "ts": t, "text": x} for i, p, t, x in con.execute("SELECT id, project, ts, text FROM corrections")]))
elif mode == "rows":
    # A schema before this one has no cost column; the next index fills it again.
    if stale: print("[]"); raise SystemExit
    tasks = {}
    for i, v in con.execute("SELECT id, value FROM links WHERE kind = 'task'"): tasks.setdefault(i, []).append(v)
    rows = con.execute("SELECT s.id, s.cwd, s.branch, s.first_ts, s.last_ts, m.cost_usd, m.faults FROM sessions s LEFT JOIN metrics m ON m.id = s.id")
    print(json.dumps([{"id": i, "cwd": c, "branch": b, "first_ts": f, "last_ts": t, "cost_usd": u, "faults": x, "tasks": tasks.get(i, [])} for i, c, b, f, t, u, x in rows]))
elif mode == "history":
    rows = con.execute("SELECT s.id, s.dir, s.cwd, s.title, s.first_ts, s.last_ts, s.prompts, s.prs, coalesce(m.out_tokens, 0), coalesce(m.cache_read, 0), coalesce(m.cache_create, 0), m.cost_usd FROM sessions s LEFT JOIN metrics m ON m.id = s.id WHERE s.id IN (SELECT id FROM links WHERE value IN (?, ?)) ORDER BY s.first_ts", [sys.argv[3], sys.argv[4]])
    names = ["id", "dir", "cwd", "title", "first_ts", "last_ts", "prompts", "prs", "out_tokens", "cache_read", "cache_create", "cost_usd"]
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

const CORRECTION = /\b(why did you|why are you|where did you get|i (told|asked) you|i said|not what i (asked|meant|wanted|said)|you (forgot|missed|ignored|skipped|deleted|removed|broke|didn['’]?t|did not|were supposed)|(that|this)['’]?s (wrong|not (right|what))|you['’]?re wrong|stop (doing|adding|writing|using|making))\b/i;
const project = (cwd) => basename(repoRoot(cwd)) || '?';

// Only the name of a harness hook is kept: the command of another hook can hold any text.
const hookOf = (command) => {
  const name = String(command || '').match(/\/hooks\/([\w-]+)\.sh\b/)?.[1];
  return name && existsSync(join(import.meta.dirname, '..', 'hooks', `${name}.sh`)) ? name : 'other';
};
const TYPED = /^(?=<command-(?:name|message)>)[^]*?<command-name>\/([\w:-]+)<\/command-name>/;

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
    if (b.id) { if (seen.has(b.id)) continue; seen.add(b.id); }
    bump(m.tools, b.name);
    if (b.name === 'Skill' && typeof b.input?.skill === 'string') bump(m.skills, b.input.skill);
    if (b.name === 'Agent' || b.name === 'Task') bump(m.agents, `${b.input?.subagent_type || 'general-purpose'}/${b.input?.model || 'default'}`);
  }
}

function parse(paths) {
  const s = { cwd: '', branch: '', title: '', custom: '', first: '', last: '', prompts: [], files: new Set(), prs: new Set(), corrections: [] };
  const m = { models: {}, out_tokens: 0, cache_read: 0, cache_create: 0, tools: {}, skills: {}, agents: {}, stops: {}, check_again: 0, cost_usd: null, faults: {}, typed: {} };
  const seen = new Set();
  for (const path of paths) scan(path, s, m, seen);
  const prompts = s.prompts.join('\n');
  if (s.custom) s.title = s.custom;
  const tickets = new Set([s.title, s.branch, prompts].join('\n').match(TICKET) || []);
  const path = paths[0];
  return {
    id: basename(path, '.jsonl'), dir: dirname(dirname(dirname(path))), path, cwd: s.cwd, branch: s.branch,
    title: s.title, first_ts: s.first, last_ts: s.last, tickets: [...tickets].join(' '),
    prs: [...s.prs].join(' '), files: [...s.files].join('\n'), prompts, metrics: m,
    project: project(s.cwd), corrections: s.corrections,
    links: [...tickets].map(v => ['ticket', v]).concat([...s.prs].map(v => ['pr', v])),
  };
}

const repoRoot = (cwd) => (cwd || '').replace(/\/\.claude\/worktrees\/[^/]+\/?$/, '');

function taskLog(root, cache) {
  if (cache.has(root)) return cache.get(root);
  const bySession = new Map();
  const docs = join(root, '.docs');
  if (root && existsSync(docs)) {
    for (const d of readdirSync(docs, { withFileTypes: true }).filter(d => d.isDirectory())) {
      const file = join(docs, d.name, 'TASK.md');
      if (!existsSync(file)) continue;
      for (const [, id] of readFileSync(file, 'utf8').matchAll(/\(session ([\w-]+)\)\s*$/gm)) bySession.set(id, new Set([...(bySession.get(id) || []), d.name]));
    }
  }
  cache.set(root, bySession);
  return bySession;
}

// Copies of one session in several config dirs share one seen set, so a prefix copy adds nothing.
function scan(path, s, m, seen) {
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
    // The cost is a running total that Claude Code computes at list price, so the highest entry holds.
    if (o.type === 'cost-state' && typeof o.totalCostUSD === 'number') m.cost_usd = Math.max(m.cost_usd ?? 0, o.totalCostUSD);
    if (o.type === 'attachment' && o.attachment?.type === 'hook_non_blocking_error' && !(o.uuid && seen.has(o.uuid))) {
      if (o.uuid) seen.add(o.uuid);
      bump(m.faults, `${hookOf(o.attachment.command)}:${Number.isInteger(o.attachment.exitCode) ? o.attachment.exitCode : '?'}`);
    }
    if (o.type === 'user' && o.uuid) {
      if (seen.has(o.uuid)) continue;
      seen.add(o.uuid);
    }
    const content = o.message?.content;
    if (o.type === 'user' && typeof content === 'string' && content.startsWith('Stop hook feedback')) for (const k of stopKinds(content)) bump(m.stops, k);
    else if (o.type === 'user' && !o.isMeta && !o.isCompactSummary) {
      const texts = typeof content === 'string' ? [content]
        : Array.isArray(content) ? content.filter(b => b?.type === 'text' && typeof b.text === 'string').map(b => b.text) : [];
      for (const t of texts) {
        const typed = t.match(TYPED);
        if (typed) bump(m.typed, typed[1]);
        if (t.startsWith('<') || t.startsWith('Stop hook feedback')) continue;
        s.prompts.push(t);
        if (t.length <= 300 && CORRECTION.test(t)) s.corrections.push({ ts: o.timestamp || '', text: t });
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
}

function transcripts(target) {
  if (target.endsWith('.jsonl')) return existsSync(target) ? [target] : [];
  const projects = join(target, 'projects');
  if (!existsSync(projects)) return [];
  return readdirSync(projects, { withFileTypes: true }).filter(d => d.isDirectory()).flatMap(d =>
    readdirSync(join(projects, d.name)).filter(f => f.endsWith('.jsonl')).map(f => join(projects, d.name, f)));
}

const real = (p) => { try { return realpathSync(p); } catch { return p; } };
const kbFiles = (root) => { try { return readdirSync(join(root, '.agentic', 'kb')).filter(f => f.endsWith('.md')).sort(); } catch { return []; } };

// Same rule as hooks/session-context.sh: the nearest parent kb below $HOME counts, ~/.agentic never does.
function kbRoots() {
  let projects = [];
  try { projects = JSON.parse(readFileSync(join(process.env.HOME, '.agentic', 'projects.json'), 'utf8')).projects || []; } catch {}
  const home = real(process.env.HOME);
  const roots = new Set();
  for (const p of projects) {
    if (typeof p?.root !== 'string') continue;
    const root = real(p.root);
    if (kbFiles(root).length) roots.add(root);
    for (let d = dirname(root); d.startsWith(home + '/'); d = dirname(d)) {
      if (kbFiles(d).length) { roots.add(d); break; }
    }
  }
  return [...roots].sort();
}

const FACT = /\s*\(source:\s*(.*?),\s*verified:\s*(\d{4}-\d{2}-\d{2})\)\s*$/;

function kbRows(root, file) {
  const rows = [];
  readFileSync(join(root, '.agentic', 'kb', file), 'utf8').split('\n').forEach((text, i) => {
    if (/^(#|\s*$)/.test(text)) return;
    const m = text.match(FACT);
    rows.push({ topic: file.slice(0, -3), line: i + 1, fact: (m ? text.slice(0, m.index) : text).replace(/^\s*-\s*/, '').trim(), source: m?.[1] || '', verified: m?.[2] || '' });
  });
  return rows;
}

function indexKb() {
  const known = py('kbmtimes');
  const put = [];
  const roots = kbRoots();
  for (const root of roots) {
    const mtimes = Object.fromEntries(kbFiles(root).map(f => [f, statSync(join(root, '.agentic', 'kb', f)).mtimeMs]));
    if (JSON.stringify(mtimes) === JSON.stringify(known[root] || {})) continue;
    put.push({ root, mtimes, rows: Object.keys(mtimes).flatMap(f => kbRows(root, f)) });
  }
  const dropped = Object.keys(known).filter(r => !roots.includes(r)).length;
  if (put.length || dropped) py('kbput', [], JSON.stringify({ put, keep: roots }));
  if (roots.length || dropped) console.log(`indexed ${put.length} of ${roots.length} kb(s)` + (dropped ? `, dropped ${dropped} gone` : ''));
}

function index(targets) {
  const full = !targets.some(t => t.endsWith('.jsonl'));
  const { stale, rebuilt, mtimes: known, dirs } = py('mtimes');
  // A format change empties the index, so a one-transcript run from on-stop must refill every config dir it held.
  if (rebuilt.length) targets = [...new Set([...rebuilt, ...targets.map(t => t.endsWith('.jsonl') ? dirname(dirname(dirname(t))) : t)])];
  // A one-transcript run must also read the copies in other config dirs, or it overwrites a merged row with one copy.
  const configDirs = () => spawnSync('bash', ['-c', '. "$1/claude-dirs.sh"; claude_dirs', '_', import.meta.dirname], { encoding: 'utf8' }).stdout.split('\n').filter(Boolean);
  const copies = (t) => [...new Set([...Object.values(dirs), ...configDirs()])].map(d => join(d, 'projects', basename(dirname(t)), basename(t))).filter(existsSync);
  targets = [...new Set(targets.flatMap(t => t.endsWith('.jsonl') ? [t, ...copies(t)] : [t]))];
  const byId = new Map();
  for (const path of targets.flatMap(transcripts).sort()) {
    const id = basename(path, '.jsonl');
    byId.set(id, [...(byId.get(id) || []), path]);
  }
  const roots = targets.filter(t => !t.endsWith('.jsonl'));
  const gone = Object.keys(known).filter(id => roots.includes(dirs[id]) && !byId.has(id));
  if (gone.length) py('drop', [], JSON.stringify(gone));
  const rows = [];
  const tasks = new Map();
  for (const [id, paths] of byId) {
    const times = paths.flatMap(p => { try { return [statSync(p).mtimeMs]; } catch { return []; } });
    if (!times.length) continue;
    const mtime = Math.max(...times);
    if (known[id] === mtime) continue;
    const row = { ...parse(paths), mtime };
    const found = new Set([row.cwd, repoRoot(row.cwd)].flatMap(r => [...taskLog(r, tasks).get(id) || []]));
    for (const t of found) row.links.push(['task', t]);
    rows.push(row);
  }
  if (rows.length || stale) py('put', [], JSON.stringify(rows));
  console.log(`indexed ${rows.length} of ${byId.size} session(s)` + (gone.length ? `, dropped ${gone.length} deleted` : ''));
  if (full) indexKb();
}

const sh = (s) => /^[\w@%+=:,./-]+$/.test(s) ? s : `'${s.replace(/'/g, `'\\''`)}'`;

function find(words) {
  if (!existsSync(DB)) { console.error('agentic find: no index yet. Run: agentic sessions index'); process.exitCode = 1; return; }
  const rows = py('find', words);
  if (!rows.length) { console.log('No sessions match.'); return; }
  for (const r of rows) {
    const label = r.title || (r.prompts || '').split('\n')[0].slice(0, 80) || '(untitled)';
    console.log(`${(r.last_ts || '').slice(0, 10)}  ${basename(r.cwd || '') || '?'}  ${label}`);
    console.log(`  ${resume(r)}`);
  }
}

function findKb(words) {
  if (!existsSync(DB)) { console.error('agentic find: no index yet. Run: agentic sessions index'); process.exitCode = 1; return; }
  const rows = py('kbfind', words);
  if (!rows.length) { console.log('No kb facts match.'); return; }
  for (const r of rows) {
    console.log(`${basename(r.root)}  ${r.topic}${r.topic === 'inbox' ? ' (unreviewed)' : ''}  ${r.fact}`);
    console.log(`  source: ${r.source || '-'}  verified: ${r.verified || '-'}  ${join(r.root, '.agentic', 'kb', `${r.topic}.md`)}:${r.line}`);
  }
}

function resume(r) {
  const cd = r.cwd ? `cd ${sh(r.cwd)} && ` : '';
  // ~/.claude must stay unset: with CLAUDE_CONFIG_DIR set, Claude reads the account from $dir/.claude.json, not ~/.claude.json.
  const env = r.dir === join(process.env.HOME, '.claude') ? '' : `CLAUDE_CONFIG_DIR=${sh(r.dir)} `;
  return `${cd}${env}claude --resume ${r.id}`;
}

function history(args) {
  if (args.length !== 1) { console.error(USAGE); process.exitCode = 1; return; }
  if (!existsSync(DB)) { console.error('agentic history: no index yet. Run: agentic sessions index'); process.exitCode = 1; return; }
  const key = args[0].replace(/^(https?:\/\/\S*?\/pull\/\d+)[/#?]\S*$/, '$1');
  const rows = py('history', [key, key.toUpperCase()]);
  if (!rows.length) { console.log('No sessions match.'); return; }
  let out = 0, cache = 0, cost = 0;
  const prs = new Set();
  const none = rows.filter(r => r.cost_usd == null).length;
  for (const r of rows) {
    const label = r.title || (r.prompts || '').split('\n')[0].slice(0, 80) || '(untitled)';
    out += r.out_tokens; cache += r.cache_read + r.cache_create; cost += r.cost_usd || 0;
    for (const u of (r.prs || '').split(' ').filter(Boolean)) prs.add(u);
    console.log(`${(r.first_ts || '').slice(0, 10)}  ${project(r.cwd)}  ${label}  (${r.out_tokens} out, ${r.cache_read + r.cache_create} cache, ${usd(r.cost_usd)})`);
    console.log(`  ${resume(r)}`);
  }
  if (prs.size) console.log(`\nPRs\n${[...prs].map(u => `  ${u}`).join('\n')}`);
  console.log(`\n${rows.length} session(s), ${out} output tokens, ${cache} cache tokens (read + write).`);
  console.log(`Cost ${none === rows.length ? '-' : usd(cost)}: an estimate at list price, not a bill. ${none} session(s) with no cost value.`);
}

const add = (into, from) => { for (const [k, n] of Object.entries(from)) into[k] = (into[k] || 0) + n; };
const sum = (o) => Object.values(o).reduce((a, n) => a + n, 0);
const opus = (models) => sum(Object.fromEntries(Object.entries(models).filter(([k]) => k.includes('opus'))));
const usd = (n) => n == null ? '-' : `$${n.toFixed(2)}`;
const pct = (n, d) => d ? `${Math.round(100 * n / d)}%` : '-';

function table(head, rows) {
  const w = head.map((h, i) => Math.max(h.length, ...rows.map(r => String(r[i]).length)));
  for (const r of [head, ...rows]) console.log(r.map((c, i) => i ? String(c).padStart(w[i]) : String(c).padEnd(w[i])).join('  ').trimEnd());
}

const top = (counts, n = 8) => Object.entries(counts).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])).slice(0, n);

function options(args, cmd) {
  const opt = {};
  for (let i = 0; i < args.length; i += 2) {
    if (!['--since', '--project'].includes(args[i]) || args[i + 1] === undefined) { console.error(USAGE); process.exitCode = 1; return null; }
    opt[args[i].slice(2)] = args[i + 1];
  }
  if (opt.since && !/^\d{4}-\d{2}-\d{2}/.test(opt.since)) { console.error(`agentic ${cmd}: --since takes a date like 2026-11-01`); process.exitCode = 1; return null; }
  if (!existsSync(DB)) { console.error(`agentic ${cmd}: no index yet. Run: agentic sessions index`); process.exitCode = 1; return null; }
  return opt;
}

const COUNTS = ['models', 'tools', 'skills', 'agents', 'stops', 'faults', 'typed'];

function stats(args) {
  const opt = options(args, 'stats');
  if (!opt) return;
  const rows = (py('metrics') || []).filter(r => (!opt.since || (r.first_ts || r.last_ts || '') >= opt.since) && (!opt.project || (r.cwd || '').includes(opt.project)));
  if (!rows.length) { console.log('No sessions match.'); return; }
  const empty = () => ({ sessions: 0, models: {}, out_tokens: 0, cache_read: 0, cache_create: 0, tools: {}, skills: {}, agents: {}, stops: {}, check_again: 0, faults: {}, typed: {}, cost: 0, nocost: 0 });
  const total = empty();
  const byProject = {};
  for (const r of rows) {
    for (const k of COUNTS) r[k] = JSON.parse(r[k] || '{}');
    const name = project(r.cwd);
    byProject[name] ??= empty();
    for (const t of [total, byProject[name]]) {
      t.sessions++; t.out_tokens += r.out_tokens; t.cache_read += r.cache_read; t.cache_create += r.cache_create; t.check_again += r.check_again;
      if (r.cost_usd == null) t.nocost++; else t.cost += r.cost_usd;
      for (const k of COUNTS) add(t[k], r[k]);
    }
  }
  const line = (name, t) => [name, t.sessions, sum(t.models), pct(opus(t.models), sum(t.models)), t.out_tokens, t.cache_read, t.cache_create,
    sum(t.tools), sum(t.skills), sum(t.agents), sum(t.stops), t.check_again];
  console.log(`Sessions ${opt.since ? `started since ${opt.since}` : 'all time'}${opt.project ? `, project ~ ${opt.project}` : ''}.\n`);
  table(['project', 'sessions', 'messages', 'opus', 'out tokens', 'cache read', 'cache write', 'tools', 'skills', 'subagents', 'stop hooks', 'check again'],
    [...Object.entries(byProject).sort((a, b) => b[1].sessions - a[1].sessions || a[0].localeCompare(b[0])).map(([n, t]) => line(n, t)), line('TOTAL', total)]);
  for (const [title, k] of [['Models', 'models'], ['Tools', 'tools'], ['Skills', 'skills'], ['Subagents (type/model)', 'agents'], ['Stop hook messages', 'stops'],
    ['Typed commands', 'typed'], ['Hook failures (hook:exit code)', 'faults']]) {
    if (!sum(total[k])) continue;
    console.log(`\n${title}`);
    table(['name', 'count'], top(total[k]));
  }
  if (total.nocost < total.sessions) {
    console.log('\nCost (an estimate at list price, not a bill)');
    table(['project', 'cost', 'sessions with no cost value'], [...Object.entries(byProject).sort((a, b) => b[1].cost - a[1].cost || a[0].localeCompare(b[0])), ['TOTAL', total]]
      .map(([n, t]) => [n, t.nocost < t.sessions ? usd(t.cost) : '-', t.nocost]));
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
  const asks = {}, gate = {};
  for (const o of existsSync(RUNS) ? lines(RUNS) : []) {
    if (typeof o.hook !== 'string') continue;
    if ((opt.since && String(o.ts || '') < opt.since) ||(opt.project && !String(o.project || '').includes(opt.project))) continue;
    if (typeof o.ask === 'string') bump(asks, `${o.hook}: ${typeof o.gate === 'string' ? `evidence gate ${o.gate}` : o.ask}`);
    // A reason holds a tree hash or a count, so the part before the first " (" or ":" is the group.
    for (const k of ['would_deny', 'deny']) {
      if (typeof o[k] === 'string') (gate[o[k].split(/ \(|:/)[0]] ??= { would_deny: 0, deny: 0 })[k]++;
    }
  }
  if (sum(asks)) {
    console.log('\nHook asks');
    table(['hook: reason', 'count'], top(asks));
  }
  const refused = Object.entries(gate).map(([reason, n]) => [reason, n.would_deny, n.deny]);
  if (refused.length) {
    console.log('\nEvidence gate (commits that enforce would refuse, and commits refused)');
    table(['reason', 'would deny', 'deny'], refused.sort((a, b) => b[1] + b[2] - a[1] - a[2] || a[0].localeCompare(b[0])));
  }
  // The file name is the project root with each / as %.
  const dir = join(process.env.HOME, '.agentic', 'records');
  const passed = (existsSync(dir) ? readdirSync(dir) : []).filter(f => f.endsWith('.jsonl'))
    .flatMap(f => [...lines(join(dir, f))].map(r => ({ ...r, root: f.slice(0, -6).replaceAll('%', '/') })))
    .filter(r => r.kind === 'gate' && (!opt.since || String(r.ts || '') >= opt.since) && (!opt.project || r.root.includes(opt.project)))
    .sort((a, b) => String(a.ts || '').localeCompare(String(b.ts || '')));
  console.log(`\nPushes and PRs that the evidence gate passed with no yes: ${passed.length || 'none'}`);
  if (passed.length) table(['time', 'project', 'action', 'branch'], passed.slice(-10).reverse().map(r => [r.ts || '-', basename(r.root), r.action || '-', r.branch || '-']));
}

function corrections(args) {
  const json = args.includes('--json');
  const opt = options(args.filter(a => a !== '--json'), 'corrections');
  if (!opt) return;
  const rows = (py('corrections') || []).filter(r => (!opt.since || r.ts >= opt.since) && (!opt.project || r.project.includes(opt.project)));
  const groups = group(rows).map(g => ({ text: g[0].text, count: g.length, projects: [...new Set(g.map(i => i.project))].sort() }))
    .sort((a, b) => b.count - a.count || b.projects.length - a.projects.length || a.text.localeCompare(b.text));
  if (json) { console.log(JSON.stringify(groups)); return; }
  if (!rows.length) { console.log('No corrections match.'); return; }
  console.log(`Corrections ${opt.since ? `since ${opt.since}` : 'all time'}${opt.project ? `, project ~ ${opt.project}` : ''}: ${rows.length} in ${groups.length} group(s).\n`);
  for (const g of groups.slice(0, 20)) {
    console.log(`${g.count}x  ${g.projects.length} project(s)  ${g.text.replace(/\s+/g, ' ')}`);
    console.log(`    ${g.projects.join(', ')}`);
  }
}

const [cmd, ...rest] = process.argv.slice(2);
try {
  if (cmd === 'index' && rest[0] === '--rebuild' && rest.length > 1) { rmSync(DB, { force: true }); index(rest.slice(1)); }
  else if (cmd === 'index' && rest.length) index(rest);
  else if (cmd === 'stats') stats(rest);
  else if (cmd === 'history') history(rest);
  else if (cmd === 'rows' && !rest.length) console.log(JSON.stringify(existsSync(DB) ? py('rows') || [] : []));
  else if (cmd === 'corrections') corrections(rest);
  else if (cmd === 'find' && rest[0] === '--kb' && rest.length > 1) findKb(rest.slice(1));
  else if (cmd === 'find' && rest.length) find(rest);
  else { console.error(USAGE); process.exitCode = 1; }
} catch (e) { console.error(`agentic sessions: ${e.message}`); process.exitCode = 2; }

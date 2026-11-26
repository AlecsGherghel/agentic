#!/usr/bin/env node
// Indexes what the user typed and what the agent touched, never tool output:
// tool results hold file contents and command output nobody searches for.
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { basename, dirname, join, sep } from 'node:path';

const DB = join(process.env.HOME, '.agentic', 'sessions.db');
const USAGE = 'usage: agentic sessions index | agentic find <query>';

const PY = String.raw`
import json, os, sqlite3, sys
mode, db = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(db), exist_ok=True)
con = sqlite3.connect(db, timeout=10)
COLS = ["id", "dir", "path", "mtime", "cwd", "branch", "title", "first_ts", "last_ts", "tickets", "prs", "files", "prompts"]
TEXT = ["title", "cwd", "branch", "tickets", "prs", "files", "prompts"]
con.execute("CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, dir, path, mtime REAL, cwd, branch, title, first_ts, last_ts, tickets, prs, files, prompts)")
fts = not os.environ.get("AGENTIC_NO_FTS5")
if fts:
    try: con.execute("CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(id UNINDEXED, " + ", ".join(TEXT) + ")")
    except sqlite3.OperationalError: fts = False
if not fts and mode != "mtimes":
    print("agentic: this SQLite has no FTS5, so search falls back to LIKE", file=sys.stderr)

if mode == "mtimes":
    print(json.dumps(dict(con.execute("SELECT path, mtime FROM sessions"))))
elif mode == "put":
    for r in json.load(sys.stdin):
        con.execute("INSERT OR REPLACE INTO sessions VALUES (" + ",".join("?" * len(COLS)) + ")", [r[c] for c in COLS])
        if fts:
            con.execute("DELETE FROM fts WHERE id = ?", [r["id"]])
            con.execute("INSERT INTO fts VALUES (?, " + ",".join("?" * len(TEXT)) + ")", [r["id"]] + [r[c] for c in TEXT])
    con.commit()
elif mode == "drop":
    for path in json.load(sys.stdin):
        if fts: con.execute("DELETE FROM fts WHERE id IN (SELECT id FROM sessions WHERE path = ?)", [path])
        con.execute("DELETE FROM sessions WHERE path = ?", [path])
    con.commit()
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

function parse(path) {
  const s = { cwd: '', branch: '', title: '', custom: '', first: '', last: '', prompts: [], files: new Set(), prs: new Set() };
  for (const line of readFileSync(path, 'utf8').split('\n')) {
    let o; try { o = JSON.parse(line); } catch { continue; }
    if (!o || typeof o !== 'object') continue;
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
    if (o.type === 'user' && !o.isMeta && !o.isCompactSummary) {
      const texts = typeof content === 'string' ? [content]
        : Array.isArray(content) ? content.filter(b => b?.type === 'text' && typeof b.text === 'string').map(b => b.text) : [];
      for (const t of texts) {
        if (t.startsWith('<')) continue;
        s.prompts.push(t);
        for (const u of t.match(PR) || []) s.prs.add(u);
      }
    }
    if (o.type === 'assistant' && Array.isArray(content)) {
      for (const b of content) {
        if (b?.type === 'tool_use' && (b.name === 'Edit' || b.name === 'Write') && typeof b.input?.file_path === 'string') s.files.add(b.input.file_path);
        if (b?.type === 'text' && typeof b.text === 'string') for (const u of b.text.match(PR) || []) s.prs.add(u);
      }
    }
  }
  const prompts = s.prompts.join('\n');
  if (s.custom) s.title = s.custom;
  const tickets = new Set([s.title, s.branch, prompts].join('\n').match(TICKET) || []);
  return {
    id: basename(path, '.jsonl'), dir: dirname(dirname(dirname(path))), path, cwd: s.cwd, branch: s.branch,
    title: s.title, first_ts: s.first, last_ts: s.last, tickets: [...tickets].join(' '),
    prs: [...s.prs].join(' '), files: [...s.files].join('\n'), prompts,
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
  const known = py('mtimes') || {};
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
  if (rows.length) py('put', [], JSON.stringify(rows));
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

const [cmd, ...rest] = process.argv.slice(2);
try {
  if (cmd === 'index' && rest.length) index(rest);
  else if (cmd === 'find' && rest.length) find(rest);
  else { console.error(USAGE); process.exitCode = 1; }
} catch (e) { console.error(`agentic sessions: ${e.message}`); process.exitCode = 2; }

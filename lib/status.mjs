#!/usr/bin/env node
// A view only: each fact has one writer (TASK.md, the records, the session index), so this file writes nothing.
// It must never print a session title or prompt text.
import { existsSync, readdirSync, readFileSync, realpathSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { basename, join } from 'node:path';
import { table } from './table.mjs';

const HOME = process.env.HOME;
const USAGE = 'usage: agentic status [--all] [--project <substr>] | agentic faults [--since <date>] [--project <substr>]';
const DAY = 86400000;
const read = (f) => { try { return readFileSync(f, 'utf8'); } catch { return ''; } };
const real = (p) => { try { return realpathSync(p); } catch { return p; } };
const json = (t, d) => { try { return JSON.parse(t); } catch { return d; } };
const usd = (n) => n == null ? '-' : `$${n.toFixed(2)}`;
const repoRoot = (cwd) => (cwd || '').replace(/\/\.claude\/worktrees\/[^/]+\/?$/, '');

function age(ts, now) {
  const min = Math.max(0, now - Date.parse(ts)) / 60000;
  return Number.isNaN(min) ? '-' : min < 60 ? `${Math.floor(min)}m` : min < 1440 ? `${Math.floor(min / 60)}h` : `${Math.floor(min / 1440)}d`;
}

function waits(t, red) {
  const pr = `CI or review (PR ${t.pr})`;
  return {
    sized: 'the go', planned: 'the go', implementing: red ? 'a green check' : 'the work', checked: 'the review', reviewed: 'the commit',
    committed: t.pr ? pr : 'a yes for the push or the PR', 'in-pr': pr, 'review-requested': pr, 'ci-green': pr, 'ci-red': 'a fix for CI',
  }[t.stage] || '-';
}

function tasks(root) {
  const out = [];
  let dirs = [];
  try { dirs = readdirSync(join(root, '.docs'), { withFileTypes: true }).filter(d => d.isDirectory()); } catch { /* no .docs */ }
  for (const d of dirs) {
    const text = read(join(root, '.docs', d.name, 'TASK.md'));
    const head = text.match(/^---\n([\s\S]*?)\n---/)?.[1];
    if (!head) continue;
    const field = (k) => (head.match(new RegExp(`^${k}:[ \\t]*(.*)$`, 'm'))?.[1].trim() || '').replace(/^(null|~)$/, '');
    const t = { folder: d.name, key: field('key') || d.name, stage: field('stage'), pr: field('pr'), branch: field('branch'), updated: field('updated_at'), sessions: new Set([...text.matchAll(/\(session ([\w-]+)\)\s*$/gm)].map(m => m[1])) };
    if (t.stage && !['merged', 'abandoned'].includes(t.stage) && field('tier') !== 'steps') out.push(t);
  }
  return out;
}

// cherry finds a commit that landed by itself, also rebased. A squash of several commits leaves none of them,
// so the second test is the content: a merge into the default branch changes no file. Before a commit, an empty branch also passes.
function landed(root, t) {
  if (['sized', 'planned', 'implementing', 'checked', 'reviewed'].includes(t.stage) || !t.branch) return false;
  const git = (...a) => spawnSync('git', ['-C', root, ...a], { encoding: 'utf8' });
  const ref = (...rs) => rs.find(r => git('rev-parse', '-q', '--verify', r).status === 0);
  // A task on the default branch itself has landed only when origin holds its commits.
  const onDefault = [git('symbolic-ref', '-q', '--short', 'refs/remotes/origin/HEAD').stdout.trim().replace(/^origin\//, ''), 'main', 'master'].includes(t.branch);
  const branch = onDefault ? ref(`refs/heads/${t.branch}`) : ref(`refs/heads/${t.branch}`, `refs/remotes/origin/${t.branch}`);
  const base = onDefault ? ref(`refs/remotes/origin/${t.branch}`) : ref('refs/remotes/origin/HEAD', 'refs/heads/main', 'refs/heads/master');
  if (!branch || !base || branch === base) return false;
  const c = git('cherry', base, branch);
  if (c.status === 0 && !/^\+/m.test(c.stdout)) return true;
  const m = git('merge-tree', '--write-tree', base, branch);
  return m.status === 0 && m.stdout.split('\n')[0] === git('rev-parse', `${base}^{tree}`).stdout.trim();
}

const jsonl = (file) => read(file).split('\n').map(l => json(l, null)).filter(o => o && typeof o === 'object');
const trusted = (root) => join(HOME, '.agentic', 'trusted', real(root).replaceAll('/', '%') + '.yml');
const projects = () => (json(read(join(HOME, '.agentic', 'projects.json')), {}).projects || []).filter(p => p?.root);
const runs = () => jsonl(join(HOME, '.agentic', 'skill-runs.jsonl'));
const FAIL_CLOSED = / could not (read|split|parse) /;

function sessions() {
  const r = spawnSync(process.execPath, [join(import.meta.dirname, 'sessions.mjs'), 'rows'], { encoding: 'utf8', maxBuffer: 1 << 28 });
  if (r.status !== 0) process.stderr.write(r.stderr || '');
  return json(r.status === 0 ? r.stdout : '', []).map(s => ({ ...s, root: real(repoRoot(s.cwd)), faults: json(s.faults, {}) }));
}

function hookFailures(rows) {
  const by = {};
  for (const s of rows) for (const [k, n] of Object.entries(s.faults)) { (by[k] ??= { n: 0, roots: new Set() }).n += n; by[k].roots.add(s.root); }
  return Object.entries(by).map(([k, v]) => [k, v.n, v.roots.size]).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]));
}

function grouped(lines, key) {
  const by = {};
  for (const o of lines) by[key(o)] = (by[key(o)] || 0) + 1;
  return Object.entries(by).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]));
}

function faults(args) {
  const opt = {};
  for (let i = 0; i < args.length; i += 2) {
    if (!['--since', '--project'].includes(args[i]) || args[i + 1] === undefined) { console.error(USAGE); process.exitCode = 1; return; }
    opt[args[i].slice(2)] = args[i + 1];
  }
  if (opt.since && !/^\d{4}-\d{2}-\d{2}/.test(opt.since)) { console.error('agentic faults: --since takes a date like 2026-11-01'); process.exitCode = 1; return; }
  const only = opt.project || '';
  const failed = hookFailures(sessions().filter(s => (!opt.since || (s.first_ts || s.last_ts || '') >= opt.since) && (s.cwd || '').includes(only)));
  const lines = runs().filter(o => (!opt.since || String(o.ts || '') >= opt.since) && String(o.project || '').includes(only));
  const own = grouped(lines.filter(o => typeof o.fault === 'string'), o => `${o.hook}: ${o.fault}`);
  const closed = grouped(lines.filter(o => typeof o.ask === 'string' && FAIL_CLOSED.test(o.ask)), o => String(o.hook));
  const stale = [];
  for (const p of projects().filter(p => p.root.includes(only))) {
    const live = join(p.root, '.agentic', 'harness.yml');
    if (!existsSync(p.root)) stale.push([p.root, 'the root is missing']);
    else if (existsSync(live) && read(live) !== read(trusted(p.root))) stale.push([p.root, existsSync(trusted(p.root)) ? 'harness.yml differs from the trusted copy' : 'harness.yml has no trusted copy']);
  }
  const parts = [
    ['Hook failures in sessions', ['hook:exit code', 'count', 'projects'], failed],
    ['Faults that a harness hook logged', ['hook: fault', 'count'], own],
    ['Asks because a hook could not read its input', ['hook', 'count'], closed],
    ['Stale config', ['project', 'state'], stale],
  ].filter(p => p[2].length);
  if (!parts.length) console.log('No fault.');
  parts.forEach(([title, head, rows], i) => { console.log(`${i ? '\n' : ''}${title}`); table(head, rows); });
}

function redCheck(root, t) {
  const file = join(HOME, '.agentic', 'records', real(root).replaceAll('/', '%') + '.jsonl');
  const checks = jsonl(file).filter(r => r.kind === 'check' && t.sessions.has(r.session));
  return checks.length > 0 && checks.at(-1).exit !== 0;
}

function status(args) {
  let all = false, only = '';
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--all') all = true;
    else if (args[i] === '--project' && args[i + 1] !== undefined) only = args[++i];
    else { console.error(USAGE); process.exitCode = 1; return; }
  }
  const now = Date.now();
  const found = sessions();
  const rows = [];
  for (const p of projects().filter(p => p.root.includes(only))) {
    const root = real(p.root);
    for (const t of tasks(p.root)) {
      if ((!all && !(now - Date.parse(t.updated) <= 14 * DAY)) || landed(p.root, t)) continue;
      const costs = found.filter(s => s.tasks.includes(t.folder) && (s.root === root || s.root.startsWith(root + '/')) && s.cost_usd != null);
      rows.push([basename(p.root), t.key, t.stage, age(t.updated, now), costs.length ? usd(costs.reduce((a, s) => a + s.cost_usd, 0)) : '-', waits(t, redCheck(p.root, t))]);
    }
  }
  console.log('Tasks (cost: an estimate at list price)');
  if (rows.length) table(['project', 'task', 'stage', 'age', 'cost', 'waits for'], rows);
  else console.log(all ? 'No open task.' : 'No open task of the last 14 days. Use --all for the older ones.');
  const loose = found.filter(s => !s.tasks.length && now - Date.parse(s.last_ts) <= DAY && (s.cwd || '').includes(only))
    .sort((a, b) => (b.last_ts || '').localeCompare(a.last_ts || ''));
  if (loose.length) {
    console.log('\nSessions with no task (24 hours)');
    table(['project', 'branch', 'session', 'age', 'cost'], loose.map(s => [basename(s.root) || '?', s.branch || '-', s.id.slice(0, 8), age(s.last_ts, now), usd(s.cost_usd)]));
  }
  const week = new Date(now - 7 * DAY).toISOString();
  const n = hookFailures(found.filter(s => (s.first_ts || s.last_ts || '') >= week && (s.cwd || '').includes(only))).reduce((a, r) => a + r[1], 0)
    + runs().filter(o => typeof o.fault === 'string' && String(o.ts || '') >= week && String(o.project || '').includes(only)).length;
  if (n) console.log(`\nFaults (7 days): ${n}. Run: agentic faults`);
}

const [cmd, ...rest] = process.argv.slice(2);
if (cmd === 'faults') faults(rest);
else status(rest);

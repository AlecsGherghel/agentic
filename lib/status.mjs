#!/usr/bin/env node
// A view only: each fact has one writer (TASK.md, the records, the session index), so this file writes nothing.
// It must never print a session title or prompt text.
import { readdirSync, readFileSync, realpathSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { basename, join } from 'node:path';

const HOME = process.env.HOME;
const USAGE = 'usage: agentic status [--all] [--project <substr>]';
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

function table(head, rows) {
  const w = head.map((h, i) => Math.max(h.length, ...rows.map(r => String(r[i]).length)));
  for (const r of [head, ...rows]) console.log(r.map((c, i) => String(c).padEnd(w[i])).join('  ').trimEnd());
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
    const head = read(join(root, '.docs', d.name, 'TASK.md')).match(/^---\n([\s\S]*?)\n---/)?.[1];
    if (!head) continue;
    const field = (k) => (head.match(new RegExp(`^${k}:[ \\t]*(.*)$`, 'm'))?.[1].trim() || '').replace(/^(null|~)$/, '');
    const t = { folder: d.name, key: field('key') || d.name, stage: field('stage'), pr: field('pr'), updated: field('updated_at') };
    if (t.stage && !['merged', 'abandoned'].includes(t.stage) && field('tier') !== 'steps') out.push(t);
  }
  return out;
}

function redCheck(root) {
  const file = join(HOME, '.agentic', 'records', real(root).replaceAll('/', '%') + '.jsonl');
  const checks = read(file).split('\n').map(l => json(l, null)).filter(r => r?.kind === 'check');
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
  const r = spawnSync(process.execPath, [join(import.meta.dirname, 'sessions.mjs'), 'rows'], { encoding: 'utf8', maxBuffer: 1 << 28 });
  if (r.status !== 0) process.stderr.write(r.stderr || '');
  const sessions = json(r.status === 0 ? r.stdout : '', []).map(s => ({ ...s, root: real(repoRoot(s.cwd)) }));
  const rows = [];
  for (const p of json(read(join(HOME, '.agentic', 'projects.json')), {}).projects || []) {
    if (!p?.root || !p.root.includes(only)) continue;
    const root = real(p.root), red = redCheck(p.root);
    for (const t of tasks(p.root)) {
      if (!all && !(now - Date.parse(t.updated) <= 14 * DAY)) continue;
      const costs = sessions.filter(s => s.tasks.includes(t.folder) && (s.root === root || s.root.startsWith(root + '/')) && s.cost_usd != null);
      rows.push([basename(p.root), t.key, t.stage, age(t.updated, now), costs.length ? usd(costs.reduce((a, s) => a + s.cost_usd, 0)) : '-', waits(t, red)]);
    }
  }
  console.log('Tasks (cost: an estimate at list price)');
  if (rows.length) table(['project', 'task', 'stage', 'age', 'cost', 'waits for'], rows);
  else console.log(all ? 'No open task.' : 'No open task of the last 14 days. Use --all for the older ones.');
  const loose = sessions.filter(s => !s.tasks.length && now - Date.parse(s.last_ts) <= DAY && (s.cwd || '').includes(only))
    .sort((a, b) => (b.last_ts || '').localeCompare(a.last_ts || ''));
  if (!loose.length) return;
  console.log('\nSessions with no task (24 hours)');
  table(['project', 'branch', 'session', 'age', 'cost'], loose.map(s => [basename(s.root) || '?', s.branch || '-', s.id.slice(0, 8), age(s.last_ts, now), usd(s.cost_usd)]));
}

status(process.argv.slice(2));

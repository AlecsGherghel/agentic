#!/usr/bin/env node
// Prints proposals only. It must never edit a convention, an allow rule or a
// harness.yml: each change is the user's decision.
import { existsSync, readdirSync, readFileSync, realpathSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { basename, dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HOME = process.env.HOME;
const read = (f) => { try { return readFileSync(f, 'utf8'); } catch { return ''; } };
const ls = (d) => { try { return readdirSync(d, { withFileTypes: true }); } catch { return []; } };
const DB = join(HOME, '.agentic', 'sessions.db');

function sessions(cmd, args = []) {
  if (!existsSync(DB)) return [];
  const r = spawnSync(process.execPath, [join(dirname(fileURLToPath(import.meta.url)), 'sessions.mjs'), cmd, ...args], { encoding: 'utf8', maxBuffer: 1 << 26 });
  try { return JSON.parse(r.stdout); } catch { return []; }
}

const USAGE = 'usage: agentic retro [--since <date>] [--min <n>] [--project <substr>]';
// The rule of agentic stats: a reason can end in a tree hash or a count, so the group is the text before the first " (" or ":".
const rule = (text) => text.split(/ \(|:/)[0];

function section(title, none, groups, min, days = 1) {
  const rows = Object.entries(groups).filter(([, g]) => g.n >= min && g.days.size >= days).sort((a, b) => b[1].n - a[1].n || a[0].localeCompare(b[0]));
  console.log('');
  if (!rows.length) { console.log(none); return; }
  console.log(title);
  for (const [key, g] of rows) console.log(`  - ${key}  (${g.n} lines, ${g.days.size} day(s), ${g.projects.size} project(s))`);
}

function retro(args) {
  const opt = {};
  for (let i = 0; i < args.length; i += 2) {
    if (!['--since', '--min', '--project'].includes(args[i]) || i + 1 >= args.length) { console.error(USAGE); process.exitCode = 1; return; }
    opt[args[i].slice(2)] = args[i + 1];
  }
  const n = opt.min === undefined ? 0 : Number(opt.min);
  if (!Number.isInteger(n) || n < 0 || (opt.since && !/^\d{4}-\d{2}-\d{2}/.test(opt.since))) { console.error(USAGE); process.exitCode = 1; return; }
  delete opt.min;
  opt.since ||= new Date(Date.now() - 30 * 86400000).toISOString().slice(0, 10);
  const only = opt.project || '';
  console.log('agentic retro: proposals only. Nothing was edited.');
  console.log(`Window: since ${opt.since}${only ? `, project ~ ${only}` : ''}.`);
  const roots = (() => { try { return JSON.parse(read(join(HOME, '.agentic', 'projects.json'))).projects.map(p => p.root); } catch { return []; } })()
    .filter(r => r.includes(only));

  const refused = {}, asks = {}, faults = {};
  const add = (into, key, ts, project, count = 1) => {
    const g = into[key] ??= { n: 0, days: new Set(), projects: new Set() };
    g.n += count; g.days.add(String(ts).slice(0, 10)); g.projects.add(project);
  };
  for (const line of read(join(HOME, '.agentic', 'skill-runs.jsonl')).split('\n')) {
    let o; try { o = JSON.parse(line); } catch { continue; }
    if (!o || String(o.ts || '') < opt.since || !String(o.project || '').includes(only)) continue;
    if (typeof o.block === 'string') add(refused, `${o.hook}: ${o.block}`, o.ts, o.project);
    for (const k of ['would_deny', 'deny']) if (typeof o[k] === 'string') add(refused, `${o.hook}: ${rule(o[k])} (${k})`, o.ts, o.project);
    // A merge and a message always need a yes, so no rule is proposed for these asks.
    if (typeof o.ask === 'string' && !/\bmerge\b|reaches other people|sends email/.test(o.ask)) add(asks, `${o.hook}: ${typeof o.gate === 'string' ? `evidence gate ${o.gate}` : rule(o.ask)}`, o.ts, o.project);
    if (typeof o.fault === 'string') add(faults, `${o.hook}: ${o.fault}`, o.ts, o.project);
  }
  for (const s of sessions('rows')) {
    const ts = s.first_ts || s.last_ts || '';
    if (ts < opt.since || !(s.cwd || '').includes(only)) continue;
    let counts; try { counts = JSON.parse(s.faults) || {}; } catch { counts = {}; }
    for (const [k, c] of Object.entries(counts)) add(faults, `hook failure ${k}`, ts, s.cwd, c);
  }
  const red = {};
  for (const root of roots) {
    for (const d of ls(join(root, '.docs')).filter(e => e.isDirectory())) {
      for (const [, ts] of read(join(root, '.docs', d.name, 'TASK.md')).matchAll(/^- (\S+) ended-red /gm)) if (ts >= opt.since) add(red, `look at check.full of ${basename(root)}`, ts, root);
    }
  }
  section(`Guard refusals, ${n || 3} or more on 2 or more days. Propose a convention with the reason, or a changed limit:`, `No guard refusal is in ${n || 3} or more lines on 2 or more days.`, refused, n || 3, 2);
  section(`Asks, ${n || 5} or more. Propose an allow rule or a gates: mode. A merge and a message are left out:`, `No ask is in ${n || 5} or more lines.`, asks, n || 5);
  section(`Faults, ${n || 2} or more. Propose a fix in the harness:`, `No fault is in ${n || 2} or more lines.`, faults, n || 2);
  section(`Red checks, ${n || 3} or more "ended-red" lines. Propose:`, `No project has ${n || 3} or more "ended-red" lines.`, red, n || 3);
}

if (import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) retro(process.argv.slice(2));

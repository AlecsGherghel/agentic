#!/usr/bin/env node
// Prints proposals only. It must never edit AGENTS.md, context.md, a kb file or
// a memory file: promotion is the user's decision.
import { existsSync, readdirSync, readFileSync, realpathSync, statSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { basename, dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const HOME = process.env.HOME;
// Polarity words (not, no, never, always) stay in: they are what tells "never X" from "always X".
const STOP = new Set(('a an the and or but of to in on at for from by with as is are was were be been it its this that ' +
  'these those do does did when if then than so we you i they he she our your my me us them ' +
  'use uses used should must can will just only also before after into over about ' +
  'user users want wants wanted prefer prefers preferred like likes ask asks asked').split(' '));
const NEG = new Set(['not', 'no', 'never', 'dont', 'avoid']);

const fold = (w) => w.length > 3 && w.endsWith('s') && !w.endsWith('ss') ? w.slice(0, -1) : w;
const words = (s) => new Set(s.toLowerCase().replace(/n['’]t\b/g, ' not').replace(/[^a-z0-9]+/g, ' ').split(' ')
  .filter(w => w && !STOP.has(w)).map(fold));

const read = (f) => { try { return readFileSync(f, 'utf8'); } catch { return ''; } };
const ls = (d) => { try { return readdirSync(d, { withFileTypes: true }); } catch { return []; } };
// Claude names a project folder after its path with every / and . made a dash.
const slug = (root) => root.replace(/[^A-Za-z0-9-]/g, '-');

function frontmatter(text) {
  const m = text.match(/^---\n([\s\S]*?)\n---/);
  if (!m) return {};
  const field = (k) => m[1].match(new RegExp(`^\\s*${k}:\\s*(.*)$`, 'm'))?.[1].trim().replace(/^(["'])(.*)\1$/, '$2');
  return { description: field('description'), type: field('type') };
}

// Two texts match when they share 2 or more words, at least half of the shorter one, and the same polarity.
function similar(a, b) {
  if ([...a].some(w => NEG.has(w)) !== [...b].some(w => NEG.has(w))) return false;
  let both = 0;
  for (const w of a) if (b.has(w)) both++;
  return both >= 2 && both / Math.min(a.size, b.size) >= 0.5;
}

// Each item is compared with a group's first item only. Linking any pair would chain A~B~C into one group when A and C differ.
function group(items) {
  const groups = [];
  for (const it of items) {
    const ws = words(it.text);
    if (!ws.size) continue;
    const g = groups.find(g => similar(g.ws, ws));
    if (g) g.items.push(it); else groups.push({ ws, items: [it] });
  }
  return groups.map(g => g.items);
}
const DB = join(HOME, '.agentic', 'sessions.db');

function sessions(cmd, args = []) {
  if (!existsSync(DB)) return [];
  const r = spawnSync(process.execPath, [join(dirname(fileURLToPath(import.meta.url)), 'sessions.mjs'), cmd, ...args], { encoding: 'utf8', maxBuffer: 1 << 26 });
  try { return JSON.parse(r.stdout); } catch { return []; }
}

// opt.since keeps a review by the time of its file. A lesson has no date, so the window does not apply to it.
function proposals(dirs, opt, min) {
  const only = opt.project || '';
  const roots = (() => { try { return JSON.parse(read(join(HOME, '.agentic', 'projects.json'))).projects.map(p => p.root); } catch { return []; } })()
    .filter(r => r.includes(only));
  const names = new Map(roots.map(r => [slug(r), basename(r)]));

  const lessons = [];
  for (const dir of dirs) {
    for (const p of ls(join(dir, 'projects')).filter(d => d.isDirectory() && d.name.includes(slug(only)))) {
      const mem = join(dir, 'projects', p.name, 'memory');
      for (const f of ls(mem).filter(e => e.isFile() && e.name.endsWith('.md') && e.name !== 'MEMORY.md')) {
        const fm = frontmatter(read(join(mem, f.name)));
        if (fm.type === 'feedback' && fm.description) lessons.push({ text: fm.description, project: p.name, from: join(mem, f.name) });
      }
    }
  }

  const findings = [];
  for (const root of roots) {
    const kb = join(root, '.agentic', 'kb', 'lessons.md');
    for (const line of read(kb).split('\n')) {
      const m = line.match(/^\s*-\s+(.+?)(\s+\(source:.*\))?\s*$/);
      if (m) lessons.push({ text: m[1], project: slug(root), from: kb });
    }
    for (const d of ls(join(root, '.docs')).filter(e => e.isDirectory())) {
      const review = join(root, '.docs', d.name, 'REVIEW.md');
      if (opt.since && !(statSync(review, { throwIfNoEntry: false })?.mtime.toISOString() >= opt.since)) continue;
      for (const line of read(review).split('\n')) {
        const m = line.match(/^- \d+\.\s.*?\s—\s(.+)$/);
        if (m) findings.push({ text: m[1].trim(), project: slug(root), from: review });
      }
    }
  }

  const label = (s) => names.get(s) || s;

  const shared = group(lessons).filter(g => new Set(g.map(i => i.project)).size >= min.projects);
  const repeated = group(findings).map(g => ({ g, reviews: [...new Set(g.map(i => i.from))] })).filter(r => r.reviews.length >= min.reviews);

  console.log('Matches are approximate: texts match when they share half the words of the shorter one, without case, plurals or stop words.\n');
  if (shared.length) {
    console.log(`Lessons in ${min.projects} or more projects. Propose each for context/AGENTS.md:`);
    for (const g of shared) {
      const projects = [...new Set(g.map(i => label(i.project)))];
      console.log(`  - ${g[0].text}  (${projects.length} projects: ${projects.join(', ')})`);
      for (const i of g) console.log(`      ${i.from}`);
    }
  } else console.log(`No lesson is in ${min.projects} or more projects.`);
  console.log('');
  const corrected = sessions('corrections', ['--json', ...Object.entries(opt).flatMap(([k, v]) => [`--${k}`, v])]).filter(g => g.projects.length >= min.projects);
  if (corrected.length) {
    console.log('From session corrections. Propose each for context/AGENTS.md:');
    for (const g of corrected) console.log(`  - ${g.text.replace(/\s+/g, ' ')}  (${g.count} corrections, ${g.projects.length} projects: ${g.projects.join(', ')})`);
  } else console.log(`No session correction is in ${min.projects} or more projects.`);
  console.log('');
  if (repeated.length) {
    console.log(`Review findings in ${min.reviews} or more reviews. Propose each for .agentic/review.md:`);
    for (const { g, reviews } of repeated) {
      console.log(`  - ${g[0].text}  (${reviews.length} reviews)`);
      for (const f of reviews) console.log(`      ${f}`);
    }
  } else console.log(`No review finding is in ${min.reviews} or more reviews.`);
  return { roots, context: shared.length + corrected.length };
}

function main(dirs) {
  console.log('agentic lessons: proposals only. Nothing was edited.');
  proposals(dirs, {}, { projects: 2, reviews: 3 });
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
  const cut = args.indexOf('--');
  const dirs = args.slice(cut + 1), opt = {};
  for (let i = 0; i < cut; i += 2) {
    if (!['--since', '--min', '--project'].includes(args[i]) || i + 1 >= cut) { console.error(USAGE); process.exitCode = 1; return; }
    opt[args[i].slice(2)] = args[i + 1];
  }
  const n = opt.min === undefined ? 0 : Number(opt.min);
  if (!Number.isInteger(n) || n < 0 || (opt.since && !/^\d{4}-\d{2}-\d{2}/.test(opt.since))) { console.error(USAGE); process.exitCode = 1; return; }
  delete opt.min;
  opt.since ||= new Date(Date.now() - 30 * 86400000).toISOString().slice(0, 10);
  const only = opt.project || '';
  console.log('agentic retro: proposals only. Nothing was edited.');
  console.log(`Window: since ${opt.since}${only ? `, project ~ ${only}` : ''}.`);
  const { roots, context } = proposals(dirs, opt, { projects: n || 2, reviews: n || 3 });
  if (context) {
    const lines = read(join(dirname(fileURLToPath(import.meta.url)), '..', 'context', 'AGENTS.md')).split('\n').length - 1;
    console.log(`\ncontext/AGENTS.md has ${lines} of 120 lines. At the cap, name the line that a new one replaces.`);
  }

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

if (import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) {
  if (process.argv[2] === 'retro') retro(process.argv.slice(3));
  else main(process.argv.slice(2));
}

export { group };

#!/usr/bin/env node
// Prints proposals only. It must never edit AGENTS.md, context.md, a kb file or
// a memory file: promotion is the user's decision.
import { existsSync, readdirSync, readFileSync, realpathSync } from 'node:fs';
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

function sessionCorrections() {
  if (!existsSync(DB)) return [];
  const r = spawnSync(process.execPath, [join(dirname(fileURLToPath(import.meta.url)), 'sessions.mjs'), 'corrections', '--json'], { encoding: 'utf8', maxBuffer: 1 << 26 });
  try { return JSON.parse(r.stdout); } catch { return []; }
}

function main() {
  const roots = (() => { try { return JSON.parse(read(join(HOME, '.agentic', 'projects.json'))).projects.map(p => p.root); } catch { return []; } })();
  const names = new Map(roots.map(r => [slug(r), basename(r)]));

  const lessons = [];
  for (const dir of process.argv.slice(2)) {
    for (const p of ls(join(dir, 'projects')).filter(d => d.isDirectory())) {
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
      for (const line of read(review).split('\n')) {
        const m = line.match(/^- \d+\.\s.*?\s—\s(.+)$/);
        if (m) findings.push({ text: m[1].trim(), project: slug(root), from: review });
      }
    }
  }

  const label = (s) => names.get(s) || s;

  const shared = group(lessons).filter(g => new Set(g.map(i => i.project)).size >= 2);
  const repeated = group(findings).map(g => ({ g, reviews: [...new Set(g.map(i => i.from))] })).filter(r => r.reviews.length >= 3);

  console.log('agentic lessons: proposals only. Nothing was edited.');
  console.log('Matches are approximate: texts match when they share half the words of the shorter one, without case, plurals or stop words.\n');
  if (shared.length) {
    console.log('Lessons in 2 or more projects. Propose each for context/AGENTS.md:');
    for (const g of shared) {
      const projects = [...new Set(g.map(i => label(i.project)))];
      console.log(`  - ${g[0].text}  (${projects.length} projects: ${projects.join(', ')})`);
      for (const i of g) console.log(`      ${i.from}`);
    }
  } else console.log('No lesson is in 2 or more projects.');
  console.log('');
  const corrected = sessionCorrections().filter(g => g.projects.length >= 2);
  if (corrected.length) {
    console.log('From session corrections. Propose each for context/AGENTS.md:');
    for (const g of corrected) console.log(`  - ${g.text.replace(/\s+/g, ' ')}  (${g.count} corrections, ${g.projects.length} projects: ${g.projects.join(', ')})`);
  } else console.log('No session correction is in 2 or more projects.');
  console.log('');
  if (repeated.length) {
    console.log('Review findings in 3 or more reviews. Propose each for .agentic/review.md:');
    for (const { g, reviews } of repeated) {
      console.log(`  - ${g[0].text}  (${reviews.length} reviews)`);
      for (const f of reviews) console.log(`      ${f}`);
    }
  } else console.log('No review finding is in 3 or more reviews.');
}

if (import.meta.url === pathToFileURL(realpathSync(process.argv[1])).href) main();

export { group };

#!/usr/bin/env node
// Per-project side of the harness: register projects, and refresh what we own
// inside them without touching anything that is theirs.
//
//   node lib/projects.mjs init   [path]                     register + set up
//   node lib/projects.mjs update [path...] [--dry-run] [--only=a,b]
//   node lib/projects.mjs list
//   node lib/projects.mjs doctor
//   node lib/projects.mjs remove <path>                      un-manage one
//
// Ownership (ROADMAP principle 9 — update, never overwrite):
//   managed   we wrote it, we may replace it — but only while its hash still
//             matches what we wrote. Edited by hand => reported, left alone.
//   merged    harness-shaped, yours to edit: .agentic/harness.yml,
//             .agentic/context.md, .agentic/create-pr.local.yml. Code never
//             rewrites these; /init-context --refresh merges them with
//             judgement, which a schema-blind script cannot do.
//   untouched everything else, including every tracked file.
import { readFileSync, writeFileSync, existsSync, mkdirSync, appendFileSync, rmSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join, resolve, basename } from 'node:path';
import { homedir } from 'node:os';
import { execFileSync } from 'node:child_process';

const HOME = process.env.HOME || homedir();
const REGISTRY = join(HOME, '.agentic', 'projects.json');
const EXCLUDES = ['/.agentic/', '/.docs/', '/CLAUDE.local.md'];
const SHIM = { path: 'CLAUDE.local.md', body: '@.agentic/context.md\n' };
const MERGED = ['.agentic/harness.yml', '.agentic/context.md', '.agentic/create-pr.local.yml'];

const sha = (t) => createHash('sha256').update(t).digest('hex').slice(0, 16);
const readJson = (f, d) => { try { return JSON.parse(readFileSync(f, 'utf8')); } catch { return d; } };
const writeJson = (f, o) => { mkdirSync(join(f, '..'), { recursive: true }); writeFileSync(f, JSON.stringify(o, null, 2) + '\n'); };
const registry = () => readJson(REGISTRY, { version: 1, projects: [] });
const saveRegistry = (r) => writeJson(REGISTRY, r);

function gitRoot(dir) {
  try {
    return execFileSync('git', ['-C', dir, 'rev-parse', '--show-toplevel'],
                        { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch { return null; }
}

// resolveRepo <path> — a git root, or a message saying exactly what is wrong.
// The common mistake is "~/Users/you/project": the tilde already expands to the
// home directory, so the path doubles.
function resolveRepo(input) {
  const abs = resolve(input);
  if (!existsSync(abs)) {
    const home = HOME.replace(/\/$/, '');
    const doubled = abs.startsWith(home + home) ? abs.slice(home.length) : null;
    let hint = '';
    if (doubled && existsSync(doubled)) hint = `\n  did you mean: ${doubled}  (drop the ~/ or the leading /Users/... — not both)`;
    else if (abs.includes(home + home)) hint = '\n  that path contains your home directory twice — "~/" already expands to it';
    return { error: `no such directory: ${abs}${hint}` };
  }
  const root = gitRoot(abs);
  if (!root) return { error: `not a git repo (and no repo above it): ${abs}\n  the harness keeps its files in .git/info/exclude, so it needs a repo` };
  return { root };
}
function tracked(root, rel) {
  try { execFileSync('git', ['-C', root, 'ls-files', '--error-unmatch', rel], { stdio: 'ignore' }); return true; }
  catch { return false; }
}
const manifestPath = (root) => join(root, '.agentic', '.manifest.json');
const manifest = (root) => readJson(manifestPath(root), { schema: 1, managed: {} });

// plan <root> -> [{ action, target, reason }]
function plan(root, only) {
  const wants = (name) => !only || only.includes(name);
  const steps = [];
  const man = manifest(root);

  if (wants('exclude')) {
    const file = join(root, '.git', 'info', 'exclude');
    const have = existsSync(file) ? readFileSync(file, 'utf8').split('\n').map(l => l.trim()) : [];
    const missing = EXCLUDES.filter(l => !have.includes(l) && !have.includes(l.replace(/^\//, '')));
    if (missing.length) steps.push({ action: 'add', target: '.git/info/exclude', detail: missing.join(' '), reason: 'keeps harness files out of git' });
  }

  if (wants('shim')) {
    const abs = join(root, SHIM.path);
    const recorded = man.managed?.[SHIM.path];
    if (tracked(root, SHIM.path)) {
      steps.push({ action: 'skip', target: SHIM.path, reason: 'git tracks this file — we never edit tracked files' });
    } else if (!existsSync(abs)) {
      steps.push({ action: 'add', target: SHIM.path, reason: 'points Claude at .agentic/context.md' });
    } else {
      const current = sha(readFileSync(abs, 'utf8'));
      if (!recorded) steps.push({ action: 'skip', target: SHIM.path, reason: 'exists but was not written by us' });
      else if (recorded !== current) steps.push({ action: 'skip', target: SHIM.path, reason: 'you edited it since we wrote it' });
    }
  }

  if (wants('agentic') && !existsSync(join(root, '.agentic'))) {
    steps.push({ action: 'add', target: '.agentic/', reason: 'holds this project\'s harness config' });
  }

  for (const rel of MERGED) {
    if (!existsSync(join(root, rel))) {
      if (rel.endsWith('harness.yml')) steps.push({ action: 'todo', target: rel, reason: 'run /init-context in this repo to create it' });
      continue;
    }
    if (rel.endsWith('harness.yml')) {
      const body = readFileSync(join(root, rel), 'utf8');
      const schema = Number((body.match(/^schema:\s*(\d+)/m) || [])[1] || 0);
      if (schema < 1) steps.push({ action: 'todo', target: rel, reason: 'no schema version — run /init-context --refresh' });
    }
  }
  return steps;
}

function apply(root, steps) {
  const man = manifest(root);
  man.managed ||= {};
  for (const step of steps) {
    if (step.action !== 'add') continue;
    if (step.target === '.git/info/exclude') {
      const file = join(root, '.git', 'info', 'exclude');
      mkdirSync(join(file, '..'), { recursive: true });
      const body = existsSync(file) ? readFileSync(file, 'utf8') : '';
      const pad = body && !body.endsWith('\n') ? '\n' : '';
      appendFileSync(file, pad + step.detail.split(' ').join('\n') + '\n');
    } else if (step.target === SHIM.path) {
      writeFileSync(join(root, SHIM.path), SHIM.body);
      man.managed[SHIM.path] = sha(SHIM.body);
    } else if (step.target === '.agentic/') {
      mkdirSync(join(root, '.agentic'), { recursive: true });
    }
  }
  man.updated = new Date().toISOString();
  writeJson(manifestPath(root), man);
}

function show(root, steps, dry) {
  console.log(`\n${basename(root)}  (${root})`);
  if (!steps.length) { console.log('  up to date'); return; }
  for (const s of steps) {
    const verb = s.action === 'add' ? (dry ? 'would add ' : 'added    ')
               : s.action === 'skip' ? 'skipped  ' : 'todo     ';
    console.log(`  ${verb} ${s.target.padEnd(22)} ${s.reason}`);
  }
}

function resolveRoots(args) {
  const paths = args.filter(a => !a.startsWith('--'));
  if (paths.length) {
    const roots = [];
    for (const p of paths) {
      const { root, error } = resolveRepo(p);
      if (error) console.error(error); else roots.push(root);
    }
    return roots;
  }
  return registry().projects.map(p => p.root).filter(r => existsSync(r));
}

function cmdInit(args) {
  const { root, error } = resolveRepo(args.find(a => !a.startsWith('--')) || process.cwd());
  if (error) { console.error(error); process.exit(1); }
  const reg = registry();
  if (!reg.projects.some(p => p.root === root)) {
    reg.projects.push({ root, name: basename(root), added: new Date().toISOString() });
    saveRegistry(reg);
    console.log(`registered ${root}`);
  } else console.log(`already registered ${root}`);
  const steps = plan(root);
  apply(root, steps);
  show(root, steps, false);
  const todo = steps.filter(s => s.action === 'todo');
  if (todo.length) console.log(`\n  next: open Claude in this repo and run /init-context`);
}

function cmdUpdate(args) {
  const dry = args.includes('--dry-run');
  const onlyArg = args.find(a => a.startsWith('--only='));
  const only = onlyArg ? onlyArg.slice(7).split(',').map(s => s.trim()) : null;
  const roots = resolveRoots(args);
  if (!roots.length) { console.log('no projects registered. Run: agentic init <path>'); return; }
  for (const root of roots) {
    const steps = plan(root, only);
    if (!dry) apply(root, steps);
    show(root, steps, dry);
  }
  console.log(dry ? '\ndry run — nothing written' : '\ndone');
}

function cmdList() {
  const reg = registry();
  if (!reg.projects.length) { console.log('no projects registered'); return; }
  for (const p of reg.projects) {
    const alive = existsSync(p.root);
    const harness = alive && existsSync(join(p.root, '.agentic', 'harness.yml'));
    console.log(`  ${alive ? (harness ? 'ok  ' : 'bare') : 'MISS'} ${p.name.padEnd(20)} ${p.root}`);
  }
}

function cmdDoctor() {
  const roots = resolveRoots([]);
  if (!roots.length) { console.log('  no projects registered'); return; }
  for (const root of roots) show(root, plan(root), true);
}

function cmdRemove(args) {
  const target = resolve(args.find(a => !a.startsWith('--')) || process.cwd());
  const root = gitRoot(target) || target;
  const reg = registry();
  reg.projects = reg.projects.filter(p => p.root !== root);
  saveRegistry(reg);
  const man = manifest(root);
  const abs = join(root, SHIM.path);
  if (existsSync(abs) && man.managed?.[SHIM.path] === sha(readFileSync(abs, 'utf8'))) {
    rmSync(abs); console.log(`  removed ${SHIM.path}`);
  } else if (existsSync(abs)) {
    console.log(`  kept ${SHIM.path} (yours, not ours)`);
  }
  if (existsSync(manifestPath(root))) rmSync(manifestPath(root));
  console.log(`  un-managed ${root} — .agentic/ contents and exclude lines left in place`);
}

const [cmd, ...rest] = process.argv.slice(2);
const fns = { init: cmdInit, update: cmdUpdate, list: cmdList, doctor: cmdDoctor, remove: cmdRemove };
if (!fns[cmd]) { console.error('usage: projects.mjs {init|update|list|doctor|remove} [path...] [--dry-run] [--only=shim,exclude,agentic]'); process.exit(1); }
fns[cmd](rest);

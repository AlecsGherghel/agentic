#!/usr/bin/env node
// Three ownership classes, and the line this file must not cross: managed
// files are replaceable only while their hash matches what we wrote, merged
// files are never rewritten here (a schema-blind script cannot merge them —
// /init-context --refresh can), everything else is untouchable.
import { readFileSync, writeFileSync, existsSync, mkdirSync, appendFileSync, rmSync, copyFileSync, realpathSync } from 'node:fs';
import { writeJson } from './write-json.mjs';
import { createHash } from 'node:crypto';
import { join, resolve, basename } from 'node:path';
import { homedir } from 'node:os';
import { execFileSync, spawnSync } from 'node:child_process';

const HOME = process.env.HOME || homedir();
const REGISTRY = join(HOME, '.agentic', 'projects.json');
const EXCLUDES = ['/.agentic/', '/.docs/', '/CLAUDE.local.md', '/.claude/settings.local.json'];
const LOCAL = '.claude/settings.local.json';
const SHIM = { path: 'CLAUDE.local.md', body: '@.agentic/context.md\n' };
const HARNESS = '.agentic/harness.yml';
const CHECK_RULE = 'Bash(agentic check:*)';
// The whole folder, because git lists a committed .agentic symlink or submodule and not the file under it.
// icase, because a committed .AGENTIC is the same folder on a case-insensitive disk.
const SHARED = ':(icase).agentic';

// The hooks name the copy in bash with `printf '%s' "$root" | tr / %`; keep both rules the same.
const physical = (root) => { try { return realpathSync(root); } catch { return root; } };
const trustedPath = (root) => join(HOME, '.agentic', 'trusted', physical(root).replaceAll('/', '%') + '.yml');

const sha = (t) => createHash('sha256').update(t).digest('hex').slice(0, 16);
const readJson = (f, d) => { try { return JSON.parse(readFileSync(f, 'utf8')); } catch { return d; } };
const registry = () => readJson(REGISTRY, { version: 1, projects: [] });
const saveRegistry = (r) => writeJson(REGISTRY, r);

function gitRoot(dir) {
  try {
    return execFileSync('git', ['-C', dir, 'rev-parse', '--show-toplevel'],
                        { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch { return null; }
}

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
function lsFiles(root, rel) {
  // GIT_LITERAL_PATHSPECS=1 in the user's environment would read :(icase) as part of a file name.
  try { return execFileSync('git', ['-C', root, 'ls-files', '-s', '--', rel], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], env: { ...process.env, GIT_LITERAL_PATHSPECS: '0' } }); }
  catch { return null; }
}
const committed = (root, rel) => lsFiles(root, rel)?.trim() !== '';
// A committed symlink or submodule: git lists the link, never the files under it.
const linked = (root, rel) => /^1[26]0000 /m.test(lsFiles(root, rel) ?? '120000 ');
// In a worktree .git is a file, so ask git where the exclude file lives.
function excludeFile(root) {
  try {
    return execFileSync('git', ['-C', root, 'rev-parse', '--path-format=absolute', '--git-path', 'info/exclude'],
                        { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch { return join(root, '.git', 'info', 'exclude'); }
}
const manifestPath = (root) => join(root, '.agentic', '.manifest.json');
const manifest = (root) => readJson(manifestPath(root), { schema: 1, managed: {} });

function plan(root, only) {
  const wants = (name) => !only || only.includes(name);
  const steps = [];
  const man = manifest(root);

  if (wants('exclude')) {
    const file = excludeFile(root);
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

  if (!existsSync(join(root, HARNESS))) {
    steps.push({ action: 'todo', target: HARNESS, reason: 'run /init-context in this repo to create it' });
  } else if (!/^schema:\s*[1-9]/m.test(readFileSync(join(root, HARNESS), 'utf8'))) {
    steps.push({ action: 'todo', target: HARNESS, reason: 'no schema version — run /init-context --refresh' });
  }
  return steps;
}

function apply(root, steps) {
  const man = manifest(root);
  man.managed ||= {};
  for (const step of steps) {
    if (step.action !== 'add') continue;
    if (step.target === '.git/info/exclude') {
      const file = excludeFile(root);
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
  if (!existsSync(join(root, '.agentic'))) return;
  man.updated = new Date().toISOString();
  writeJson(manifestPath(root), man);
}

function trustFirst(root) {
  const live = join(root, HARNESS), copy = trustedPath(root);
  if (!existsSync(live) || existsSync(copy)) return;
  mkdirSync(join(copy, '..'), { recursive: true });
  copyFileSync(live, copy);
  // The mark outlives a later git rm, which would hide where the copy came from.
  if (committed(root, SHARED)) writeFileSync(copy + '.shared', '');
  console.log(`trusted ${HARNESS} as it is now`);
}

// Read the way harness_cmd in hooks/_common.sh reads it: one line, no comment, no quotes, ~ is empty.
function harnessValue(text, section, key) {
  const lines = text.split('\n');
  const start = lines.findIndex(l => l.startsWith(`${section}:`));
  if (start < 0) return '';
  for (const l of lines.slice(start + 1)) {
    if (/^[A-Za-z]/.test(l)) break;
    const m = l.match(new RegExp(`^\\s+${key}:\\s*(.*)$`));
    if (!m) continue;
    const v = m[1].replace(/(^|\s+)#.*$/, '').replace(/\s+$/, '').replace(/^["']/, '').replace(/["']$/, '');
    return v === '~' ? '' : v;
  }
  return '';
}

// Claude checks each && part of a command on its own, so each part gets its own rule. Anything
// that can chain, redirect or expand is left to the prompt.
// With one of these before {path}, the prefix rule would run any file or any command.
const RUNNERS = /^((ba|z|da|k|fi)?sh|python[0-9.]*|node|tsx|ts-node|vite-node|deno|bun|ruby|perl|php|env|npx|bunx|pnpx|uvx|sudo|xargs|time|nohup|exec|eval|dlx)$/;
const RUN_HOSTS = /^(uv|poetry|pipenv|pdm|hatch|rye|go|deno|bun)$/;

// Two readings of "the program before {path}", because a word after a flag can be the flag's
// value (node --import tsx) or a program (docker run --rm node). Either reading can refuse.
function runnerBefore(prefix) {
  const words = prefix.split(/\s+/).filter(w => !w.includes('='));
  const plain = words.filter(w => !w.startsWith('-'));
  const strict = plain.filter(w => { const b = words[words.indexOf(w) - 1] || ''; return !b.startsWith('-') || b === '-m'; });
  for (const list of [plain, strict]) {
    const last = basename(list.at(-1) || ''), before = basename(list.at(-2) || '');
    if (RUNNERS.test(last) || (last === 'run' && RUN_HOSTS.test(before))) return last;
  }
  return '';
}

function allowRules(cmd) {
  if (/^[>|][-+0-9]*$/.test(cmd)) return { skip: 'is a block scalar' };
  if (/[$`|;<>()*]/.test(cmd) || cmd.replaceAll('&&', '').includes('&')) return { skip: 'holds $, a backtick, a * or a shell operator' };
  const rules = [];
  for (const part of cmd.split('&&').map(p => p.trim()).filter(Boolean)) {
    const at = part.indexOf('{path}');
    if (at < 0) { rules.push(`Bash(${part})`); continue; }
    const prefix = part.slice(0, at).trimEnd();
    if (!prefix || (prefix.split("'").length - 1) % 2 || (prefix.split('"').length - 1) % 2) return { skip: 'the part before {path} is empty or holds an open quote' };
    const runner = runnerBefore(prefix);
    if (runner) return { skip: `would allow any file, because ${runner} comes before {path}` };
    rules.push(`Bash(${prefix}:*)`);
  }
  return { rules };
}

// Only rules recorded in the manifest are ever taken back; every other key and rule stays.
function syncAllow(root, off = false) {
  const file = join(root, LOCAL);
  const man = manifest(root);
  // A committed manifest is anyone's to write, so it names no rule to take back.
  const had = committed(root, SHARED + '/.manifest.json') || linked(root, SHARED) ? [] : man.allow || [];
  const want = [];
  const copy = trustedPath(root);
  // A committed harness.yml was written by whoever committed it, so it never picks allow rules.
  const shared = !off && existsSync(copy) && (committed(root, SHARED) ? 'is tracked by git'
    : existsSync(copy + '.shared') && 'came from git at the first trust (run agentic trust)');
  if (shared) console.log(`  skipped   ${HARNESS} ${shared}, so it gives no allow rule`);
  if (!off && existsSync(copy) && !shared) {
    const text = readFileSync(copy, 'utf8');
    for (const [section, key] of [['check', 'quick'], ['check', 'full'], ['test', 'one']]) {
      const cmd = harnessValue(text, section, key);
      if (!cmd) continue;
      const r = allowRules(cmd);
      if (r.skip) console.log(`  skipped   ${section}.${key} gives no allow rule: it ${r.skip}`);
      // The runner starts only the command of this trusted copy, so its rule is as wide as the rules of that command.
      else for (const x of section === 'check' ? [...r.rules, CHECK_RULE] : r.rules) if (!want.includes(x)) want.push(x);
    }
  }
  if (!want.length && !had.length) return;
  if (tracked(root, LOCAL)) { console.log(`  skipped   ${LOCAL} git tracks this file — we never edit tracked files`); return; }
  const settings = existsSync(file) ? readJson(file, null) : {};
  const isObj = (o) => o !== null && typeof o === 'object' && !Array.isArray(o);
  if (!isObj(settings) || (settings.permissions !== undefined && !isObj(settings.permissions))
      || (settings.permissions?.allow !== undefined && !Array.isArray(settings.permissions.allow))) {
    console.log(`  skipped   ${LOCAL} is not valid JSON settings`); return;
  }
  const allow = settings.permissions?.allow || [];
  const kept = allow.filter(r => !had.includes(r) || want.includes(r));
  const added = want.filter(r => !kept.includes(r));
  const recorded = want.filter(r => had.includes(r) || added.includes(r));
  if (recorded.join('\n') !== had.join('\n')) {
    if (recorded.length) man.allow = recorded; else delete man.allow;
    writeJson(manifestPath(root), man);
  }
  if (kept.length !== allow.length || added.length) {
    const next = [...kept, ...added];
    settings.permissions ||= {};
    if (next.length) settings.permissions.allow = next; else delete settings.permissions.allow;
    if (!Object.keys(settings.permissions).length) delete settings.permissions;
    writeJson(file, settings);
    console.log(`  allow     ${LOCAL}: ${added.length} rule(s) added, ${allow.length - kept.length} removed`);
    if (!off) apply(root, plan(root, ['exclude']));
  }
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
  const steps = plan(root);
  apply(root, steps);
  trustFirst(root);
  syncAllow(root);
  const reg = registry();
  if (!reg.projects.some(p => p.root === root)) {
    reg.projects.push({ root, name: basename(root), added: new Date().toISOString() });
    saveRegistry(reg);
    console.log(`registered ${root}`);
  } else console.log(`already registered ${root}`);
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
    if (!dry) trustFirst(root);
    if (!dry && (!only || only.includes('allow'))) syncAllow(root);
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

// Read the way gate_mode in hooks/_common.sh reads it: any doubt is ask.
function gates(root) {
  const copy = trustedPath(root);
  const text = existsSync(copy) && !existsSync(copy + '.shared') && !committed(root, SHARED) ? readFileSync(copy, 'utf8') : '';
  const block = text.match(/^gates:[^\n]*\n((?:[ \t#][^\n]*\n?|\n)*)/m)?.[1] || '';
  const mode = (a) => block.match(new RegExp(`^[ \\t]+${a}:[ \\t]*["']?(task|off)["']?[ \\t]*(#.*)?$`, 'm'))?.[1] || 'ask';
  return `  gates: ${['push', 'pr', 'comment'].map(a => `${a} ${mode(a)}`).join(', ')}`;
}

function cmdDoctor() {
  const roots = resolveRoots([]);
  if (!roots.length) { console.log('  no projects registered'); return; }
  for (const root of roots) { show(root, plan(root), true); console.log(gates(root)); }
}

function cmdRemove(args) {
  if (args.includes('--all')) {
    for (const p of registry().projects) cmdRemove([p.root]);
    return;
  }
  const target = resolve(args.find(a => !a.startsWith('--')) || process.cwd());
  const root = gitRoot(target) || target;
  const reg = registry();
  reg.projects = reg.projects.filter(p => p.root !== root);
  saveRegistry(reg);
  syncAllow(root, true);
  const man = manifest(root);
  const abs = join(root, SHIM.path);
  if (existsSync(abs) && man.managed?.[SHIM.path] === sha(readFileSync(abs, 'utf8'))) {
    rmSync(abs); console.log(`  removed ${SHIM.path}`);
  } else if (existsSync(abs)) {
    console.log(`  kept ${SHIM.path} (yours, not ours)`);
  }
  if (existsSync(manifestPath(root))) rmSync(manifestPath(root));
  rmSync(trustedPath(root) + '.shared', { force: true });
  if (existsSync(trustedPath(root))) { rmSync(trustedPath(root)); console.log(`  removed the trusted copy of ${HARNESS}`); }
  console.log(`  un-managed ${root} — .agentic/ contents and exclude lines left in place`);
}

function cmdTrust(args) {
  const { root, error } = resolveRepo(args.find(a => !a.startsWith('--')) || process.cwd());
  if (error) { console.error(error); process.exit(1); }
  const live = join(root, HARNESS), copy = trustedPath(root);
  if (!existsSync(live)) { console.error(`no ${HARNESS} in ${root}`); process.exit(1); }
  spawnSync('diff', ['-u', existsSync(copy) ? copy : '/dev/null', live], { stdio: 'inherit' });
  mkdirSync(join(copy, '..'), { recursive: true });
  copyFileSync(live, copy);
  rmSync(copy + '.shared', { force: true });
  console.log(`trusted ${root}`);
  syncAllow(root);
}

const [cmd, ...rest] = process.argv.slice(2);
const fns = { init: cmdInit, update: cmdUpdate, list: cmdList, doctor: cmdDoctor, remove: cmdRemove, trust: cmdTrust };
if (!fns[cmd]) { console.error('usage: projects.mjs {init|update|list|doctor|remove|trust} [path...|--all] [--dry-run] [--only=shim,exclude,agentic,allow]'); process.exit(1); }
fns[cmd](rest);

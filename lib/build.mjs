#!/usr/bin/env node
// Zero-dependency generator for the agentic framework.
//
//   node build.mjs                 Lint ALL repo skills; build -> dist/gemini
//   node build.mjs compile <src> <projectDir> [--tools=claude,gemini,codex] [--codex-user]
//                                  Compile ONE skill into a target project
//                                  (.claude/skills/<n>, .gemini/commands/<n>.toml).
//
// Claude and Codex (0.134+) consume the SKILL.md directly; only Gemini needs a
// translated artifact. Every build lints the skills first and fails on error.
import { readdirSync, readFileSync, writeFileSync, mkdirSync, existsSync, rmSync, statSync, cpSync } from 'node:fs';
import { join, dirname, basename } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(fileURLToPath(new URL('.', import.meta.url)), '..');
const SKILLS = join(ROOT, 'skills');
const DIST = join(ROOT, 'dist');

// --- minimal frontmatter parser (single-line scalar keys only) ---------------
function parse(text) {
  const m = text.match(/^---\n([\s\S]*?)\n---\n?([\s\S]*)$/);
  if (!m) return { fm: {}, body: text };
  const fm = {};
  for (const line of m[1].split('\n')) {
    const kv = line.match(/^([A-Za-z0-9_-]+):\s*(.*)$/);
    if (!kv) continue;
    let v = kv[2].trim();
    if ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'"))) {
      v = v.slice(1, -1);
    }
    fm[kv[1]] = v;
  }
  return { fm, body: m[2] };
}

// --- per-target body transforms ----------------------------------------------
// We deliberately do NOT auto-rewrite `@path` tokens: they collide with literal
// instruction text (e.g. "write the line @AGENTS.md"). Gemini only injects files
// via explicit `@{...}`; if a skill ever wants that, write `@{...}` in the source.
function forGemini(body) {
  return body
    .replace(/```agentic-shell\n([\s\S]*?)```/g, (_, c) => '!{' + c.trim() + '}')
    .replace(/\$ARGUMENTS/g, '{{args}}');
}
function geminiToml(fm, body) {
  const prompt = forGemini(body).trim();
  // Prefer a verbatim literal string ('''); if the body itself contains ''',
  // fall back to a basic multiline string (""") with escaping.
  let block;
  if (!prompt.includes("'''")) {
    block = `'''\n${prompt}\n'''`;
  } else {
    const esc = prompt.replace(/\\/g, '\\\\').replace(/"/g, '\\"');
    block = `"""\n${esc}\n"""`;
  }
  return `description = ${JSON.stringify(fm.description || '')}\n\nprompt = ${block}\n`;
}

// --- lint -------------------------------------------------------------------
// A blanket grant for anything that can run arbitrary sub-commands re-opens
// everything the narrow grants close, so it fails the build (ROADMAP 0.3/0.8).
const BLANKET = ['gh', 'git', 'glab', 'bash', 'sh', 'zsh', 'node', 'python', 'python3', 'npx', 'env', 'eval', 'xargs'];

function lintSkill({ fm, body, name, dirName }) {
  const errs = [];
  if (fm.name && fm.name !== dirName) errs.push(`frontmatter name "${fm.name}" != directory "${dirName}"`);
  if (!fm.description) errs.push('missing description');
  const tools = (fm['allowed-tools'] || '').split(',').map(t => t.trim()).filter(Boolean);
  for (const t of tools) {
    if (!/^[A-Za-z_][A-Za-z0-9_]*(\(.*\))?$/.test(t)) { errs.push(`unparseable allowed-tools entry: ${t}`); continue; }
    const m = t.match(/^Bash\(([^:)]+):\*\)$/);
    if (m && BLANKET.includes(m[1].trim())) errs.push(`blanket grant ${t} — name the sub-commands instead`);
    if (/git\s+push/.test(t)) errs.push(`${t} grants a push — pushing must always prompt`);
  }
  const hasArgs = /\$ARGUMENTS/.test(body);
  if (fm['argument-hint'] && !hasArgs) errs.push('argument-hint set but $ARGUMENTS never used');
  if (!fm['argument-hint'] && hasArgs) errs.push('$ARGUMENTS used but no argument-hint');
  return errs;
}

// Agents get the same blanket-grant rule as skills — a read-only reviewer with
// a wide grant is not read-only.
function lintAgents() {
  const dir = join(ROOT, 'agents');
  if (!existsSync(dir)) return 0;
  let failed = 0;
  for (const f of readdirSync(dir)) {
    if (!f.endsWith('.md')) continue;
    const { fm } = parse(readFileSync(join(dir, f), 'utf8'));
    const errs = [];
    if (!fm.name) errs.push('missing name');
    if (fm.name && fm.name !== f.replace(/\.md$/, '')) errs.push(`name "${fm.name}" != file "${f}"`);
    if (!fm.description) errs.push('missing description');
    for (const t of (fm.tools || '').split(',').map(x => x.trim()).filter(Boolean)) {
      const m = t.match(/^Bash\(([^:)]+):\*\)$/);
      if (m && BLANKET.includes(m[1].trim())) errs.push(`blanket grant ${t} — name the sub-commands instead`);
      if (/git\s+push/.test(t)) errs.push(`${t} grants a push`);
    }
    if (errs.length) { failed++; console.error(`lint agents/${f}:`); for (const e of errs) console.error(`  - ${e}`); }
  }
  return failed;
}

function loadSkill(src) {
  const isDir = statSync(src).isDirectory();
  const skillDir = isDir ? src : dirname(src);
  const skillFile = isDir ? join(src, 'SKILL.md') : src;
  if (!existsSync(skillFile)) { console.error(`No SKILL.md at ${skillFile}`); process.exit(1); }
  const { fm, body } = parse(readFileSync(skillFile, 'utf8'));
  return { skillDir, skillFile, fm, body, name: fm.name || basename(skillDir) };
}

// --- build all repo skills into dist/ ----------------------------------------
function buildAll() {
  if (!existsSync(SKILLS)) { console.error(`No skills/ directory at ${SKILLS}`); process.exit(1); }
  const found = [];
  for (const d of readdirSync(SKILLS, { withFileTypes: true })) {
    if (!d.isDirectory()) continue;
    if (!existsSync(join(SKILLS, d.name, 'SKILL.md'))) continue;
    const skill = loadSkill(join(SKILLS, d.name));
    found.push({ ...skill, dirName: d.name });
  }
  let failed = 0;
  for (const s of found) {
    const errs = lintSkill(s);
    if (errs.length) { failed++; console.error(`lint ${s.dirName}:`); for (const e of errs) console.error(`  - ${e}`); }
  }
  failed += lintAgents();
  if (failed) { console.error(`\n${failed} item(s) failed lint. Nothing was built.`); process.exit(1); }

  rmSync(DIST, { recursive: true, force: true });
  mkdirSync(join(DIST, 'gemini'), { recursive: true });
  for (const { fm, body, name } of found) {
    writeFileSync(join(DIST, 'gemini', `${name}.toml`), geminiToml(fm, body));
  }
  console.log(`lint ok (${found.length} skills, ${existsSync(join(ROOT,'agents'))?readdirSync(join(ROOT,'agents')).filter(f=>f.endsWith('.md')).length:0} agents); built ${found.length} Gemini command(s) into ${DIST}/gemini`);
}

// --- compile one skill into a target project ---------------------------------
function compileOne(args) {
  const pos = [];
  let tools = ['claude', 'gemini'];
  let codexUser = false;
  for (const a of args) {
    if (a.startsWith('--tools=')) tools = a.slice(8).split(',').map(s => s.trim()).filter(Boolean);
    else if (a === '--codex-user') codexUser = true;
    else pos.push(a);
  }
  const [src, projectDir] = pos;
  if (!src || !projectDir) {
    console.error('usage: build.mjs compile <skillDirOrFile> <projectDir> [--tools=claude,gemini,codex] [--codex-user]');
    process.exit(1);
  }
  const { skillDir, fm, body, name } = loadSkill(src);
  for (const t of tools) {
    if (t === 'claude') {
      const dest = join(projectDir, '.claude', 'skills', name);
      mkdirSync(dirname(dest), { recursive: true });
      cpSync(skillDir, dest, { recursive: true, force: true });
      console.log(`claude  -> ${join(dest, 'SKILL.md')}`);
    } else if (t === 'gemini') {
      const dest = join(projectDir, '.gemini', 'commands', `${name}.toml`);
      mkdirSync(dirname(dest), { recursive: true });
      writeFileSync(dest, geminiToml(fm, body));
      console.log(`gemini  -> ${dest}`);
    } else if (t === 'codex') {
      if (codexUser) {
        const dest = join(process.env.HOME, '.codex', 'skills', name);
        mkdirSync(dirname(dest), { recursive: true });
        cpSync(skillDir, dest, { recursive: true, force: true });
        console.log(`codex   -> ${join(dest, 'SKILL.md')} (user-level native skill)`);
      } else {
        console.log('codex   -> SKIPPED (no project-level skills; use --codex-user, or global scope)');
      }
    }
  }
}

const argv = process.argv.slice(2);
if (argv[0] === 'compile') compileOne(argv.slice(1));
else buildAll();

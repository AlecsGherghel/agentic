#!/usr/bin/env node
// Zero-dependency generator for the agentic framework.
//
//   node build.mjs                 Build ALL repo skills -> dist/{gemini,codex}
//   node build.mjs compile <src> <projectDir> [--tools=claude,gemini,codex] [--codex-user]
//                                  Compile ONE skill into a target project
//                                  (.claude/skills/<n>, .gemini/commands/<n>.toml).
//
// Claude consumes the SKILL.md directly; Gemini/Codex get translated artifacts.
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
function forCodex(body) {
  return body
    .replace(/```agentic-shell\n([\s\S]*?)```/g, (_, c) => 'Run `' + c.trim() + '` and use its output.')
    .replace(/\$ARGUMENTS/g, 'the arguments you were invoked with');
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
function codexMd(fm, body) {
  const lines = ['---'];
  if (fm.description) lines.push(`description: ${JSON.stringify(fm.description)}`);
  if (fm['argument-hint']) lines.push(`argument-hint: ${JSON.stringify(fm['argument-hint'])}`);
  lines.push('---', '');
  return lines.join('\n') + forCodex(body).trim() + '\n';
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
  rmSync(DIST, { recursive: true, force: true });
  mkdirSync(join(DIST, 'gemini'), { recursive: true });
  mkdirSync(join(DIST, 'codex'), { recursive: true });
  let count = 0;
  for (const d of readdirSync(SKILLS, { withFileTypes: true })) {
    if (!d.isDirectory()) continue;
    if (!existsSync(join(SKILLS, d.name, 'SKILL.md'))) continue;
    const { fm, body, name } = loadSkill(join(SKILLS, d.name));
    writeFileSync(join(DIST, 'gemini', `${name}.toml`), geminiToml(fm, body));
    writeFileSync(join(DIST, 'codex', `${name}.md`), codexMd(fm, body));
    console.log(`built ${name}  ->  gemini/${name}.toml, codex/${name}.md`);
    count++;
  }
  console.log(`\nDone. ${count} skill(s) compiled into ${DIST}`);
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
        const dest = join(process.env.HOME, '.codex', 'prompts', `${name}.md`);
        mkdirSync(dirname(dest), { recursive: true });
        writeFileSync(dest, codexMd(fm, body));
        console.log(`codex   -> ${dest} (user-level; Codex has no project-level commands)`);
      } else {
        console.log('codex   -> SKIPPED (no project-level commands; use --codex-user for a global Codex prompt, or global scope)');
      }
    }
  }
}

const argv = process.argv.slice(2);
if (argv[0] === 'compile') compileOne(argv.slice(1));
else buildAll();

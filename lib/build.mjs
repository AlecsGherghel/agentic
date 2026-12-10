#!/usr/bin/env node
// Claude and Codex (0.134+) read SKILL.md directly, so only Gemini needs a
// translated artifact. Zero dependencies on purpose: this runs before anything
// is installed.
import { readdirSync, readFileSync, writeFileSync, mkdirSync, existsSync, rmSync, statSync, cpSync } from 'node:fs';
import { join, dirname, basename } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(fileURLToPath(new URL('.', import.meta.url)), '..');
const SKILLS = join(ROOT, 'skills');
const DIST = join(ROOT, 'dist');

// Single-line scalar keys only.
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

// A blanket grant for anything that can run arbitrary sub-commands re-opens
// everything the narrow grants close, so it fails the build.
const BLANKET = ['gh', 'git', 'glab', 'bash', 'sh', 'zsh', 'node', 'python', 'python3', 'npx', 'env', 'eval', 'xargs'];

function grantErrors(list) {
  const errs = [];
  for (const t of (list || '').split(',').map(x => x.trim()).filter(Boolean)) {
    if (!/^([A-Za-z_][A-Za-z0-9_]*(\(.*\))?|mcp__[A-Za-z0-9_-]+__(\*|[A-Za-z0-9_]+))$/.test(t)) { errs.push(`unparseable tool grant: ${t}`); continue; }
    const m = t.match(/^Bash\(([^:)]+):\*\)$/);
    if (m && BLANKET.includes(m[1].trim())) errs.push(`blanket grant ${t} — name the sub-commands instead`);
    if (/git\s+push/.test(t)) errs.push(`${t} grants a push — pushing must always prompt`);
  }
  return errs;
}

function lintSkill({ fm, body, name, dirName }) {
  const errs = [];
  if (fm.name && fm.name !== dirName) errs.push(`frontmatter name "${fm.name}" != directory "${dirName}"`);
  if (!fm.description) errs.push('missing description');
  errs.push(...grantErrors(fm['allowed-tools']));
  const hasArgs = /\$ARGUMENTS/.test(body);
  if (fm['argument-hint'] && !hasArgs) errs.push('argument-hint set but $ARGUMENTS never used');
  if (!fm['argument-hint'] && hasArgs) errs.push('$ARGUMENTS used but no argument-hint');
  return errs;
}

// Agents get the same blanket-grant rule as skills — a read-only reviewer with
// a wide grant is not read-only.
// context/AGENTS.md loads into every session in every tool, so each line is
// paid for everywhere. Raising this is a decision, not a side effect of an edit.
const CONTEXT_MAX_LINES = 120;

function lintContext() {
  const lines = readFileSync(join(ROOT, 'context', 'AGENTS.md'), 'utf8').trimEnd().split('\n').length;
  if (lines <= CONTEXT_MAX_LINES) return 0;
  console.error(`lint context/AGENTS.md: ${lines} lines, the cap is ${CONTEXT_MAX_LINES}. Cut something before adding.`);
  return 1;
}

const NEVER_CUT = ['validation at trust boundaries', 'prevents data loss', 'security, accessibility',
  'grep every caller', 'shortcut: <the limit>, <when to upgrade>'];

function lintNeverCut() {
  const text = readFileSync(join(ROOT, 'context', 'AGENTS.md'), 'utf8').replace(/\s+/g, ' ');
  const missing = NEVER_CUT.filter(p => !text.includes(p));
  for (const p of missing) console.error(`lint context/AGENTS.md: never-cut phrase missing: "${p}"`);
  return missing.length;
}

const MODELS = ['haiku', 'sonnet', 'opus', 'fable'];

// These prefixes also write: git diff --output=<file>, git branch -D. An agent names the read
// form. find has no read form (-delete and -exec follow any path), so each find grant fails.
// Skills are not linted for this: the baseline in lib/settings.mjs allows the same prefixes.
const WRITE_PREFIXES = ['git diff', 'git branch'];

function agentGrantErrors(list) {
  const errs = [];
  for (const t of (list || '').split(',').map(x => x.trim())) {
    if (/^Bash\(find\b/.test(t)) errs.push(`${t} can delete and run commands — use Glob`);
    else if (WRITE_PREFIXES.some(p => [`Bash(${p}:*)`, `Bash(${p} *)`, `Bash(${p})`].includes(t)))
      errs.push(`${t} also writes — grant the read form, for example Bash(git diff --stat:*)`);
  }
  return errs;
}

function lintAgents() {
  const dir = join(ROOT, 'agents');
  const files = existsSync(dir) ? readdirSync(dir).filter(f => f.endsWith('.md')) : [];
  let failed = 0;
  for (const f of files) {
    const { fm } = parse(readFileSync(join(dir, f), 'utf8'));
    const errs = [];
    if (!fm.name) errs.push('missing name');
    if (fm.name && fm.name !== f.replace(/\.md$/, '')) errs.push(`name "${fm.name}" != file "${f}"`);
    if (!fm.description) errs.push('missing description');
    if (!fm.tools) errs.push('missing tools');
    errs.push(...grantErrors(fm.tools), ...agentGrantErrors(fm.tools));
    if (fm.model && !MODELS.includes(fm.model)) errs.push(`unknown model "${fm.model}" (use ${MODELS.join(', ')})`);
    if (errs.length) { failed++; console.error(`lint agents/${f}:`); for (const e of errs) console.error(`  - ${e}`); }
  }
  return { failed, count: files.length };
}

function loadSkill(src) {
  const isDir = statSync(src).isDirectory();
  const skillDir = isDir ? src : dirname(src);
  const skillFile = isDir ? join(src, 'SKILL.md') : src;
  if (!existsSync(skillFile)) { console.error(`No SKILL.md at ${skillFile}`); process.exit(1); }
  const { fm, body } = parse(readFileSync(skillFile, 'utf8'));
  return { skillDir, skillFile, fm, body, name: fm.name || basename(skillDir) };
}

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
  const agents = lintAgents();
  failed += agents.failed + lintContext() + lintNeverCut();
  if (failed) { console.error(`\n${failed} item(s) failed lint. Nothing was built.`); process.exit(1); }

  rmSync(DIST, { recursive: true, force: true });
  mkdirSync(join(DIST, 'gemini'), { recursive: true });
  for (const { fm, body, name } of found) {
    writeFileSync(join(DIST, 'gemini', `${name}.toml`), geminiToml(fm, body));
  }
  console.log(`lint ok (${found.length} skills, ${agents.count} agents); built ${found.length} Gemini command(s) into ${DIST}/gemini`);
}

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

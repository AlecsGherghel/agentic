#!/usr/bin/env node
// Our entries are identifiable only by their command path under
// <repoRoot>/hooks/, and what we add is recorded in ~/.agentic/managed.json —
// both so that remove takes back exactly what merge gave and nothing else.
import { readFileSync, existsSync, copyFileSync, rmSync } from 'node:fs';
import { writeJson } from './write-json.mjs';
import { basename, dirname, join } from 'node:path';
import { homedir } from 'node:os';

const HOOKS = [
  { event: 'PreToolUse',  matcher: 'Bash|CodeHost|mcp__.*',           script: 'guard-outbound.sh', onFailure: 'block' },
  { event: 'PreToolUse',  matcher: 'Bash',                            script: 'guard-git.sh', onFailure: 'block' },
  { event: 'PreToolUse',  matcher: 'AskUserQuestion',                 script: 'guard-ask.sh' },
  { event: 'PreToolUse',  matcher: 'Edit|Write|MultiEdit|NotebookEdit', script: 'protect-files.sh', onFailure: 'block' },
  { event: 'PostToolUse', matcher: 'Edit|Write|MultiEdit',            script: 'format-on-edit.sh' },
  { event: 'PostToolUse', matcher: 'Edit|Write|MultiEdit',            script: 'watch-deps.sh' },
  { event: 'PostToolUse', matcher: 'Skill|Agent|Bash',                script: 'skill-run.sh' },
  { event: 'PostToolUse', matcher: 'Edit|Write|MultiEdit',            script: 'skill-run.sh' },
  { event: 'PostToolUseFailure', matcher: 'Skill|Bash',              script: 'skill-run.sh' },
  { event: 'PreCompact',                                              script: 'skill-run.sh' },
  { event: 'SubagentStart', matcher: 'reviewer',                      script: 'skill-run.sh' },
  { event: 'SubagentStop',  matcher: 'reviewer',                      script: 'skill-run.sh' },
  { event: 'SessionStart',                                            script: 'session-context.sh' },
  { event: 'CwdChanged',                                              script: 'session-context.sh' },
  { event: 'Stop',                                                    script: 'on-stop.sh' },
  { event: 'Stop',                                                    script: 'ask-status.sh' },
  { event: 'UserPromptSubmit',                                        script: 'ask-status.sh' },
  { event: 'UserPromptSubmit',                                        script: 'permission-mode.sh' },
];

// Permission baseline. Reads and routine local git stay silent, a few genuinely
// dangerous things are refused. guard-git.sh owns the risky forms of git switch,
// git fetch and git pull, which these rules would let through. Force-push is
// deliberately absent: guard-git.sh owns it, because a text rule cannot tell
// --force from --force-with-lease reliably. Outbound asks
// come from guard-outbound.sh alone: a settings ask rule prompts even after the
// hook allows a gate that passed.
const PERMS = {
  allow: ['Bash(git status:*)', 'Bash(git diff:*)', 'Bash(git log:*)', 'Bash(git show:*)',
          'Bash(git branch:*)', 'Bash(git rev-parse:*)', 'Bash(gh pr view:*)',
          'Bash(gh pr diff:*)', 'Bash(gh issue view:*)', 'Bash(ls:*)', 'Bash(rg:*)',
          'Bash(git add:*)', 'Bash(git switch:*)', 'Bash(git fetch:*)', 'Bash(git pull --ff-only:*)',
          'Bash(git merge-base:*)', 'Bash(git stash list:*)'],
  // shortcut: .env.production and the like stay readable, as a deny rule takes no exception for
  // .env.example; list them when a permission rule can leave one file out.
  deny:  ['Bash(sudo:*)', 'Bash(rm -rf /:*)', 'Bash(rm -rf ~:*)',
          'Read(**/.env)', 'Read(**/.env.local)', 'Read(**/.env.*.local)', 'Read(~/.ssh/**)', 'Read(~/.aws/**)'],
};
// Taken back on install only where the manifest shows we added them.
const RETIRED = { ask: ['Bash(git push:*)', 'Bash(gh pr create:*)'] };

const only = (process.env.AGENTIC_HOOKS || '').split(',').map(s => s.trim()).filter(Boolean);
const ACTIVE = only.length ? HOOKS.filter(h => only.includes(h.script.replace(/\.sh$/, ''))) : HOOKS;

const MANIFEST = join(homedir(), '.agentic', 'managed.json');
const readJson = (f, dflt) => { try { return JSON.parse(readFileSync(f, 'utf8')); } catch { return dflt; } };

// A settings file we cannot parse is the user's to fix: rewriting it from an
// empty object would silently drop everything in it.
function readSettings(file) {
  if (!existsSync(file)) return {};
  try { return JSON.parse(readFileSync(file, 'utf8')); }
  catch (e) { console.error(`  FAIL ${file} is not valid JSON (${e.message}); left untouched`); process.exit(2); }
}

// Quoted because Claude runs the command through a shell: an unquoted path
// with a space would fail, and a failing hook does not block anything.
const quote = (p) => `'${p.replace(/'/g, `'\\''`)}'`;
const unquote = (c) => c.replace(/^'(.*)'$/s, '$1').replace(/'\\''/g, "'");
const commandFor = (repoRoot, script) => quote(join(repoRoot, 'hooks', script));
const SCRIPTS = new Set(HOOKS.map(h => h.script));

// The first shell word, with its quotes taken off, and the text after it.
function split(cmd) {
  let word = '', i = 0;
  const s = cmd.trimStart();
  for (; i < s.length && !/\s/.test(s[i]); i++) {
    if (s[i] === "'" || s[i] === '"') {
      const end = s.indexOf(s[i], i + 1);
      if (end < 0) return { word: '', rest: s };
      word += s.slice(i + 1, end); i = end;
    } else if (s[i] === '\\' && i + 1 < s.length) word += s[++i];
    else word += s[i];
  }
  return { word, rest: s.slice(i).trim() };
}

// Ours if it points into this checkout, was recorded by a previous install
// (the repo may have moved), or is a dead path to one of our script names.
// We write one path and no arguments, so a command with an interpreter or arguments is the user's.
function ours(cmd, repoRoot, previous = []) {
  if (typeof cmd !== 'string') return false;
  const path = unquote(cmd);
  const { word, rest } = split(cmd);
  return path.startsWith(join(repoRoot, 'hooks') + '/') || previous.includes(path)
    || (!rest && basename(dirname(word)) === 'hooks' && SCRIPTS.has(basename(word)) && !existsSync(word));
}

function stripOurs(settings, repoRoot, previous) {
  const hooks = settings.hooks;
  if (!hooks || typeof hooks !== 'object') return settings;
  for (const [event, groups] of Object.entries(hooks)) {
    if (!Array.isArray(groups)) continue;
    const kept = groups
      .map(g => ({ ...g, hooks: (g.hooks || []).filter(h => !ours(h.command, repoRoot, previous)) }))
      .filter(g => (g.hooks || []).length > 0);
    if (kept.length) hooks[event] = kept; else delete hooks[event];
  }
  if (Object.keys(hooks).length === 0) delete settings.hooks;
  return settings;
}

function merge(file, repoRoot) {
  const existed = existsSync(file);
  const settings = readSettings(file);
  if (existed && !existsSync(file + '.pre-agentic.bak')) copyFileSync(file, file + '.pre-agentic.bak');
  const manifest = readJson(MANIFEST, {});
  const entry = manifest[file] || {};
  stripOurs(settings, repoRoot, entry.hooks);

  settings.hooks ||= {};
  for (const { event, matcher, script, onFailure } of ACTIVE) {
    settings.hooks[event] ||= [];
    const hook = { type: 'command', command: commandFor(repoRoot, script), onFailure };
    const group = settings.hooks[event].find(g => (g.matcher ?? undefined) === matcher);
    if (group) (group.hooks ||= []).push(hook);
    else settings.hooks[event].push(matcher ? { matcher, hooks: [hook] } : { hooks: [hook] });
  }

  if (entry.created === undefined) entry.created = !existed;
  if (settings.attribution === undefined) {
    // Empty strings hide the trailer in commits AND PR bodies.
    // (`includeCoAuthoredBy` is deprecated in 2.1.266 — do not use it.)
    settings.attribution = { commit: '', pr: '' };
    entry.attributionAdded = true;
  } else if (entry.attributionAdded === undefined) {
    entry.attributionAdded = false;
  }
  // Recorded only when the current value is not ours, so a reinstall never
  // overwrites the user's earlier style with "ste".
  if (settings.outputStyle !== 'ste') {
    entry.outputStyleSet = true;
    if (settings.outputStyle === undefined) delete entry.outputStylePrevious;
    else entry.outputStylePrevious = settings.outputStyle;
    settings.outputStyle = 'ste';
  }
  entry.hooks = ACTIVE.map(h => join(repoRoot, 'hooks', h.script));

  settings.permissions ||= {};
  entry.permissions = entry.permissions || {};
  for (const [list, rules] of Object.entries(RETIRED)) {
    const added = entry.permissions[list] || [];
    const gone = rules.filter(r => added.includes(r));
    if (!gone.length) continue;
    if (Array.isArray(settings.permissions[list])) {
      settings.permissions[list] = settings.permissions[list].filter(r => !gone.includes(r));
      if (settings.permissions[list].length === 0) delete settings.permissions[list];
    }
    entry.permissions[list] = added.filter(r => !gone.includes(r));
  }
  for (const [list, wanted] of Object.entries(PERMS)) {
    settings.permissions[list] ||= [];
    const added = entry.permissions[list] || [];
    for (const rule of wanted) {
      if (!settings.permissions[list].includes(rule)) { settings.permissions[list].push(rule); added.push(rule); }
    }
    entry.permissions[list] = [...new Set(added)];
  }
  manifest[file] = entry;
  writeJson(MANIFEST, manifest);
  writeJson(file, settings);
  console.log(`  settings ${existed ? 'updated' : 'created'} ${file}`);
}

function remove(file, repoRoot) {
  if (!existsSync(file)) return;
  const settings = readSettings(file);
  const manifest = readJson(MANIFEST, {});
  const entry = manifest[file];
  stripOurs(settings, repoRoot, entry?.hooks);
  if (entry?.attributionAdded && JSON.stringify(settings.attribution) === JSON.stringify({ commit: '', pr: '' })) {
    delete settings.attribution;
  }
  if (entry?.outputStyleSet && settings.outputStyle === 'ste') {
    if ('outputStylePrevious' in entry) settings.outputStyle = entry.outputStylePrevious;
    else delete settings.outputStyle;
  }
  for (const [list, added] of Object.entries(entry?.permissions || {})) {
    if (!Array.isArray(settings.permissions?.[list])) continue;
    settings.permissions[list] = settings.permissions[list].filter(r => !added.includes(r));
    if (settings.permissions[list].length === 0) delete settings.permissions[list];
  }
  if (settings.permissions && Object.keys(settings.permissions).length === 0) delete settings.permissions;
  delete manifest[file];
  writeJson(MANIFEST, manifest);
  if (entry?.created && Object.keys(settings).length === 0) {
    rmSync(file); console.log(`  settings removed ${file} (install created it)`);
  } else {
    writeJson(file, settings); console.log(`  settings cleaned ${file}`);
  }
}

function status(file, repoRoot) {
  const settings = readSettings(file);
  const installed = readJson(MANIFEST, {})[file]?.hooks;
  for (const { event, matcher, script, onFailure } of HOOKS) {
    const path = join(repoRoot, 'hooks', script);
    if (installed ? !installed.includes(path) : !ACTIVE.some(h => h.script === script)) continue;
    const found = (settings.hooks?.[event] || []).some(g => (g.matcher ?? undefined) === matcher
      && (g.hooks || []).some(h => typeof h.command === 'string' && unquote(h.command) === path
        && (!onFailure || h.onFailure === onFailure)));
    console.log(`  ${found ? 'ok  ' : 'MISS'} ${event} ${script} in ${file}`);
  }
  const missing = Object.entries(PERMS).flatMap(([l, rs]) => rs.filter(r => !(settings.permissions?.[l] || []).includes(r)));
  console.log(`  ${missing.length ? 'WARN' : 'ok  '} permission baseline in ${file}${missing.length ? ` (${missing.length} rule(s) missing)` : ''}`);
  const a = settings.attribution;
  const hidden = a && a.commit === '' && a.pr === '';
  console.log(`  ${hidden ? 'ok  ' : 'WARN'} attribution hidden in ${file}${hidden ? '' : ' (trailers may appear)'}`);
  const ste = settings.outputStyle === 'ste';
  console.log(`  ${ste ? 'ok  ' : 'WARN'} outputStyle ste in ${file}${ste ? '' : ` (is ${JSON.stringify(settings.outputStyle ?? null)})`}`);
}

const [cmd, file, repoRoot] = process.argv.slice(2);
if (!cmd || !file || !repoRoot) {
  console.error('usage: settings.mjs {merge|remove|status} <settings.json> <repoRoot>');
  process.exit(1);
}
const fn = { merge, remove, status }[cmd];
if (!fn) { console.error(`unknown command: ${cmd}`); process.exit(1); }
fn(file, repoRoot);

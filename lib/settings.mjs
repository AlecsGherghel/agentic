#!/usr/bin/env node
// Managed-block editor for a Claude settings.json.
//
//   node lib/settings.mjs merge  <settings.json> <repoRoot>
//   node lib/settings.mjs remove <settings.json> <repoRoot>
//   node lib/settings.mjs status <settings.json> <repoRoot>
//
// Rules (see ROADMAP.md principle 9 — update, never overwrite):
//   * Our hook entries are identified by a command path under <repoRoot>/hooks/.
//     Only those are ever removed; anything else in the file is preserved.
//   * `attribution` is set only when absent, so a value you chose is never
//     overwritten. What we added is recorded in ~/.agentic/managed.json so
//     `remove` can take back exactly what it gave.
import { readFileSync, writeFileSync, existsSync, copyFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { homedir } from 'node:os';

// Hooks this repo installs. Phase 1 adds entries here; nothing else changes.
const HOOKS = [
  { event: 'PreToolUse',  matcher: 'Bash|mcp__.*',                    script: 'guard-outbound.sh' },
  { event: 'PreToolUse',  matcher: 'Bash',                            script: 'guard-git.sh' },
  { event: 'PreToolUse',  matcher: 'Edit|Write|MultiEdit|NotebookEdit', script: 'protect-files.sh' },
  { event: 'PostToolUse', matcher: 'Edit|Write|MultiEdit',            script: 'format-on-edit.sh' },
  { event: 'SessionStart',                                            script: 'session-context.sh' },
  { event: 'CwdChanged',                                              script: 'session-context.sh' },
  { event: 'Stop',                                                    script: 'on-stop.sh' },
];

// Permission baseline. Reads stay silent, outbound actions prompt, a few
// genuinely dangerous things are refused. Force-push is deliberately absent:
// guard-git.sh owns it, because a text rule cannot tell --force from
// --force-with-lease reliably (ROADMAP 1.7).
const PERMS = {
  allow: ['Bash(git status:*)', 'Bash(git diff:*)', 'Bash(git log:*)', 'Bash(git show:*)',
          'Bash(git branch:*)', 'Bash(git rev-parse:*)', 'Bash(gh pr view:*)',
          'Bash(gh pr diff:*)', 'Bash(gh issue view:*)', 'Bash(ls:*)', 'Bash(rg:*)'],
  ask:   ['Bash(git push:*)', 'Bash(gh pr create:*)'],
  deny:  ['Bash(sudo:*)', 'Bash(rm -rf /:*)', 'Bash(rm -rf ~:*)'],
};

// AGENTIC_HOOKS, when set, selects which of the above are installed
// (comma-separated script names without .sh). Unset means all of them.
const only = (process.env.AGENTIC_HOOKS || '').split(',').map(s => s.trim()).filter(Boolean);
const ACTIVE = only.length ? HOOKS.filter(h => only.includes(h.script.replace(/\.sh$/, ''))) : HOOKS;

const MANIFEST = join(homedir(), '.agentic', 'managed.json');
const readJson = (f, dflt) => { try { return JSON.parse(readFileSync(f, 'utf8')); } catch { return dflt; } };
const writeJson = (f, o) => { mkdirSync(dirname(f), { recursive: true }); writeFileSync(f, JSON.stringify(o, null, 2) + '\n'); };
const ours = (cmd, repoRoot) => typeof cmd === 'string' && cmd.startsWith(join(repoRoot, 'hooks') + '/');

function stripOurs(settings, repoRoot) {
  const hooks = settings.hooks;
  if (!hooks || typeof hooks !== 'object') return settings;
  for (const [event, groups] of Object.entries(hooks)) {
    if (!Array.isArray(groups)) continue;
    const kept = groups
      .map(g => ({ ...g, hooks: (g.hooks || []).filter(h => !ours(h.command, repoRoot)) }))
      .filter(g => (g.hooks || []).length > 0);
    if (kept.length) hooks[event] = kept; else delete hooks[event];
  }
  if (Object.keys(hooks).length === 0) delete settings.hooks;
  return settings;
}

function merge(file, repoRoot) {
  const existed = existsSync(file);
  if (existed && !existsSync(file + '.pre-agentic.bak')) copyFileSync(file, file + '.pre-agentic.bak');
  const settings = existed ? readJson(file, {}) : {};
  stripOurs(settings, repoRoot);

  settings.hooks ||= {};
  for (const { event, matcher, script } of ACTIVE) {
    settings.hooks[event] ||= [];
    const command = join(repoRoot, 'hooks', script);
    const group = settings.hooks[event].find(g => (g.matcher ?? undefined) === matcher);
    if (group) (group.hooks ||= []).push({ type: 'command', command });
    else settings.hooks[event].push(matcher ? { matcher, hooks: [{ type: 'command', command }] }
                                            : { hooks: [{ type: 'command', command }] });
  }

  const manifest = readJson(MANIFEST, {});
  const entry = manifest[file] || {};
  if (settings.attribution === undefined) {
    // Empty strings hide the trailer in commits AND PR bodies.
    // (`includeCoAuthoredBy` is deprecated in 2.1.266 — do not use it.)
    settings.attribution = { commit: '', pr: '' };
    entry.attributionAdded = true;
  } else if (entry.attributionAdded === undefined) {
    entry.attributionAdded = false;
  }
  entry.hooks = ACTIVE.map(h => join(repoRoot, 'hooks', h.script));

  // Permission baseline: add only what is missing, remember what we added.
  settings.permissions ||= {};
  entry.permissions = entry.permissions || {};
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
  const settings = readJson(file, {});
  stripOurs(settings, repoRoot);
  const manifest = readJson(MANIFEST, {});
  const entry = manifest[file];
  if (entry?.attributionAdded && JSON.stringify(settings.attribution) === JSON.stringify({ commit: '', pr: '' })) {
    delete settings.attribution;
  }
  for (const [list, added] of Object.entries(entry?.permissions || {})) {
    if (!Array.isArray(settings.permissions?.[list])) continue;
    settings.permissions[list] = settings.permissions[list].filter(r => !added.includes(r));
    if (settings.permissions[list].length === 0) delete settings.permissions[list];
  }
  if (settings.permissions && Object.keys(settings.permissions).length === 0) delete settings.permissions;
  delete manifest[file];
  writeJson(MANIFEST, manifest);
  writeJson(file, settings);
  console.log(`  settings cleaned ${file}`);
}

function status(file, repoRoot) {
  const settings = existsSync(file) ? readJson(file, {}) : {};
  for (const { event, script } of ACTIVE) {
    const command = join(repoRoot, 'hooks', script);
    const found = (settings.hooks?.[event] || []).some(g => (g.hooks || []).some(h => h.command === command));
    console.log(`  ${found ? 'ok  ' : 'MISS'} ${event} ${script} in ${file}`);
  }
  const missing = Object.entries(PERMS).flatMap(([l, rs]) => rs.filter(r => !(settings.permissions?.[l] || []).includes(r)));
  console.log(`  ${missing.length ? 'WARN' : 'ok  '} permission baseline in ${file}${missing.length ? ` (${missing.length} rule(s) missing)` : ''}`);
  const a = settings.attribution;
  const hidden = a && a.commit === '' && a.pr === '';
  console.log(`  ${hidden ? 'ok  ' : 'WARN'} attribution hidden in ${file}${hidden ? '' : ' (trailers may appear)'}`);
}

const [cmd, file, repoRoot] = process.argv.slice(2);
if (!cmd || !file || !repoRoot) {
  console.error('usage: settings.mjs {merge|remove|status} <settings.json> <repoRoot>');
  process.exit(1);
}
const fn = { merge, remove, status }[cmd];
if (!fn) { console.error(`unknown command: ${cmd}`); process.exit(1); }
fn(file, repoRoot);

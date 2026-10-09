#!/usr/bin/env node
// The comment prefix in MARKER is what keeps prose about the convention (docs,
// skills, this repo's own ROADMAP) out of the ledger.
import { execFileSync } from 'node:child_process';
import { resolve } from 'node:path';

const MARKER = '(#|//|/\\*|--|;|<!--)[[:space:]]*shortcut:';
const dir = resolve(process.argv[2] || '.');

const run = (cmd, args) => {
  try { return execFileSync(cmd, args, { cwd: dir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }); }
  catch (e) { return e.status === 1 ? '' : null; }
};
const inGit = run('git', ['rev-parse', '--show-toplevel']) !== null;
const out = inGit
  ? run('git', ['grep', '-nIE', '--untracked', MARKER])
  : run('grep', ['-rnIE', '--exclude-dir=.git', '--exclude-dir=node_modules', '--exclude-dir=dist', '--exclude-dir=build', MARKER, '.']);
if (out === null) { console.error(`agentic debt: cannot search ${dir}`); process.exit(1); }

const rows = out.split('\n').filter(Boolean).map(line => {
  const [, file, n, text] = line.match(/^(?:\.\/)?([^:]+):(\d+):(.*)$/);
  const note = text.replace(/^.*?shortcut:\s*/, '').replace(/\s*(\*\/|-->)\s*$/, '').trim();
  return { file, n, note, trigger: /,\s*\S/.test(note) };
});

for (const r of rows) console.log(`${r.file}:${r.n}  ${r.note}${r.trigger ? '' : '  [no-trigger]'}`);
const bare = rows.filter(r => !r.trigger).length;
console.log(rows.length ? `${rows.length} marker(s), ${bare} with no trigger.` : 'No shortcut markers.');

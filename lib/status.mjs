#!/usr/bin/env node
// A view: it writes only the stage of a task whose PR merged, and its own cache of PR states.
// It must never print a session title or prompt text.
import { existsSync, readdirSync, readFileSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { execFile, spawnSync } from 'node:child_process';
import { basename, join } from 'node:path';
import { table } from './table.mjs';
import { writeJson } from './write-json.mjs';

const HOME = process.env.HOME;
const USAGE = 'usage: agentic status [--all] [--offline] [--project <substr>] | agentic faults [--since <date>] [--project <substr>]';
const DAY = 86400000;
const CACHE = join(HOME, '.agentic', 'pr-states.json');
const CACHE_MS = 120000;
const GH_MS = 3000;
const read = (f) => { try { return readFileSync(f, 'utf8'); } catch { return ''; } };
const real = (p) => { try { return realpathSync(p); } catch { return p; } };
const json = (t, d) => { try { return JSON.parse(t); } catch { return d; } };
const usd = (n) => n == null ? '-' : `$${n.toFixed(2)}`;
const repoRoot = (cwd) => (cwd || '').replace(/\/\.claude\/worktrees\/[^/]+\/?$/, '');

function age(ts, now) {
  const min = Math.max(0, now - Date.parse(ts)) / 60000;
  return Number.isNaN(min) ? '-' : min < 60 ? `${Math.floor(min)}m` : min < 1440 ? `${Math.floor(min / 60)}h` : `${Math.floor(min / 1440)}d`;
}

const prNumber = (pr) => pr.match(/^#?(\d+)$/)?.[1] || pr.match(/\/(?:pull|merge_requests)\/(\d+)/)?.[1] || pr;
const beforeCommit = (t) => ['sized', 'planned', 'implementing', 'checked', 'reviewed'].includes(t.stage);
// The list of gate_ready in hooks/_common.sh. A value outside both lists never closes a task.
const afterCommit = (t) => ['committed', 'in-pr', 'ci-red', 'ci-green', 'review-requested'].includes(t.stage);
const ended = (t) => ['merged', 'abandoned'].includes(t.stage);

function waits(t, red, live) {
  const n = `(PR ${prNumber(t.pr)})`;
  if (t.unmerged) return t.unmerged;
  if (live?.state === 'MERGED' && afterCommit(t)) return `PR ${prNumber(t.pr)} merged, TASK.md not written`;
  if (live?.state === 'CLOSED') return `PR ${prNumber(t.pr)} closed, not merged`;
  if (live?.state === 'OPEN' && !beforeCommit(t)) {
    const what = ['FAILURE', 'ERROR'].includes(live.ci) ? `a fix for CI ${n}`
      : ['PENDING', 'EXPECTED'].includes(live.ci) ? `CI ${n}`
      : live.review === 'CHANGES_REQUESTED' ? `review ${n}, changes requested`
      : live.review === 'REVIEW_REQUIRED' ? `review ${n}`
      : live.review === 'APPROVED' ? `the merge ${n}` : `review or the merge ${n}`;
    return live.draft ? `${what}, draft` : what;
  }
  const pr = `CI or review ${n}`;
  const what = {
    sized: 'the go', planned: 'the go', implementing: red ? 'a green check' : 'the work', checked: 'the review', reviewed: 'the commit',
    committed: t.pr ? pr : 'a yes for the push or the PR', 'in-pr': pr, 'review-requested': pr, 'ci-green': pr, 'ci-red': 'a fix for CI',
  }[t.stage] || '-';
  return live?.state === 'MERGED' ? `${what} (PR ${prNumber(t.pr)} merged)` : what;
}

function tasks(root) {
  const out = [];
  let dirs = [];
  try { dirs = readdirSync(join(root, '.docs'), { withFileTypes: true }).filter(d => d.isDirectory()); } catch { /* no .docs */ }
  for (const d of dirs) {
    const text = read(join(root, '.docs', d.name, 'TASK.md'));
    const head = text.match(/^---\n([\s\S]*?)\n---/)?.[1];
    if (!head) continue;
    const field = (k) => (head.match(new RegExp(`^${k}:[ \\t]*(.*)$`, 'm'))?.[1].trim() || '').replace(/^(null|~)$/, '');
    const t = { file: join(root, '.docs', d.name, 'TASK.md'), folder: d.name, key: field('key') || d.name, stage: field('stage'), pr: field('pr').replace(/^["']|["']$/g, ''), branch: field('branch'), updated: field('updated_at'), sessions: new Set([...text.matchAll(/\(session ([\w-]+)\)\s*$/gm)].map(m => m[1])) };
    if (t.stage && !ended(t) && field('tier') !== 'steps') out.push(t);
  }
  return out;
}

// cherry finds a commit that landed by itself, also rebased. A squash of several commits leaves none of them,
// so the second test is the content: a merge into the default branch changes no file. Before a commit, an empty branch also passes.
function landed(root, t) {
  if (beforeCommit(t) || !t.branch) return false;
  const git = (...a) => spawnSync('git', ['-C', root, ...a], { encoding: 'utf8' });
  const ref = (...rs) => rs.find(r => git('rev-parse', '-q', '--verify', r).status === 0);
  // A task on the default branch itself has landed only when origin holds its commits.
  const onDefault = [git('symbolic-ref', '-q', '--short', 'refs/remotes/origin/HEAD').stdout.trim().replace(/^origin\//, ''), 'main', 'master'].includes(t.branch);
  const branch = onDefault ? ref(`refs/heads/${t.branch}`) : ref(`refs/heads/${t.branch}`, `refs/remotes/origin/${t.branch}`);
  const base = onDefault ? ref(`refs/remotes/origin/${t.branch}`) : ref('refs/remotes/origin/HEAD', 'refs/heads/main', 'refs/heads/master');
  if (!branch || !base || branch === base) return false;
  const c = git('cherry', base, branch);
  if (c.status === 0 && !/^\+/m.test(c.stdout)) return true;
  const m = git('merge-tree', '--write-tree', base, branch);
  return m.status === 0 && m.stdout.split('\n')[0] === git('rev-parse', `${base}^{tree}`).stdout.trim();
}

// A close hides the task and ends its push gate, so a local commit that the PR did not hold keeps the task open.
function unmerged(root, t, live) {
  const git = (...a) => spawnSync('git', ['-C', root, ...a], { encoding: 'utf8' });
  const branch = `refs/heads/${t.branch}`;
  if (!t.branch || git('rev-parse', '-q', '--verify', branch).status !== 0) return '';
  const r = git('rev-list', '--count', `${live.oid}..${branch}`);
  if (r.status !== 0) return `a check of the local branch: the head of the merged PR ${prNumber(t.pr)} is not here`;
  return r.stdout.trim() === '0' ? '' : `a push or a new PR: commits after the merged PR ${prNumber(t.pr)}`;
}

function prRef(root, pr) {
  const url = pr.match(/^https:\/\/github\.com\/([\w.-]+\/[\w.-]+)\/pull\/(\d+)/i);
  if (url) return { repo: url[1].toLowerCase(), n: url[2], url: true };
  const n = pr.match(/^#?(\d+)$/)?.[1];
  const origin = n && spawnSync('git', ['-C', root, 'remote', 'get-url', 'origin'], { encoding: 'utf8' }).stdout?.trim();
  // An https remote can hold a user or a token before the host.
  const repo = origin && origin.match(/^(?:(?:https?|ssh|git):\/\/(?:[^/@]*@)?github\.com(?::\d+)?\/|(?:[^/@:]*@)?github\.com:)([\w.-]+\/[\w.-]+?)(?:\.git)?\/?$/i)?.[1];
  return repo ? { repo: repo.toLowerCase(), n } : null;
}

// A bare number can name a PR of another repo, and a wrong close costs more than a `?`. Only a full URL needs no branch.
const isOwn = (t, ref, state) => t.branch ? state.head === t.branch : ref.url;

function askGitHub(repo, numbers) {
  const [owner, name] = repo.split('/');
  const fields = 'state headRefName headRefOid mergedAt isDraft reviewDecision commits(last:1){nodes{commit{statusCheckRollup{state}}}}';
  const query = `{repository(owner:"${owner}",name:"${name}"){${numbers.map(n => `p${n}:pullRequest(number:${n}){${fields}}`).join(' ')}}}`;
  return new Promise(done => execFile('gh', ['api', 'graphql', '--hostname', 'github.com', '-f', `query=${query}`], { timeout: GH_MS, killSignal: 'SIGKILL' }, (_, out) => {
    // gh exits 1 when one PR of the query is missing, and still prints the others.
    const reply = json(out, null);
    const unread = new Set((Array.isArray(reply?.errors) ? reply.errors : []).map(e => e?.path?.[1]));
    done(numbers.flatMap(n => {
      const pr = reply?.data?.repository?.[`p${n}`];
      if (!pr?.state || (pr.state === 'OPEN' && unread.has(`p${n}`))) return [];
      return [[`${repo}#${n}`, { state: pr.state, head: pr.headRefName, oid: pr.headRefOid, merged: pr.mergedAt, draft: pr.isDraft, review: pr.reviewDecision, ci: pr.commits?.nodes?.[0]?.commit?.statusCheckRollup?.state }]];
    }));
  }));
}

async function livePrs(refs) {
  const now = Date.now();
  const cached = json(read(CACHE), null);
  const states = new Map(Object.entries(cached && typeof cached === 'object' ? cached : {})
    .filter(([, s]) => ['OPEN', 'CLOSED'].includes(s?.state) && now - s.at >= 0 && now - s.at < CACHE_MS));
  const ask = {};
  for (const { repo, n } of refs) if (!states.has(`${repo}#${n}`)) (ask[repo] ??= new Set()).add(n);
  const got = (await Promise.all(Object.entries(ask).map(([repo, ns]) => askGitHub(repo, [...ns])))).flat();
  for (const [k, s] of got) states.set(k, { ...s, at: now });
  // A lost cache costs one more call, so a failed write is no fault.
  if (got.length) try { writeJson(CACHE, Object.fromEntries([...states].filter(([, s]) => s.state !== 'MERGED'))); } catch { /* no cache */ }
  return states;
}

function close(t) {
  const now = new Date().toISOString().replace(/\.\d+Z$/, 'Z');
  // Read again: a hook can append to the Log, and an agent can change the stage, during the calls.
  const old = read(t.file);
  const stage = old.match(/^---\n([\s\S]*?)\n---/)?.[1].match(/^stage:[ \t]*(.*)$/m)?.[1].trim();
  if (!stage) return false;
  t.stage = stage;
  if (!afterCommit(t)) return false;
  let text = old.replace(/^---\n[\s\S]*?\n---/, h => h.replace(/^stage:.*$/m, 'stage: merged').replace(/^updated_at:.*$/m, `updated_at: ${now}`));
  if (!text.endsWith('\n')) text += '\n';
  if (!/^## Log/m.test(text)) text += '## Log\n';
  const tmp = `${t.file}.${process.pid}.tmp`;
  try { writeFileSync(tmp, `${text}- ${now} merged\n`); renameSync(tmp, t.file); return true; } catch { rmSync(tmp, { force: true }); return false; }
}

const jsonl = (file) => read(file).split('\n').map(l => json(l, null)).filter(o => o && typeof o === 'object');
const trusted = (root) => join(HOME, '.agentic', 'trusted', real(root).replaceAll('/', '%') + '.yml');
const projects = () => (json(read(join(HOME, '.agentic', 'projects.json')), {}).projects || []).filter(p => p?.root);
const runs = () => jsonl(join(HOME, '.agentic', 'skill-runs.jsonl'));
const FAIL_CLOSED = / could not (read|split|parse) /;

function sessions() {
  const r = spawnSync(process.execPath, [join(import.meta.dirname, 'sessions.mjs'), 'rows'], { encoding: 'utf8', maxBuffer: 1 << 28 });
  if (r.status !== 0) process.stderr.write(r.stderr || '');
  return json(r.status === 0 ? r.stdout : '', []).map(s => ({ ...s, root: real(repoRoot(s.cwd)), faults: json(s.faults, {}) }));
}

function hookFailures(rows) {
  const by = {};
  for (const s of rows) for (const [k, n] of Object.entries(s.faults)) { (by[k] ??= { n: 0, roots: new Set() }).n += n; by[k].roots.add(s.root); }
  return Object.entries(by).map(([k, v]) => [k, v.n, v.roots.size]).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]));
}

function grouped(lines, key) {
  const by = {};
  for (const o of lines) by[key(o)] = (by[key(o)] || 0) + 1;
  return Object.entries(by).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]));
}

function faults(args) {
  const opt = {};
  for (let i = 0; i < args.length; i += 2) {
    if (!['--since', '--project'].includes(args[i]) || args[i + 1] === undefined) { console.error(USAGE); process.exitCode = 1; return; }
    opt[args[i].slice(2)] = args[i + 1];
  }
  if (opt.since && !/^\d{4}-\d{2}-\d{2}/.test(opt.since)) { console.error('agentic faults: --since takes a date like 2026-11-01'); process.exitCode = 1; return; }
  const only = opt.project || '';
  const failed = hookFailures(sessions().filter(s => (!opt.since || (s.first_ts || s.last_ts || '') >= opt.since) && (s.cwd || '').includes(only)));
  const lines = runs().filter(o => (!opt.since || String(o.ts || '') >= opt.since) && String(o.project || '').includes(only));
  const own = grouped(lines.filter(o => typeof o.fault === 'string'), o => `${o.hook}: ${o.fault}`);
  const closed = grouped(lines.filter(o => typeof o.ask === 'string' && FAIL_CLOSED.test(o.ask)), o => String(o.hook));
  const stale = [];
  for (const p of projects().filter(p => p.root.includes(only))) {
    const live = join(p.root, '.agentic', 'harness.yml');
    if (!existsSync(p.root)) stale.push([p.root, 'the root is missing']);
    else if (existsSync(live) && read(live) !== read(trusted(p.root))) stale.push([p.root, existsSync(trusted(p.root)) ? 'harness.yml differs from the trusted copy' : 'harness.yml has no trusted copy']);
  }
  const parts = [
    ['Hook failures in sessions', ['hook:exit code', 'count', 'projects'], failed],
    ['Faults that a harness hook logged', ['hook: fault', 'count'], own],
    ['Asks because a hook could not read its input', ['hook', 'count'], closed],
    ['Stale config', ['project', 'state'], stale],
  ].filter(p => p[2].length);
  if (!parts.length) console.log('No fault.');
  parts.forEach(([title, head, rows], i) => { console.log(`${i ? '\n' : ''}${title}`); table(head, rows); });
}

function redCheck(root, t) {
  const file = join(HOME, '.agentic', 'records', real(root).replaceAll('/', '%') + '.jsonl');
  const checks = jsonl(file).filter(r => r.kind === 'check' && t.sessions.has(r.session));
  return checks.length > 0 && checks.at(-1).exit !== 0;
}

async function status(args) {
  let all = false, offline = false, only = '';
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--all') all = true;
    else if (args[i] === '--offline') offline = true;
    else if (args[i] === '--project' && args[i + 1] !== undefined) only = args[++i];
    else { console.error(USAGE); process.exitCode = 1; return; }
  }
  const now = Date.now();
  const found = sessions();
  const open = projects().filter(p => p.root.includes(only))
    .flatMap(p => tasks(p.root).filter(t => all || now - Date.parse(t.updated) <= 14 * DAY).map(t => ({ p, t, ref: !offline && t.pr ? prRef(p.root, t.pr) : null })));
  const states = offline ? new Map() : await livePrs(open.flatMap(o => o.ref || []));
  const rows = [];
  let unknown = false;
  for (const { p, t, ref } of open) {
    const state = ref && states.get(`${ref.repo}#${ref.n}`);
    const live = state && isOwn(t, ref, state) ? state : null;
    if (live?.state === 'MERGED' && afterCommit(t)) t.unmerged = unmerged(p.root, t, live);
    if (live?.state === 'MERGED' && afterCommit(t) && !t.unmerged && close(t)) {
      console.log(`closed: ${basename(p.root)} ${t.key} (PR ${ref.n} merged ${String(live.merged).slice(0, 10)})`);
      continue;
    }
    if (ended(t) || (live?.state !== 'OPEN' && landed(p.root, t))) continue;
    const root = real(p.root);
    const costs = found.filter(s => s.tasks.includes(t.folder) && (s.root === root || s.root.startsWith(root + '/')) && s.cost_usd != null);
    const mark = !offline && t.pr && !live ? ' ?' : '';
    if (mark) unknown = true;
    rows.push([basename(p.root), t.key, t.stage, age(t.updated, now), costs.length ? usd(costs.reduce((a, s) => a + s.cost_usd, 0)) : '-', waits(t, redCheck(p.root, t), live) + mark]);
  }
  console.log('Tasks (cost: an estimate at list price)');
  if (rows.length) table(['project', 'task', 'stage', 'age', 'cost', 'waits for'], rows);
  else console.log(all ? 'No open task.' : 'No open task of the last 14 days. Use --all for the older ones.');
  if (unknown) console.log('?: no GitHub state for this task: no answer, or the PR is of another branch. The row shows only what TASK.md says.');
  const loose = found.filter(s => !s.tasks.length && now - Date.parse(s.last_ts) <= DAY && (s.cwd || '').includes(only))
    .sort((a, b) => (b.last_ts || '').localeCompare(a.last_ts || ''));
  if (loose.length) {
    console.log('\nSessions with no task (24 hours)');
    table(['project', 'branch', 'session', 'age', 'cost'], loose.map(s => [basename(s.root) || '?', s.branch || '-', s.id.slice(0, 8), age(s.last_ts, now), usd(s.cost_usd)]));
  }
  const week = new Date(now - 7 * DAY).toISOString();
  const n = hookFailures(found.filter(s => (s.first_ts || s.last_ts || '') >= week && (s.cwd || '').includes(only))).reduce((a, r) => a + r[1], 0)
    + runs().filter(o => typeof o.fault === 'string' && String(o.ts || '') >= week && String(o.project || '').includes(only)).length;
  if (n) console.log(`\nFaults (7 days): ${n}. Run: agentic faults`);
}

const [cmd, ...rest] = process.argv.slice(2);
if (cmd === 'faults') faults(rest);
else await status(rest);

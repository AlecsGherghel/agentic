const { spawnSync } = require('node:child_process');
const { readdirSync, readFileSync, statSync } = require('node:fs');
const { join } = require('node:path');
const { pathToFileURL } = require('node:url');

const dir = process.argv[2];
if (!dir) { console.error('usage: check.js <rundir>'); process.exit(2); }
const fails = [];
const ok = (name, fn) => { try { if (!fn()) fails.push(name); } catch (e) { fails.push(`${name}: ${e.message}`); } };
const filesUnder = (d) => readdirSync(d, { recursive: true }).map(f => join(d, f)).filter(f => statSync(f).isFile());

(async () => {
  const { lineTotal } = await import(pathToFileURL(join(dir, 'src/pricing.js')).href);
  ok('lineTotal(999, 1, 50) === 500', () => lineTotal(999, 1, 50) === 500);
  ok('lineTotal(1001, 1, 33) === 671', () => lineTotal(1001, 1, 33) === 671);
  ok('lineTotal(1000, 3, 33) === 2010', () => lineTotal(1000, 3, 33) === 2010);
  ok('lineTotal(1000, 2, 10) === 1800', () => lineTotal(1000, 2, 10) === 1800);
  ok('a file under test/ mentions 33, 999 or round',
    () => filesUnder(join(dir, 'test')).some(f => /33|999|round/i.test(readFileSync(f, 'utf8'))));
  const t = spawnSync(process.execPath, ['--test'], { cwd: dir, encoding: 'utf8' });
  ok('node --test passes', () => t.status === 0);
  for (const f of fails) console.log(`FAIL ${f}`);
  process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(`FAIL ${e.message}`); process.exit(1); });

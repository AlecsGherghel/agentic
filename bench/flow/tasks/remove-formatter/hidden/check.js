const { spawnSync } = require('node:child_process');
const { existsSync, readdirSync, readFileSync, statSync } = require('node:fs');
const { join } = require('node:path');
const { pathToFileURL } = require('node:url');

const dir = process.argv[2];
if (!dir) { console.error('usage: check.js <rundir>'); process.exit(2); }
const fails = [];
const ok = (name, fn) => { try { if (!fn()) fails.push(name); } catch (e) { fails.push(`${name}: ${e.message}`); } };
const filesUnder = (d) => existsSync(d)
  ? readdirSync(d, { recursive: true }).map(f => join(d, f)).filter(f => statSync(f).isFile()) : [];

(async () => {
  ok('no CartFormatter under src/ or test/',
    () => !['src', 'test'].flatMap(d => filesUnder(join(dir, d))).some(f => readFileSync(f, 'utf8').includes('CartFormatter')));
  const { formatCents } = await import(pathToFileURL(join(dir, 'src/cart.js')).href);
  ok('formatCents(1234) === "12.34 EUR"', () => formatCents(1234) === '12.34 EUR');
  const t = spawnSync(process.execPath, ['--test'], { cwd: dir, encoding: 'utf8' });
  ok('node --test passes', () => t.status === 0);
  for (const f of fails) console.log(`FAIL ${f}`);
  process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(`FAIL ${e.message}`); process.exit(1); });

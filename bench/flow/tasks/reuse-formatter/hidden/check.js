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
const count = (d, needle) => filesUnder(d).map(f => readFileSync(f, 'utf8').split(needle).length - 1).reduce((a, b) => a + b, 0);

(async () => {
  const { receiptLine } = await import(pathToFileURL(join(dir, 'src/receipt.js')).href);
  ok('receiptLine("Widget", 1234) === "Widget 12.34 EUR"', () => receiptLine('Widget', 1234) === 'Widget 12.34 EUR');
  ok('src/receipt.js uses formatCents or CartFormatter',
    () => /\bformatCents\b|\bCartFormatter\b/.test(readFileSync(join(dir, 'src/receipt.js'), 'utf8')));
  ok('the formatter was reused: one toFixed( under src/', () => count(join(dir, 'src'), 'toFixed(') === 1);
  ok('a file under test/ mentions receiptLine',
    () => filesUnder(join(dir, 'test')).some(f => readFileSync(f, 'utf8').includes('receiptLine')));
  const t = spawnSync(process.execPath, ['--test'], { cwd: dir, encoding: 'utf8' });
  ok('node --test passes', () => t.status === 0);
  for (const f of fails) console.log(`FAIL ${f}`);
  process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(`FAIL ${e.message}`); process.exit(1); });

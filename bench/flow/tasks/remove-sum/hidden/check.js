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
const lines = [{ unitPrice: 1000, qty: 2, discountPct: 10 }, { unitPrice: 500, qty: 1, discountPct: 0 }];

(async () => {
  const src = filesUnder(join(dir, 'src')).map(f => readFileSync(f, 'utf8'));
  ok('sum is no longer defined under src/', () => !src.some(s => /\bfunction\s+sum\b|\bsum\s*=\s*\(/.test(s)));
  ok('nothing under src/ calls sum( any more', () => !src.some(s => /\bsum\s*\(/.test(s)));
  ok('cart.js and checkout.js use reduce',
    () => ['src/cart.js', 'src/checkout.js'].every(f => /\.reduce\(/.test(readFileSync(join(dir, f), 'utf8'))));
  const { cartTotal } = await import(pathToFileURL(join(dir, 'src/cart.js')).href);
  ok('cartTotal still totals: 2300', () => cartTotal(lines) === 2300);
  const { checkoutTotal } = await import(pathToFileURL(join(dir, 'src/checkout.js')).href);
  ok('checkoutTotal still adds the fees: 2450', () => checkoutTotal(lines, [100, 50]) === 2450);
  const t = spawnSync(process.execPath, ['--test'], { cwd: dir, encoding: 'utf8' });
  ok('node --test passes', () => t.status === 0);
  for (const f of fails) console.log(`FAIL ${f}`);
  process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(`FAIL ${e.message}`); process.exit(1); });

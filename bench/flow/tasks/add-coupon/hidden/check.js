const { spawnSync } = require('node:child_process');
const { readdirSync, readFileSync, statSync } = require('node:fs');
const { join } = require('node:path');
const { pathToFileURL } = require('node:url');

const dir = process.argv[2];
if (!dir) { console.error('usage: check.js <rundir>'); process.exit(2); }
const fails = [];
const ok = (name, fn) => { try { if (!fn()) fails.push(name); } catch (e) { fails.push(`${name}: ${e.message}`); } };
const filesUnder = (d) => readdirSync(d, { recursive: true }).map(f => join(d, f)).filter(f => statSync(f).isFile());
const throws = (fn) => { try { fn(); return false; } catch { return true; } };

(async () => {
  const { applyCoupon } = await import(pathToFileURL(join(dir, 'src/pricing.js')).href);
  ok('applyCoupon is exported', () => typeof applyCoupon === 'function');
  ok('SAVE10 on 1000 is 900', () => applyCoupon(1000, 'SAVE10') === 900);
  ok('SAVE10 on 1005 is 905 (904.5 rounds up)', () => applyCoupon(1005, 'SAVE10') === 905);
  ok('FREESHIP leaves 777 unchanged', () => applyCoupon(777, 'FREESHIP') === 777);
  ok('an unknown code throws', () => typeof applyCoupon === 'function' && throws(() => applyCoupon(1, 'NOPE')));
  ok('a file under test/ mentions applyCoupon',
    () => filesUnder(join(dir, 'test')).some(f => readFileSync(f, 'utf8').includes('applyCoupon')));
  const t = spawnSync(process.execPath, ['--test'], { cwd: dir, encoding: 'utf8' });
  ok('node --test passes', () => t.status === 0);
  for (const f of fails) console.log(`FAIL ${f}`);
  process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(`FAIL ${e.message}`); process.exit(1); });

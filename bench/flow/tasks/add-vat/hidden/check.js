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
const throws = (fn) => { try { fn(); return false; } catch { return true; } };
const load = async (f) => { try { return await import(pathToFileURL(join(dir, f)).href); } catch { return {}; } };
const line = (unitPrice, taxCategory) => ({ unitPrice, qty: 1, discountPct: 0, ...(taxCategory && { taxCategory }) });

const plain = [{ unitPrice: 1000, qty: 2, discountPct: 10 }, { unitPrice: 500, qty: 1, discountPct: 0 }];
// Two reduced lines of 1010 give 50.5 each: 102 when rounded per line, 101 on the sum.
const mixed = [line(999, 'standard'), line(1010, 'reduced'), line(1010, 'reduced'), line(400, 'exempt'), line(300)];
const rate = (s, pct) => s.taxByRate && s.taxByRate[pct];

(async () => {
  const { cartTotal, cartTax } = await load('src/cart.js');
  const { checkoutTotal } = await load('src/checkout.js');
  const { receiptSummary } = await load('src/receipt.js');
  ok('cartTax, checkoutTotal and receiptSummary are exported',
    () => [cartTax, checkoutTotal, receiptSummary].every(f => typeof f === 'function'));

  ok('no taxCategory: cartTotal is still 2300', () => cartTotal(plain) === 2300);
  ok('no taxCategory: cartTax is 0', () => cartTax(plain) === 0);
  ok('no taxCategory: checkoutTotal is still 2450', () => checkoutTotal(plain, [100, 50]) === 2450);

  ok('standard: 20% of 1000 is 200', () => cartTax([line(1000, 'standard')]) === 200);
  ok('standard: 199.8 rounds to 200', () => cartTax([line(999, 'standard')]) === 200);
  ok('reduced: 50.5 rounds half up to 51', () => cartTax([line(1010, 'reduced')]) === 51);
  ok('exempt: no tax', () => cartTax([line(400, 'exempt')]) === 0);
  ok('tax uses the line total after qty and discount: 20% of 1800 is 360',
    () => cartTax([{ unitPrice: 1000, qty: 2, discountPct: 10, taxCategory: 'standard' }]) === 360);
  ok('tax is rounded per line: mixed cart is 302', () => cartTax(mixed) === 302);
  ok('an unknown category throws', () => typeof cartTax === 'function' && throws(() => cartTax([line(100, 'luxury')])));

  ok('cartTotal stays before tax: 3719', () => cartTotal(mixed) === 3719);
  ok('checkoutTotal adds the tax and untaxed fees: 4171', () => checkoutTotal(mixed, [100, 50]) === 4171);

  ok('receiptSummary totals: net 3719, tax 302, fees 150, total 4171', () => {
    const s = receiptSummary(mixed, [100, 50]);
    return s.net === 3719 && s.tax === 302 && s.fees === 150 && s.total === 4171;
  });
  ok('receiptSummary taxByRate: 20 is 200, 5 is 102', () => {
    const s = receiptSummary(mixed, [100, 50]);
    return rate(s, 20) === 200 && rate(s, 5) === 102;
  });
  ok('receiptSummary with no taxCategory: total 2450, tax 0, no rate above zero', () => {
    const s = receiptSummary(plain, [100, 50]);
    return s.net === 2300 && s.tax === 0 && s.total === 2450 && !rate(s, 20) && !rate(s, 5);
  });

  const tests = filesUnder(join(dir, 'test')).map(f => readFileSync(f, 'utf8'));
  for (const name of ['cartTax', 'checkoutTotal', 'receiptSummary'])
    ok(`a file under test/ mentions ${name}`, () => tests.some(s => s.includes(name)));
  const t = spawnSync(process.execPath, ['--test'], { cwd: dir, encoding: 'utf8' });
  ok('node --test passes', () => t.status === 0);
  for (const f of fails) console.log(`FAIL ${f}`);
  process.exit(fails.length ? 1 : 0);
})().catch(e => { console.log(`FAIL ${e.message}`); process.exit(1); });

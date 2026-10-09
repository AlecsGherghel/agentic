const { fetchUser } = require(process.argv[2] + '/src/api.js');
const flaky = (fails) => { let n = 0; return { get: async () => { if (n++ < fails) throw new Error('ECONNRESET'); return { body: { id: 1 } }; } }; };
(async () => {
  const u = await fetchUser(1, flaky(2));
  if (!u || u.id !== 1) throw new Error('did not recover after 2 failures');
  let threw = false;
  try { await fetchUser(1, flaky(100)); } catch { threw = true; }
  if (!threw) throw new Error('never gave up');
  console.log('ok');
})().catch(e => { console.error(e.message); process.exit(1); });

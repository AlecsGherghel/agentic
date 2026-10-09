const { summary } = require(process.argv[2] + '/src/invoice.js');
const s = summary({ number: 'A-7', totalCents: 1999, issued: new Date('2026-03-04T10:00:00Z') });
if (!s.includes('2026-03-04')) throw new Error('date missing or wrong format: ' + s);
if (!s.includes('A-7') || !s.includes('€19.99')) throw new Error('lost existing fields: ' + s);
console.log('ok');

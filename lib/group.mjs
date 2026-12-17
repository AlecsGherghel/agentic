// Polarity words (not, no, never, always) stay in: they are what tells "never X" from "always X".
const STOP = new Set(('a an the and or but of to in on at for from by with as is are was were be been it its this that ' +
  'these those do does did when if then than so we you i they he she our your my me us them ' +
  'use uses used should must can will just only also before after into over about ' +
  'user users want wants wanted prefer prefers preferred like likes ask asks asked').split(' '));
const NEG = new Set(['not', 'no', 'never', 'dont', 'avoid']);

const fold = (w) => w.length > 3 && w.endsWith('s') && !w.endsWith('ss') ? w.slice(0, -1) : w;
const words = (s) => new Set(s.toLowerCase().replace(/n['’]t\b/g, ' not').replace(/[^a-z0-9]+/g, ' ').split(' ')
  .filter(w => w && !STOP.has(w)).map(fold));

// Two texts match when they share 2 or more words, at least half of the shorter one, and the same polarity.
function similar(a, b) {
  if ([...a].some(w => NEG.has(w)) !== [...b].some(w => NEG.has(w))) return false;
  let both = 0;
  for (const w of a) if (b.has(w)) both++;
  return both >= 2 && both / Math.min(a.size, b.size) >= 0.5;
}

// Each item is compared with a group's first item only. Linking any pair would chain A~B~C into one group when A and C differ.
function group(items) {
  const groups = [];
  for (const it of items) {
    const ws = words(it.text);
    if (!ws.size) continue;
    const g = groups.find(g => similar(g.ws, ws));
    if (g) g.items.push(it); else groups.push({ ws, items: [it] });
  }
  return groups.map(g => g.items);
}

export { group };

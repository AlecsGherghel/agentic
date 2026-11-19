#!/usr/bin/env node
import { readFileSync, statSync } from 'node:fs';

const ING_NOUNS = new Set(['thing', 'string', 'during', 'nothing', 'something', 'anything', 'everything',
  'morning', 'warning', 'ceiling', 'bring', 'ring', 'spring', 'king', 'ping', 'finding', 'setting', 'heading',
  'meaning']);
// "done" is left out: "the task is done" reads as an adjective, not a passive.
const IRREGULAR = ['made', 'given', 'taken', 'written', 'known', 'seen', 'shown', 'built', 'sent',
  'kept', 'left', 'found', 'run', 'set', 'put', 'read', 'held', 'told', 'brought', 'thought', 'bought',
  'caught', 'taught', 'chosen', 'broken', 'spoken', 'driven', 'begun', 'gone', 'hidden', 'drawn', 'grown',
  'thrown', 'lost', 'paid', 'said', 'meant', 'sold', 'split', 'cut', 'hit', 'got', 'gotten', 'understood'];
const BE = "am|is|are|was|were|be|been|being|isn't|aren't|wasn't|weren't|(?:it|that|this|there|here|what|who|he|she)['’]s|(?:they|we|you)['’]re";
const ADVERB = '(?:\\w+ly|not|also|never|always|still|then|now|already)';
// shortcut: any 4+ letter -ed word after "be" counts, so "is tired" is a false positive, add a word list if it shows up
const PASSIVE = new RegExp(`\\b(?:${BE})\\s+(?:${ADVERB}\\s+)?(?!(?:indeed|speed|need|feed|seed)\\b)(?:\\w{2,}ed|${IRREGULAR.join('|')})\\b`, 'i');
const MULTI = /; |, then | and then /i;
const LIST = /^\s*(?:[-*+]|\d+[.)])\s+/;

const args = process.argv.slice(2);
if (!args.length) { console.error('usage: agentic ste <file>... | -'); process.exit(1); }
for (const f of args) {
  let isFile = false;
  try { isFile = f === '-' || statSync(f).isFile(); } catch {}
  if (!isFile) { console.error(`agentic ste: no such file: ${f}`); process.exit(2); }
}

function transcriptText(raw) {
  const out = [];
  for (const line of raw.split('\n')) {
    let o; try { o = JSON.parse(line); } catch { continue; }
    if (o?.type !== 'assistant' || !Array.isArray(o.message?.content)) continue;
    for (const b of o.message.content) if (b?.type === 'text' && typeof b.text === 'string') out.push(b.text);
  }
  return out.join('\n\n');
}

const skipLine = (t) => /^(\||>|#{1,6}(\s|$))/.test(t) || /^\$ /.test(t) || (!/\s/.test(t) && /\/|\w\.\w/.test(t));
const prose = (s) => s.replace(/`[^`]*`/g, '').split(/\s+/).filter(w => !w.includes('/')).join(' ').trim();
const FRONTMATTER = /^---\r?\n[\s\S]*?\r?\n---[ \t]*(?:\r?\n|$)/;

function units(text) {
  const out = [];
  let para = [], item = null, fence = null;
  const flushPara = () => {
    const joined = para.join(' ');
    para = [];
    joined.split(/(?<=[.!?]["'’”)\]]?)\s+(?=[A-Z`"'“])/).map(prose).filter(s => /[A-Za-z]/.test(s))
      .forEach((s, i) => out.push({ text: s, list: false, index: i }));
  };
  const flushItem = () => { if (item !== null && /[A-Za-z]/.test(prose(item))) out.push({ text: prose(item), list: true, index: 0 }); item = null; };
  const flush = () => { flushPara(); flushItem(); };
  for (const raw of text.replace(FRONTMATTER, '').split('\n')) {
    const marker = raw.match(/^\s*(`{3,}|~{3,})(.*)$/);
    if (marker && !fence) { flush(); fence = marker[1]; continue; }
    if (marker && marker[1][0] === fence[0] && marker[1].length >= fence.length && !marker[2].trim()) { fence = null; continue; }
    if (fence) continue;
    // shortcut: an indented paragraph after a blank line inside a list counts as code, track list nesting if it shows up
    if (item === null && !para.length && /^( {4}|\t)/.test(raw)) continue;
    const t = raw.replace(/`[^`]*`/g, '').trim();
    if (!t || skipLine(raw.trim()) || skipLine(t)) { flush(); continue; }
    if (LIST.test(raw)) { flush(); item = raw.replace(LIST, ''); continue; }
    if (item !== null && /^\s/.test(raw)) { item += ' ' + raw.trim(); continue; }
    flushItem();
    para.push(raw.trim());
  }
  flush();
  return out;
}

function failures(u) {
  const words = u.text.split(/\s+/).filter(w => /[A-Za-z0-9]/.test(w));
  const rules = [];
  if (words.length > (u.list ? 20 : 25)) rules.push('length');
  if (PASSIVE.test(u.text)) rules.push('passive');
  if ((u.text.match(/\b[A-Za-z]+ing\b/g) || []).some(w => !ING_NOUNS.has(w.toLowerCase()))) rules.push('ing');
  if (MULTI.test(u.text)) rules.push('multi');
  if (!u.list && u.index >= 6) rules.push('paragraph');
  return rules;
}

const sentences = args.flatMap(f => {
  const raw = readFileSync(f === '-' ? 0 : f, 'utf8');
  return units(f.endsWith('.jsonl') ? transcriptText(raw) : raw);
});
if (!sentences.length) console.log('STE: no prose found');
else report(sentences);

function report(sentences) {
  const counts = { length: 0, passive: 0, ing: 0, multi: 0, paragraph: 0 };
  const failed = [];
  for (const s of sentences) {
    const rules = failures(s);
    rules.forEach(r => counts[r]++);
    if (rules.length) failed.push({ s, rules });
  }
  // Floor, so 100% only ever means every sentence passed.
  const rate = Math.floor(100 * (sentences.length - failed.length) / sentences.length);
  const summary = Object.entries(counts).map(([r, n]) => `${r} ${n}`).join(', ');
  console.log(`STE: ${rate}% of ${sentences.length} sentences pass (${summary})`);
  for (const { s, rules } of failed.slice(0, 10)) console.log(`  [${rules.join(' ')}] ${s.text}`);
}

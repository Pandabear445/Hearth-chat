// Fixed test vectors for message binding, made by RUNNING the web client's real public/js/binding.js: what a payload
// says about itself (bindingOf, photoOf), the checks against what the server says (checkBinding), new messages, edits
// and scheduled ones (bindNew, bindEdit, bindScheduled), and the two memories (createVersions, createCopies).
//   node gen-binding.mjs           writes out/binding.json (commit it)
//   node gen-binding.mjs --check   CI: today's binding.js gives the same answers
import fs from 'node:fs';
import { createHash } from 'node:crypto';
import { HEARTH } from './shim.mjs';

const BD = await import(HEARTH + 'public/js/binding.js');
const OUT = new URL('./out/binding.json', import.meta.url);
const check = process.argv.includes('--check');
const MIN = 60000;
const HOUR = 60 * MIN;
const U = 'AAAAAAAAAAAAAAAAAAAAAA';
const T = 1_800_000_000_000;

function build() {
  const out = { bindingSha256: createHash('sha256').update(fs.readFileSync(HEARTH + 'public/js/binding.js')).digest('hex') };
  const payloads = [
    null, 7, 'x', [], {}, { t: 'old message' }, { u: 'short' }, { u: 12 }, { u: 'A'.repeat(23) }, { u: 'A'.repeat(21) + '+' },
    { u: 'A'.repeat(21) + '/' }, { u: 'Ab-_09xyzXYZ_-_-_-_-_-' },
    { t: 'x', u: U, r: 'r1', th: 't1', ts: T, v: 3, sch: 1 },
    { u: U, r: { x: 1 }, th: 'a b', ts: '1800000000000', v: -2, sch: true },
    { u: U, ts: 1, v: 1e12 }, { u: U, ts: 1.5, v: 2.5 }, { u: U, ts: -5, v: 1000000 }, { u: U, ts: 0, v: 1000001 },
    { u: U, ts: 9007199254740991, v: 0 }, { u: U, ts: 9007199254740992 }, { u: U, ts: 1e300 }, { u: U, ts: null, v: null },
    { u: U, r: 'x'.repeat(64), th: 'y'.repeat(65) }, { u: U, r: '', th: 'ok-id_1' }, { u: U, r: 'ü', th: 5 },
    { u: U, sch: '1' }, { u: U, sch: 2 }, { u: U, sch: 1.0 },
  ];
  out.bindingOf = payloads.map((payload) => ({ payload, out: BD.bindingOf(payload) ?? null }));
  const ph = [
    { ph: { i: 0, u: '/uploads/abc' } }, { ph: { i: 99, u: '/uploads/ABC123.jpeg' } }, { ph: { i: 100, u: '/uploads/a' } },
    { ph: { i: -1, u: '/uploads/a' } }, { ph: { i: 1.5, u: '/uploads/a' } }, { ph: { i: '1', u: '/uploads/a' } },
    { ph: { i: 1, u: '/uploads/a.toolongext' } }, { ph: { i: 1, u: '/uploads/a.b.c' } }, { ph: { i: 1, u: 'https://x/uploads/a' } },
    { ph: { i: 1, u: '/uploads/' } }, { ph: { i: 1, u: '/uploads/a.' } }, { ph: { i: 1, u: '/uploads/a_b' } }, { ph: [1] },
    { ph: null }, {}, { ph: { i: 1 } },
  ];
  out.photoOf = ph.map((payload) => ({ payload, out: BD.photoOf(payload) ?? null }));

  const cases = [];
  const msg = (over = {}) => ({ replyTo: null, threadId: null, createdAt: T, ...over });
  const add = (name, m, payload, { present = [], copies = 1, top = -1 } = {}) =>
    cases.push({ name, m, payload, present, copies, top, out: BD.checkBinding(m, BD.bindingOf(payload), { present: (id) => present.includes(id), copies, top }) });
  const b = (over = {}) => ({ u: U, r: null, th: null, ts: T, v: 0, ...over });
  add('all matching', msg({ replyTo: 'r1', threadId: 't1', createdAt: T + 9 * MIN }), b({ r: 'r1', th: 't1' }));
  add('nine minutes early', msg({ createdAt: T - 9 * MIN }), b());
  add('exactly ten minutes late', msg({ createdAt: T + 10 * MIN }), b());
  add('ten minutes and 1 ms late', msg({ createdAt: T + 10 * MIN + 1 }), b());
  add('moved under another reply', msg({ replyTo: 'r2' }), b({ r: 'r1' }));
  add('made into a reply', msg({ replyTo: 'r2' }), b());
  add('moved to another thread', msg({ threadId: 't2' }), b({ th: 't1' }));
  add('moved into a thread', msg({ threadId: 't2' }), b());
  add('re-dated later', msg({ createdAt: T + 11 * MIN }), b());
  add('re-dated earlier', msg({ createdAt: T - 3 * HOUR }), b());
  add('repeated', msg(), b(), { copies: 2 });
  add('older version', msg(), b({ v: 1 }), { top: 2 });
  add('newest version seen', msg(), b({ v: 2 }), { top: 2 });
  add('everything wrong', msg({ replyTo: 'x', threadId: 'y', createdAt: 5 }), b(), { copies: 3, top: 4 });
  add('reply whose original is gone', msg({ replyTo: null }), b({ r: 'r1' }));
  add('reply taken away while the original is there', msg({ replyTo: null }), b({ r: 'r1' }), { present: ['r1'] });
  add('thread reply shown outside its thread', msg({ threadId: null }), b({ th: 't1' }));
  add('thread reply outside, first message loaded', msg({ threadId: null }), b({ th: 't1' }), { present: ['t1'] });
  add('server sends a malformed reply id', msg({ replyTo: 'a b' }), b());
  add('server sends a numeric thread id', msg({ threadId: 5 }), b());
  add('no time in the payload', msg(), b({ ts: 0 }));
  add('createdAt missing', { replyTo: null, threadId: null }, b());
  add('createdAt a string number', msg({ createdAt: String(T + MIN) }), b());
  add('createdAt not a number', msg({ createdAt: 'yesterday' }), b());
  add('createdAt null', msg({ createdAt: null }), b());
  for (const [late, n] of [[0, 'on time'], [6 * HOUR, 'six hours late'], [24 * HOUR + 9 * MIN, 'a day and 9 min late'], [24 * HOUR + 11 * MIN, 'a day and 11 min late'], [-9 * MIN, '9 min early'], [-11 * MIN, '11 min early']]) {
    add(`scheduled, ${n}`, msg({ createdAt: T + late }), b({ sch: 1 }));
  }
  add('not scheduled, six hours late', msg({ createdAt: T + 6 * HOUR }), b());
  out.checkBinding = cases;

  const strip = (x) => ({ ...x, u: 'x' });
  out.bindNew = [
    { replyTo: 'r1', threadId: 't1', at: 1234.6 }, { replyTo: 5, threadId: '../x', at: 1 }, { at: 9, scheduled: true },
    { at: 2.5 }, { at: -2.5 }, { at: 'abc' }, { at: '17' }, { at: null }, { replyTo: 'x'.repeat(64), at: T },
  ].map((args) => { const r = BD.bindNew(args); if (!/^[A-Za-z0-9_-]{22}$/.test(r.u)) throw new Error('u'); return { args, out: strip(r) }; });
  out.bindEdit = [b(), b({ v: 4, r: 'r', th: 't' }), b({ v: 999999 }), b({ v: 1000000, sch: 1 })].map((x) => ({ in: x, out: BD.bindEdit(BD.bindingOf(x)) }));
  out.bindScheduled = [
    [b({ r: 'r9' }), 70], [undefined, 80], [{ u: 'short', ts: 5 }, 80], [{ u: U, r: 'a b', th: 't', v: 7 }, 90.5], [{ u: U }, 'abc'],
  ].map(([own, at]) => ({ own: own ?? null, at, out: BD.bindScheduled(own, { at }) }));

  // createVersions: one memory, several steps; each step records top and what is stored.
  out.versions = [];
  const run = (max, stored, steps) => {
    const m = new Map();
    if (stored !== undefined) m.set('k', JSON.stringify(stored));
    const st = { getItem: (k) => (m.has(k) ? m.get(k) : null), setItem: (k, v) => m.set(k, String(v)) };
    const vs = BD.createVersions(st, () => 'k', { max });
    const rec = [];
    for (const [op, author, u, v] of steps) {
      if (op === 'see') vs.see(author, u, v);
      rec.push({ op, author, u, ...(op === 'see' ? { v } : {}), top: vs.top(author, u), entries: op === 'see' ? JSON.parse(m.get('k') ?? '[]') : null });
    }
    out.versions.push({ max, stored: stored ?? [], steps: rec });
  };
  run(3, undefined, [['top', 'alice', 'u1'], ['see', 'alice', 'u1', 0], ['see', 'alice', 'u1', 2], ['see', 'alice', 'u1', 1], ['see', 'bob', 'u2', 1],
    ['see', 'alice', 'u3', 5], ['see', 'carol', 'u4', 1], ['see', 'bob', 'u5', 3], ['see', 'carol', 'u4', 2], ['see', 'a|b', 'u6', 1], ['top', 'alice', 'u1']]);
  run(2, [['x|u1', 3], ['bad'], 'junk', ['y|u2', 1.5], ['y|u3', 2], ['x|u1', 4]], [['top', 'x', 'u1'], ['top', 'y', 'u2'], ['see', 'z', 'u9', 1], ['top', 'y', 'u3']]);
  run(5, { not: 'an array' }, [['see', 'm', 'u', 1]]);

  const cp = BD.createCopies();
  out.copies = [];
  const step = (op, args, r) => out.copies.push({ op, ...args, out: r instanceof Set ? [...r] : r });
  const addC = (conv, author, u, id) => step('add', { conv, author, u, id }, cp.add(conv, author, u, id));
  const countC = (conv, author, u) => step('count', { conv, author, u }, cp.count(conv, author, u));
  const dropC = (conv, gone) => step('drop', { conv, gone }, cp.drop(conv, gone));
  addC('c:1', 'alice', U, 'm1'); addC('c:1', 'alice', U, 'm2'); addC('c:1', 'alice', U, 'm1'); countC('c:1', 'alice', U);
  addC('c:1', 'bob', U, 'm3'); addC('c:2', 'alice', U, 'm4'); addC('c:10', 'alice', U, 'm5'); countC('c:2', 'alice', U);
  dropC('c:1', ['m1', 'm3']); countC('c:1', 'alice', U); countC('c:1', 'bob', U); dropC('c:1', ['m2']); countC('c:1', 'alice', U);
  countC('c:10', 'alice', U); dropC('c:2', ['zz']);
  return out;
}

const fresh = build();
if (!check) {
  fs.mkdirSync(new URL('./out/', import.meta.url), { recursive: true });
  fs.writeFileSync(OUT, JSON.stringify(fresh, null, 1) + '\n');
  console.log('wrote', OUT.pathname);
  process.exit(0);
}
const saved = JSON.parse(fs.readFileSync(OUT, 'utf8'));
const strip = (v) => JSON.stringify({ ...v, bindingSha256: undefined });
if (strip(fresh) !== strip(saved)) {
  console.log('FAIL  binding.js no longer gives the committed answers');
  console.log('::error title=Protocol changed::binding.js changed what it checks. Update hearth/apps/core (binding.rs) in the same PR, then run `node gen-binding.mjs`.');
  process.exit(1);
}
console.log('PASS  binding vectors match binding.js');
if (fresh.bindingSha256 !== saved.bindingSha256) console.log('::warning title=Cindrly vectors::binding.js changed since out/binding.json was made; regenerate to record it.');
